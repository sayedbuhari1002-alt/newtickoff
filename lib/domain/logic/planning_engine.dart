import '../../core/utils/date_utils.dart';
import '../../state/app_data.dart';
import '../models/models.dart';
import '../models/planning.dart';
import 'habit_engine.dart';
import 'task_engine.dart';

DateTime mondayOf(DateTime day)=>addDays(day,1-day.weekday);
bool validMinutes(int? m)=>m!=null && m>0 && m<=1440;

int compareWork(Work a,Work b){
  final comparisons=[
    a.band.compareTo(b.band),b.priority.compareTo(a.priority),
    (a.deadline??DateTime(9999)).compareTo(b.deadline??DateTime(9999)),
    (a.linked?0:1).compareTo(b.linked?0:1),
    (a.minutes??1441).compareTo(b.minutes??1441),
    a.key.compareTo(b.key)
  ];
  return comparisons.firstWhere((c)=>c!=0,orElse:()=>0);
}

List<Work> workPool(AppData data,DateTime day){
  final result=<Work>[];
  final engine=HabitEngine(today:day,versions:data.versions,settings:data.settings);
  bool linked(Profile p)=>data.catalog.goals[p.goal]?.archived==false;
  final parents=data.tasks.map((t)=>t.parentTaskId).whereType<String>().toSet();
  final paused=data.tasks.where((t)=>t.isPaused).map((t)=>t.id).toSet();
  for(final task in data.tasks){
    if(task.isCompleted || task.isPaused || task.isGroup || parents.contains(task.id) ||
       paused.contains(task.parentTaskId)) continue;
    final planned=task.scheduledDate;
    if(planned!=null && dateOnly(planned).isAfter(day)) continue;
    final deadline=task.dueAt;
    final gap=deadline==null?9999:daysBetween(day,deadline);
    final band=gap<0?0:gap==0?1:gap==1?2:3;
    final key='task/${task.id}';
    final p=data.catalog.profile(key);
    result.add(Work(key,task.title,p.minutes,band,task.priority.index,
      task.taskType==TaskType.progressive
        ? {'type':'progress','mode':task.progressMode.name,'target':task.progressMode==TaskProgressMode.percentage?100:task.progressTarget,'unit':task.progressUnit}
        : task.subtasks.isNotEmpty ? {'type':'checklist','ids':task.subtasks.map((s)=>s.id).toList()} : {'type':'done'},
      deadline:deadline,linked:linked(p),stamp:task.updatedAt.toIso8601String(),
      invitedOnly:band>1 && !isTaskScheduledOnDate(task,day)));
  }
  for(final h in data.activeHabits){
    if(h.type!=HabitType.build || !engine.isDueOn(h,day,data.recordsFor(h.id))) continue;
    final r=data.recordsFor(h.id)[dateKey(day)];
    if(engine.isCompleted(h,r)) continue;
    final key='habit/${h.id}';
    final p=data.catalog.profile(key);
    result.add(Work(key,h.title,p.minutes,3,1,{
      'type':h.tracking.name,'target':h.dailyGoal,'unit':h.unit,
      'ids':h.checklist.map((x)=>x.id).toList()
    },stamp:r?.updatedAt.toIso8601String()??dateKey(day),linked:linked(p)));
  }
  return result..sort(compareWork);
}

List<Work> draftPlan(Iterable<Work> pool,int capacity,int reserve){
  if(!validMinutes(capacity)||reserve<0||reserve>capacity) throw ArgumentError('Check the available minutes and reserve.');
  var free=capacity-reserve;
  final selected=<Work>[],seen=<String>{};
  for(final item in pool.toList()..sort(compareWork)){
    if(!seen.add(item.key)||item.invitedOnly||!validMinutes(item.minutes)||item.minutes!>free) continue;
    selected.add(item);
    free-=item.minutes!;
  }
  return selected;
}

List<Work> eligibleNow(List<Work> pool,PlanDay plan){
  final active={for(final i in plan.active)i.key:i};
  return [
    for(final w in pool)
      if(plan.rev==0 && !w.invitedOnly) w
      else if(active.containsKey(w.key) && !active[w.key]!.met)
        w.withMinutes(active[w.key]!.minutes),
  ]..sort(compareWork);
}

Work? chooseNext(Iterable<Work> pool,int window,Set<String> skipped){
  if(!validMinutes(window)) return null;
  for(final w in pool.toList()..sort(compareWork)){
    if(!skipped.contains(w.key) && validMinutes(w.minutes) && w.minutes!<=window) return w;
  }
  return null;
}

// Compare each day to the definition accepted on that day, including after
// edits to an item, its unit or the size of a checklist.
String outcomeFor(AppData data,String day,Commitment item){
  final id=item.key.split('/').last;
  final rule=item.finish;
  final type=rule['type'];
  String outcome(bool done)=>done?'met':'open';
  String removed()=>item.met?'removed_met':item.outcome=='unknown'?'unknown':'removed';
  String checklist(Set<String> all,Set<String> done){
    final ids=(rule['ids'] as List).cast<String>().toSet();
    if(ids.isEmpty||!all.containsAll(ids)) return 'unknown';
    return outcome(done.containsAll(ids));
  }
  if(item.key.startsWith('task/')){
    final t=data.taskById(id);
    if(t==null)return removed();
    if(type=='progress'){
      if(t.taskType!=TaskType.progressive || t.progressMode.name!=rule['mode']|| t.progressUnit!=rule['unit'])return 'unknown';
      return outcome(t.progressValue >= (rule['target'] as num));
    }
    if(type=='checklist')return checklist(t.subtasks.map((s)=>s.id).toSet(),t.subtasks.where((s)=>s.isCompleted).map((s)=>s.id).toSet());
    return outcome(t.isCompleted);
  }
  final h=data.habitById(id);
  if(h==null)return removed();
  final r=data.recordsFor(id)[day];
  if((r?.trackingMethod??h.tracking.name)!=type)return 'unknown';
  if(type=='count'){
    if(h.unit!=rule['unit'])return 'unknown';
    final target=rule['target'] as num?;
    return outcome(target==null || target<=0 ? (r?.count??0)>0 : (r?.count??0)>=target);
  }
  if(type=='checklist')return checklist(r?.checklistItemIds??h.checklist.map((x)=>x.id).toSet(),r?.checkedItemIds??{});
  return outcome(r?.done??false);
}

/// Validate local wall-clock intervals. A block may end exactly at midnight.
/// A missing start means the work can be done at any time.
String? blockProblem(List<Work> items, Map<String,int> starts) {
  final timed=items.where((w)=>starts.containsKey(w.key)).toList()
    ..sort((a,b)=>starts[a.key]!.compareTo(starts[b.key]!));
  if(timed.length!=starts.length)return 'Remove times for work outside the draft.';
  int end=0;
  Work? previous;
  for(final w in timed){
    final start=starts[w.key]!;
    if(!validMinutes(w.minutes))return 'Estimate ${w.title} before scheduling it.';
    if(start<0||start+w.minutes!>1440)return '${w.title} must fit within this day.';
    if(start<end)return '${previous!.title} overlaps ${w.title}. Choose another start time.';
    previous=w;
    end=start+w.minutes!;
  }
  return null;
}

String clockLabel(int minute)=>'${(minute~/60).toString().padLeft(2,"0")}:${(minute%60).toString().padLeft(2,"0")}';
