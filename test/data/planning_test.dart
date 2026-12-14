import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tickoff_replacement/data/database/app_database.dart';
import 'package:tickoff_replacement/data/repositories/sqlite_app_repository.dart';
import 'package:tickoff_replacement/domain/logic/planning_engine.dart';
import 'package:tickoff_replacement/domain/models/models.dart';
import 'package:tickoff_replacement/domain/models/planning.dart';
import 'package:tickoff_replacement/state/app_state.dart';
import 'package:tickoff_replacement/state/score_book.dart';

void main(){
  sqfliteFfiInit();
  databaseFactory=databaseFactoryFfi;
  final day=DateTime(2026,12,14);
  const key='2026-12-14';
  Task task(String id)=>Task(id:id,title:'Task $id',createdAt:day,updatedAt:day,scheduledDate:day,difficultyScore:5);
  late Database db;
  late SqliteAppRepository repo;
  late ProviderContainer scope;
  late AppDataNotifier n;
  ProviderContainer container(DateTime now)=>ProviderContainer(overrides:[
    repositoryProvider.overrideWithValue(repo),todayProvider.overrideWithValue(now),
  ]);
  setUp(()async{
    db=await AppDatabase.open(path:inMemoryDatabasePath);
    repo=SqliteAppRepository(db);
    scope=container(day);
    await scope.read(appDataProvider.future);
    n=scope.read(appDataProvider.notifier);
  });
  tearDown(()async{scope.dispose();await db.close();});
  test('Clock times survive SQLite revisions and invalid blocks leave the plan intact',()async{
    await n.saveTask(task('a'),profile:const Profile(minutes:15));
    await n.saveTask(task('b'),profile:const Profile(minutes:45));
    final snapshot=scope.read(appDataProvider).requireValue;
    final items=workPool(snapshot,day);
    await n.savePlan(day,snapshot,0,70,10,items,'schedule',starts:{'task/a':540});
    final current=scope.read(appDataProvider).requireValue;
    await expectLater(n.savePlan(day,current,1,70,10,items,'conflict',starts:{'task/a':540,'task/b':550}),throwsArgumentError);
    expect((await repo.planning.readDay(key)).rev,1);
    await n.savePlan(day,current,1,70,10,items,'revision',starts:{'task/a':600});
    final saved=await repo.planning.readDay(key);
    expect(saved.original.firstWhere((x)=>x.key=='task/a').startMinute,540);
    expect(saved.active.firstWhere((x)=>x.key=='task/a').startMinute,600);
    expect(saved.active.firstWhere((x)=>x.key=='task/b').startMinute,isNull);
  });
  test('accept, retry, complete, revise, undo and review the week after reopening',()async{
    await n.saveGoal(const Goal('g','Course',[Milestone('m','Study',2)]));
    await n.saveTask(task('a'),profile:const Profile(minutes:15,goal:'g'));
    await n.saveTask(task('b'),profile:const Profile(minutes:45));
    final snapshot=scope.read(appDataProvider).requireValue;
    final draft=draftPlan(workPool(snapshot,day),70,10);
    expect(draft.length,2);
    await n.savePlan(day,snapshot,0,70,10,draft,'accept');
    await n.savePlan(day,snapshot,0,70,10,draft,'accept');
    expect((await repo.planning.readDay(key)).rev,1);
    await n.setTaskCompleted('a',true);
    final after=scope.read(appDataProvider).requireValue;
    expect(ScoreBook(after,day).read(day).achievementPoints,5);
    expect((await repo.planning.readDay(key)).earned,15);
    expect(after.catalog.goals['g']!.progress,0);
    await n.savePlan(day,after,1,50,5,workPool(after,day),'revise');
    await n.setTaskCompleted('a',false);
    expect((await repo.planning.readDay(key)).earned,0);
    await n.setTaskCompleted('b',true);
    final plan=await repo.planning.readDay(key);
    expect(plan.total,60);
    expect(plan.earned,45);
    expect(plan.rev,2);
    final next=container(DateTime(2026,12,21));
    addTearDown(next.dispose);
    await next.read(appDataProvider.future);
    final report=await next.read(weekProvider(day).future);
    expect(report.summary['earned'],45);
    expect(report.summary['total'],60);
    expect(report.summary['revised'],1);
    final writer=next.read(appDataProvider.notifier);
    await writer.saveReview(day,report,'More time for study','review');
    final reviews=await repo.planning.reviews(key);
    expect(reviews.single['reflection'],'More time for study');
    await writer.setProductivityTargetForDate(day,50);
    final corrected=await next.read(weekProvider(day).future);
    expect(corrected.stale,isTrue);
    expect(corrected.saved.single['reflection'],'More time for study');
  });
  test('reject a stale plan and roll back a partially inserted revision',()async{
    await n.saveTask(task('a'),profile:const Profile(minutes:25));
    final snapshot=scope.read(appDataProvider).requireValue;
    final draft=workPool(snapshot,day);
    await n.setTaskCompleted('a',true);
    await expectLater(n.savePlan(day,snapshot,0,30,0,draft,'old'),throwsStateError);
    await expectLater(repo.atomic<void>((tx)async{
      await (tx as SqliteAppRepository).planning.accept(key,0,10,0,draft);
    }),throwsA(anything));
    expect((await repo.planning.readDay(key)).rev,0);
  });
  test('recurrence inherits goal, a duplicate only inherits minutes',()async{
    await n.saveGoal(const Goal('g','Course',[]));
    await n.saveTask(task('a').copyWith(repeat:TaskRepeat.daily),profile:const Profile(minutes:20,goal:'g'));
    await n.setTaskCompleted('a',true);
    final successor=(await repo.loadTasks()).singleWhere((t)=>t.id!='a');
    final copy=(await n.duplicateTask('a'))!;
    final catalog=await repo.planning.catalog();
    expect(catalog.profile('task/${successor.id}').goal,'g');
    expect(catalog.profile('task/${copy.id}').goal,isNull);
    expect(catalog.profile('task/${copy.id}').minutes,20);
  });
  test('upgrading a populated v14 fixture adds empty planning tables',()async{
    final dir=await Directory.systemTemp.createTemp('plan_v14');
    addTearDown(()=>dir.delete(recursive:true));
    final path='${dir.path}/old.db';
    final source=await AppDatabase.open(path:path);
    await SqliteAppRepository(source).upsertTask(task('keep'));
    for(final t in ['plan_results','plan_items','plan_revisions','weekly_reviews','work_profiles','goal_history','milestones','goals']){
      await source.execute('DROP TABLE $t');
    }
    await source.setVersion(14);
    await source.close();
    final upgraded=await AppDatabase.open(path:path);
    try{
      final target=SqliteAppRepository(upgraded);
      expect(await upgraded.getVersion(),15);
      expect((await target.loadTasks()).single.id,'keep');
      expect((await target.planning.catalog()).profiles,isEmpty);
      expect((await target.planning.readDay(key)).rev,0);
      expect(await upgraded.rawQuery('PRAGMA foreign_key_check'),isEmpty);
    }finally{await upgraded.close();}
  });
}
