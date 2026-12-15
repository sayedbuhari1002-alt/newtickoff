import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickoff_replacement/core/utils/date_utils.dart';
import 'package:tickoff_replacement/domain/logic/habit_engine.dart';
import 'package:tickoff_replacement/domain/models/models.dart';
import 'package:tickoff_replacement/features/results/records.dart';
import 'package:tickoff_replacement/state/app_data.dart';
import '../support/test_helpers.dart';
import '../support/in_memory_repository.dart';
import 'app_state_test.dart' show containerFor,load,dataOf;
import 'package:tickoff_replacement/domain/logic/execution.dart';
import 'package:tickoff_replacement/state/app_state.dart' show ExecutionCommands;

void main(){
  test('Habit comparison respects creation, shared dates and the current open day',(){
    final a=sampleHabit(id:'a'),b=sampleHabit(id:'b',created:kToday);
    final data=AppData(habits:[a,b],completions:{
      'a':{'2026-10-26':doneOn('a',addDays(kToday,-1)),dateKey(kToday):doneOn('a',kToday)},
      'b':{dateKey(kToday):doneOn('b',kToday)},
    });
    final engine=HabitEngine(today:kToday);
    final days=daysEndingAt(kToday);
    final left=HabitWindow(a,data,engine,kToday,days);
    final right=HabitWindow(b,data,engine,kToday,days);
    expect(left.together(right),1);
    expect(left.stats.currentStreak,2);
    expect(right.outcomes.first,DayOutcome.beforeStart);
    expect(right.tally.expected,1);
    expect(right.tally.rate,1);
  });
  test('Completion events retain their title and use the deadline day after reopening',(){
    TaskActivity event(String kind,int hour,int deadline)=>TaskActivity(id:'$hour',taskId:'a',entityId:'a',
      entityType:'task',eventType:kind,occurredAt:DateTime(2026,10,27,hour),
      snapshotJson:jsonEncode({'dueAt':DateTime(2026,10,deadline).toIso8601String(),'title':'Title $hour'}));
    final entries=finishes(AppData(taskActivities:[event('task_reopened',19,27),
      event('task_created',9,25),event('task_postponed',14,27),event('task_completed',18,27),event('task_completed',10,25)]));
    expect(entries.length,2);
    expect(entries.first.title,'Title 18');
    expect(entries.first.late,isFalse);
    expect(entries.first.moved,1);
    expect(entries.last.late,isTrue);
  });
  test('Transactions retain paise and monthly notes do not appear on day one',(){
    Expense item(int amount,TransactionType type)=>Expense(id:'$amount',amountPaise:amount,transactionType:type,
      expenseDate:kToday,createdAt:kToday,updatedAt:kToday);
    final totals=Ledger([item(10001,TransactionType.income),item(2502,TransactionType.expense)]);
    expect(totals.net,7499);
    final n=Note(id:'1',noteType:NoteType.monthly,periodDate:DateTime(2026,10),createdAt:kToday,updatedAt:kToday);
    expect(onDay(n,DateTime(2026,10)),isFalse);
  });

  test('Postponement counts even when a task has no deadline',(){
    TaskActivity event(int minute,String kind)=>TaskActivity(id:'$minute',taskId:'t',entityId:'t',entityType:'task',
      eventType:kind,occurredAt:DateTime(2026,10,27,12,minute),snapshotJson:'{}');
    expect(finishes(AppData(taskActivities:[event(1,'task_postponed'),event(3,'task_completed')])).single.moved,1);
  });
  test('Save and complete publishes one session and one completion, even after a retry',()async{
    final repo=InMemoryAppRepository();
    final now=kToday.millisecondsSinceEpoch;
    final run=FocusRun('id','task/a','group',25,[(now,now+61000)],null,0);
    repo.tasks['a']=Task(id:'a',title:'Read',createdAt:kToday,updatedAt:kToday);
    repo.settings[focusKey]=run.encode();
    final scope=containerFor(repo);
    final writer=await load(scope);
    await writer.controlFocus(run,'complete');
    await expectLater(writer.controlFocus(run,'complete'),throwsStateError);
    final data=dataOf(scope);
    expect(activeRun(data),isNull);
    expect(history(data).single.logged,61000);
    expect(finishes(data).single.title,'Read');
    expect(data.taskById('a')!.isCompleted,isTrue);
  });
  test('Timer stays available if its task was deleted before saving',()async{
    final repo=InMemoryAppRepository();
    final run=FocusRun('id','task/a','group',25,[(0,61000)],null,0);
    repo.settings[focusKey]=run.encode();
    final scope=containerFor(repo);
    final writer=await load(scope);
    await expectLater(writer.controlFocus(run,'complete'),throwsStateError);
    expect(activeRun(dataOf(scope))?.id,'id');
    expect(history(dataOf(scope)),isEmpty);
  });
}
