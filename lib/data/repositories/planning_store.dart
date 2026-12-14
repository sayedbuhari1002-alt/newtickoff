import 'dart:convert';
import 'package:sqflite/sqflite.dart';

import '../../domain/models/planning.dart';

abstract interface class PlanningAccess {
  PlanningStore get planning;
}

/// Bound to the same DatabaseExecutor as the V2 command. Multi-row writes
/// are called through CommandStore.atomic, never through a separate connection.
class PlanningStore {
  PlanningStore(this.db);
  final DatabaseExecutor db;

  Future<Catalog> catalog() async {
    final steps=<String,List<Milestone>>{};
    for(final r in await db.query('milestones',orderBy:'position')){
      (steps[r['goal_id'] as String]??=[]).add(Milestone(r['id'] as String,r['label'] as String,
        r['weight'] as int,r['completed_utc'] as String?));
    }
    final goals=<String,Goal>{};
    for(final r in await db.query('goals',orderBy:'archived,title COLLATE NOCASE')){
      final id=r['id'] as String;
      goals[id]=Goal(id,r['title'] as String,steps[id]??[],due:r['due_day'] as String?,
        archived:r['archived']==1,version:r['version'] as int);
    }
    final profiles=<String,Profile>{};
    for(final r in await db.query('work_profiles')){
      final key=r['task_id']==null?'habit/${r["habit_id"]}':'task/${r["task_id"]}';
      profiles[key]=Profile(minutes:r['minutes'] as int?,goal:r['goal_id'] as String?,version:r['version'] as int);
    }
    return Catalog(goals:goals,profiles:profiles);
  }

  Future<void> saveGoal(Goal goal,String day) async {
    if(goal.title.trim().isEmpty || goal.steps.any((s)=>s.label.trim().isEmpty||s.weight<1||s.weight>100)){
      throw ArgumentError('Check your goal name and milestone weights.');
    }
    final row={'title':goal.title.trim(),'due_day':goal.due,'archived':goal.archived?1:0,'version':goal.version+1};
    if(goal.version==0){
      await db.insert('goals',{'id':goal.id,...row});
    }else if(await db.update('goals',row,where:'id=? AND version=?',whereArgs:[goal.id,goal.version])!=1){
      throw StateError('Goal changed. Reopen to review.');
    }
    await db.delete('milestones',where:'goal_id=?',whereArgs:[goal.id]);
    for(final (index,s) in goal.steps.indexed){
      await db.insert('milestones',{'id':s.id,'goal_id':goal.id,'label':s.label,'weight':s.weight,
        'completed_utc':s.completed,'position':index});
    }
    await db.insert('goal_history',{'day':day,'goal_id':goal.id,'snapshot':jsonEncode({
      'title':goal.title,'archived':goal.archived,'total':goal.total,'earned':goal.earned,
      'scope':[for(final s in goal.steps)[s.id,s.weight]]
    })},conflictAlgorithm:ConflictAlgorithm.replace);
  }

  Future<void> profile(String key,Profile p) async {
    final col=key.startsWith('task/')?'task_id':'habit_id';
    final id=key.split('/').last;
    final row={'minutes':p.minutes,'goal_id':p.goal,'version':p.version+1};
    if(p.version==0){
      await db.insert('work_profiles',{col:id,...row});
    }else if(await db.update('work_profiles',row,where:'$col=? AND version=?',whereArgs:[id,p.version])!=1){
      throw StateError('Estimate changed. Reopen the editor.');
    }
  }

  Future<void> accept(String day,int rev,int capacity,int reserve,List<Work> items,{Map<String,int> starts=const {}}) async {
    final current=await readDay(day);
    if(current.rev!=rev) throw StateError('Plan changed. Refresh before saving.');
    final now=DateTime.now();
    await db.insert('plan_revisions',{'day':day,'rev':rev+1,'capacity':capacity,'reserve':reserve,
      'accepted_utc':now.toUtc().toIso8601String(),'zone':now.timeZoneName,'policy':1});
    for(final (i,w) in items.indexed){
      final keys=w.key.split('/');
      await db.insert('plan_items',{'day':day,'rev':rev+1,'kind':keys.first,'source_id':w.id,
        'position':i,'minutes':w.minutes,'source_revision':w.stamp,'finish_json':jsonEncode({...w.finish,if(starts.containsKey(w.key))'startMinute':starts[w.key]})});
    }
  }

  Future<PlanDay> readDay(String day) async {
    final headers=await db.query('plan_revisions',where:'day=?',whereArgs:[day],orderBy:'rev DESC',limit:1);
    if(headers.isEmpty) return const PlanDay();
    final h=headers.first,rev=h['rev'] as int;
    final rows=await db.rawQuery('''SELECT i.*, (SELECT r.result FROM plan_results r
      WHERE r.day=i.day AND r.rev=i.rev AND r.kind=i.kind AND r.source_id=i.source_id
      ORDER BY seq DESC LIMIT 1) AS result FROM plan_items i
      WHERE i.day=? AND i.rev IN (1,?) ORDER BY i.position''',[day,rev]);
    List<Commitment> items(int version)=>[
      for(final r in rows) if(r['rev']==version)
        Commitment('${r["kind"]}/${r["source_id"]}',r['minutes'] as int,
          jsonDecode(r['finish_json'] as String) as Fields,r['result'] as String? ?? 'open')];
    return PlanDay(rev:rev,capacity:h['capacity'] as int,reserve:h['reserve'] as int,original:items(1),active:items(rev));
  }

  Future<void> reconcile(String day,String Function(Commitment) evaluate) async {
    final plan=await readDay(day);
    if(plan.rev==0)return;
    for(final version in {1,plan.rev}){
      for(final item in version==1?plan.original:plan.active){
        final next=evaluate(item);
        if(next==item.outcome)continue;
        final parts=item.key.split('/');
        await db.rawInsert('''INSERT INTO plan_results(day,rev,kind,source_id,seq,result,as_of_utc)
          SELECT ?,?,?,?,COALESCE(MAX(seq),0)+1,?,? FROM plan_results
          WHERE day=? AND rev=? AND kind=? AND source_id=?''',
          [day,version,...parts,next,DateTime.now().toUtc().toIso8601String(),day,version,...parts]);
      }
    }
  }

  Future<Map<String,Fields>> goalsAt(String day) async => {
    for(final row in await db.rawQuery('''SELECT goal_id,snapshot FROM goal_history h
      WHERE day=(SELECT MAX(day) FROM goal_history g WHERE g.goal_id=h.goal_id AND day<=?)
      ORDER BY goal_id''',[day]))
      row['goal_id'] as String:jsonDecode(row['snapshot'] as String) as Fields
  };

  Future<List<Map<String,Object?>>> reviews(String monday)=>db.query('weekly_reviews',
      where:'monday=?',whereArgs:[monday],orderBy:'rev DESC');

  Future<void> saveReview(String monday,int previous,String summary,String hash,String reflection) async {
    final now=DateTime.now();
    await db.insert('weekly_reviews',{'monday':monday,'rev':previous+1,'summary_json':summary,
      'saved_utc':now.toUtc().toIso8601String(),'zone':now.timeZoneName,'evidence_hash':hash,'reflection':reflection});
  }
}
