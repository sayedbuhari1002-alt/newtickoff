import 'package:tickoff_replacement/state/app_state.dart' show ExecutionCommands;
import 'package:flutter_test/flutter_test.dart';
import 'package:tickoff_replacement/domain/logic/execution.dart';
import 'package:tickoff_replacement/domain/logic/habit_engine.dart';
import 'package:tickoff_replacement/domain/models/models.dart';
import 'package:tickoff_replacement/state/app_data.dart';
import '../support/in_memory_repository.dart';
import 'app_state_test.dart' show containerFor,load,dataOf;

void main(){
  final day=DateTime(2026,12,14);
  test('Countdown survives pauses, reload and midnight without overlap',(){
    final at=DateTime(2026,12,14,23,55).millisecondsSinceEpoch;
    final run=FocusRun('1','task/a','x',20,[],at,20);
    final paused=run.pause(at+600000);
    final next=FocusRun.decode(paused.encode()).resume(at+1200000);
    expect(next.ended(at+1800000),isTrue);
    final done=next.pause(at+3000000);
    expect(done.logged,1200000);
    expect(done.during(day),300000);
    expect(done.during(DateTime(2026,12,15)),900000);
  });
  test('Single active timer, stale actions rejected and no productivity credit',()async{
    final scope=containerFor(InMemoryAppRepository());
    final n=await load(scope);
    await n.startFocus('habit/h',25,0);
    final run=activeRun(dataOf(scope))!;
    await expectLater(n.startFocus('task/a',5,5),throwsStateError);
    await n.controlFocus(run,'pause');
    await expectLater(n.controlFocus(run,'finish'),throwsStateError);
    await n.controlFocus(activeRun(dataOf(scope))!,'discard');
    expect(activeRun(dataOf(scope)),isNull);
    expect(dataOf(scope).recorded,isEmpty);
  });
  test('Median of comparable sessions ignores partial efforts and outliers',(){
    FocusRun sample(int m,{bool full=true})=>FocusRun('a','task/a','study',60,[(0,m*60000)],null,0,sample:full);
    final a=[sample(80),sample(85),sample(12,full:false)];
    expect(suggestedMinutes(a,'study',60),isNull);
    expect(suggestedMinutes([...a,sample(600)],'study',60),85);
    expect(suggestedMinutes([...a,sample(600)],'other',60),isNull);
  });
  test('Rest excludes a day from expectations without changing earlier weeks',(){
    const d=AppData(settings:{'execution.week.2026-12-14':'0,20,,,,,'});
    expect(d.targetForDate(DateTime(2026,12,7)),15);
    expect(d.targetForDate(day),0);
    expect(d.targetForDate(DateTime(2026,12,15)),20);
    final h=Habit(id:'a',title:'Read',createdAt:day);
    final e=HabitEngine(today:day,settings:d.settings);
    expect(e.isDueOn(h,day,{}),isFalse);
    expect(e.outcomeOn(h,day,{},day),DayOutcome.notScheduled);
  });
  test('Only recent postponements of open work count',(){
    final task=Task(id:'t',title:'Read',createdAt:day,updatedAt:day);
    final d=AppData(tasks:[task],taskActivities:[
      for(final i in [0,1,2,31])TaskActivity(id:'$i',taskId:'t',entityId:'t',entityType:'task',
        eventType:'task_postponed',occurredAt:day.subtract(Duration(days:i)),snapshotJson:'{}')]);
    expect(delays(d,day),{'t':3});
    expect(delays(d.copyWith(tasks:[task.copyWith(isCompleted:true)]),day),isEmpty);
  });
  test('Usage thresholds use the reported day only',(){
    AppData data(int min)=>AppData(distractionCategories:[DistractionCategory(id:'c',name:'Social',autoTrack:true,createdAt:day,
       severityPointsPerHour:1,packageNames:const ['pkg'],dailyAllowanceMinutesByPackage:const {'pkg':20})],
       appUsageDailyTotals:[AppUsageDailyTotal(id:'a',dateKey:'2026-12-14',categoryId:'c',packageName:'pkg',
        androidForegroundMillis:min*60000,reconstructedMillis:0,nativeStatsAvailable:true)]);
    expect(usageAlerts(data(9),'2026-12-14'),isEmpty);
    expect(usageAlerts(data(10),'2026-12-14').single,contains('Halfway'));
    expect(usageAlerts(data(16),'2026-12-14').single,contains('Near limit'));
    expect(usageAlerts(data(20),'2026-12-14').single,contains('Limit reached'));
    expect(usageAlerts(data(20),'2026-12-13'),isEmpty);
  });
}
