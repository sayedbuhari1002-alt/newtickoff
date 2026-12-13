import 'package:flutter_test/flutter_test.dart';
import 'package:tickoff_replacement/core/utils/date_utils.dart';
import 'package:tickoff_replacement/domain/logic/habit_engine.dart';
import 'package:tickoff_replacement/domain/logic/productivity_engine.dart';
import 'package:tickoff_replacement/domain/models/models.dart';
import 'package:tickoff_replacement/state/app_data.dart';
import 'package:tickoff_replacement/state/score_book.dart';

import '../support/in_memory_repository.dart';
import 'app_state_test.dart' show containerFor, dataOf, load, sampleTask, today;

void main() {
  final tomorrow=addDays(today,1);
  final key=dateKey(today);
  test('Both quit methods share the same daily slip and penalty',(){
    for(final method in [TrackingMethod.count,TrackingMethod.checklist]){
      final h=Habit(id:'h',title:'Limit',createdAt:today,tracking:method,type:HabitType.quit,
        dailyGoal:2,quitPenalty:3,checklist:const [ChecklistItem(id:'x',title:'X'),ChecklistItem(id:'y',title:'Y')]);
      final r=CompletionRecord(habitId:h.id,dateKey:key,updatedAt:today,count:3,checkedItemIds:const {'x','y'});
      final data=AppData(habits:[h],completions:{h.id:{key:r}});
      expect(HabitEngine(today:today).isSlipped(h,r),isTrue);
      expect(ScoreBook(data,today).read(today).penaltyPoints,3);
      if(method==TrackingMethod.count){
        expect(HabitEngine(today:today).isSlipped(h,r.copyWith(count:2)),isFalse);
      }
    }
  });

  test('Concurrent increments, goal changes and resets use the same committed state',() async {
    final c=containerFor(InMemoryAppRepository());
    final n=await load(c);
    final h=Habit(id:'h',title:'Pages',tracking:TrackingMethod.count,dailyGoal:10,
      productivityPoints:5,createdAt:today);
    await n.saveHabit(h);
    await Future.wait([n.addCount(h,today,4),n.addCount(h,today,6)]);
    await n.saveHabit(h.copyWith(productivityPoints:8));
    final data=dataOf(c);
    final edited=h.copyWith(dailyGoal:20);
    final r=data.recordsFor(h.id)[key];
    expect(HabitEngine(today:tomorrow).isCompleted(edited,r),isTrue);
    expect(ScoreBook(data,tomorrow).read(today).achievementPoints,8);
    await n.resetCount(h,today);
    expect(ScoreBook(dataOf(c),tomorrow).read(today).achievementPoints,0);
  });

  test('Repeating a completion keeps one successor and retains checklist weights',() async {
    final c=containerFor(InMemoryAppRepository());
    final n=await load(c);
    final item=Subtask(id:'s',title:'Read',createdAt:today,difficultyScore:6);
    final task=sampleTask(subtasks:[item]).copyWith(repeat:TaskRepeat.daily,scheduledDate:today);
    await n.saveTask(task);
    for(var i=0;i<3;i++){await n.toggleSubtask(task.id,item.id);}
    final next=dataOf(c).tasks.singleWhere((t)=>t.id!=task.id);
    expect(next.scheduledDate,tomorrow);
    expect(next.subtasks.single.difficultyScore,6);
    expect(next.subtasks.single.isCompleted,isFalse);
    expect(next.subtasks.single.id,isNot(item.id));
  });

  test('A stale editor cannot overwrite another action',() async {
    final c=containerFor(InMemoryAppRepository());
    final n=await load(c);
    final task=sampleTask();
    await n.saveTask(task);
    await expectLater(n.saveTask(task,expectedVersion:task.updatedAt),throwsStateError);
    await n.scheduleTaskForDate(task.id,today);
    expect(dataOf(c).taskById(task.id)!.scheduledDate,today);
  });

  test('An old notification cannot re-complete a reopened task',() async {
    final c=containerFor(InMemoryAppRepository());
    final n=await load(c);
    final task=sampleTask();
    await n.saveTask(task);
    final version=dataOf(c).taskById(task.id)!.updatedAt;
    await n.completeFromNotification(task.id,expectedVersion:version);
    expect(dataOf(c).taskById(task.id)!.isCompleted,isTrue);
    await n.setTaskCompleted(task.id,false);
    await n.completeFromNotification(task.id,expectedVersion:version);
    expect(dataOf(c).taskById(task.id)!.isCompleted,isFalse);
  });

  test('Closed dates and stale usage tickets reject replacement',() async {
    final c=containerFor(InMemoryAppRepository());
    final n=await load(c);
    final request=n.beginUsageCapture();
    n.beginUsageCapture();
    await expectLater(n.replaceAutomaticUsageForDate(today,[],generation:request),throwsStateError);
    await expectLater(n.replaceAutomaticUsageForDate(addDays(today,-1),[]),throwsStateError);
  });

  test('Deletion snapshots never restore a completed task',(){
    final activity=TaskActivity(id:'1',taskId:'a',entityId:'a',entityType:'task',
        eventType:'task_deleted',occurredAt:today,snapshotJson:'{"isCompleted":true,"completedAt":"$key","difficultyScore":5}');
    final result=const ProductivityEngine().calculateDay(date:today,today:tomorrow,target:15,
      currentStateScoringStartDate:today,habits:const [],completions:const {},tasks:const [],
      activities:[activity],progressEvents:const [],assignments:const [],
      distractionCategories:const [],distractionLogs:const [],appUsageRecords:const []);
    expect(result.achievementPoints,0);
  });

  test('A negative raw score adds the deficit to remaining work',(){
    final result=ScoreBook.decode(today,'{"schema":1,"earned":[["A",5000000,"Task",""]],"cost":[["B",15000000,"Usage",""]]}',20);
    expect(result.netScore,0);
    expect(result.deficit,10);
    expect(result.remaining,30);
  });

  test('100000 sessions across a year retain exact totals after indexing',(){
    final start=DateTime(2025);
    final records=<AppUsageRecord>[];
    for(var i=0;i<100000;i++){
      final at=DateTime(2025,1,1+i%365,12,i~/365);
      records.add(AppUsageRecord(id:'$i',categoryId:'c',packageName:'p',
        startAt:at,endAt:at.add(const Duration(seconds:1))));
    }
    final data=AppData(appUsageRecords:records,distractionCategories:[
      DistractionCategory(id:'c',name:'App',severityPointsPerHour:36,createdAt:start),
    ]);
    final book=ScoreBook(data,DateTime(2026));
    double total=0;
    for(var i=0;i<365;i++){
      final day=addDays(start,i);
      final result=book.read(day);
      expect(identical(result,book.read(day)),isTrue);
      total+=result.penaltyPoints;
    }
    expect(total,closeTo(1000,0.000001));
  });

  test('Open-day rate edits produce a new revision without mutating previous evidence',() async {
    final c=containerFor(InMemoryAppRepository());
    final n=await load(c);
    DistractionCategory category(double rate)=>DistractionCategory(id:'c',name:'App',
      severityPointsPerHour:rate,createdAt:today,autoTrack:true,packageNames:const ['p'],
      dailyAllowanceMinutesByPackage:const {'p':30});
    await n.saveDistractionCategory(category(4));
    await n.replaceAutomaticUsageForDate(today,[AppUsageRecord(id:'s',categoryId:'c',packageName:'p',
      startAt:today,endAt:today.add(const Duration(hours:2)),dailyAllowanceMinutes:30)]);
    final original=dataOf(c);
    expect(ScoreBook(original,tomorrow).read(today).penaltyPoints,6);
    await n.saveDistractionCategory(category(8));
    expect(ScoreBook(dataOf(c),tomorrow).read(today).penaltyPoints,12);
    expect(ScoreBook(original,tomorrow).read(today).penaltyPoints,6);
  });
}
