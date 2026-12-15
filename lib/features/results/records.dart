import '../../core/utils/date_utils.dart';
import '../../domain/logic/habit_engine.dart';
import '../../domain/models/models.dart';
import '../../state/app_data.dart';

/// An event is retained after reopening a task. Its snapshot, including the
/// deadline, describes the completion at the time it happened.
class Finish {
  const Finish(this.id,this.title,this.at,this.due,this.moved);
  final String id,title;
  final DateTime at;
  final DateTime? due;
  final int moved;
  bool get late => due!=null && dateOnly(at).isAfter(dateOnly(due!));
}

List<Finish> finishes(AppData data){
  final result=<Finish>[];
  final events=data.taskActivities.where((a)=>a.entityType=='task').toList()
    ..sort((a,b)=>a.occurredAt.compareTo(b.occurredAt));
  final moved=<String,int>{};
  final ids=<String>{};
  for(final a in events){
    // Postponing can shift a scheduled day even when there is no deadline.
    // A plain edit of a due date is not a recorded postponement.
    if(a.eventType=='task_postponed'){
      moved[a.taskId]=(moved[a.taskId]??0)+1;
    }
    if(!{'task_completed','task_completed_automatic'}.contains(a.eventType))continue;
    final raw=a.snapshot;
    final due=DateTime.tryParse(raw['dueAt']?.toString()??'')?.toLocal();
    ids.add(a.taskId);
    result.add(Finish(a.taskId,raw['title']?.toString()??data.taskById(a.taskId)?.title??'Removed task',
      a.occurredAt.toLocal(),due,moved[a.taskId]??0));
  }
  for(final t in data.tasks){
    if(t.isCompleted&&t.completedAt!=null&&!ids.contains(t.id)){
      result.add(Finish(t.id,t.title,t.completedAt!.toLocal(),t.dueAt,moved[t.id]??0));
    }
  }
  return result..sort((a,b)=>b.at.compareTo(a.at));
}

class HabitWindow {
  HabitWindow(this.habit,AppData data,HabitEngine rules,DateTime today,List<DateTime> days){
    final records=data.recordsFor(habit.id);
    final start=rules.startDate(habit,records);
    stats=rules.stats(habit,records);
    tally=rules.tallyRange(habit,records,days.first,days.last,start:start);
    for(final day in days){
      final h=rules.rulesOn(habit,day);
      final status=rules.outcomeOn(habit,day,records,start);
      outcomes.add(status);
      final record=records[dateKey(day)];
      if(record==null||day.isBefore(start)||(h.archivedAt!=null&&dateOnly(h.archivedAt!).isBefore(day)))continue;
      final past=day.isBefore(today);
      final value=HabitDay(h,record,historical:past);
      if(value.quit){
        if(value.slipped)points-=past?(record.quitPenalty??h.quitPenalty):h.quitPenalty;
      }else{
        points+=value.fraction*(past?(record.productivityPoints??h.productivityPoints):h.productivityPoints);
      }
    }
  }
  final Habit habit;
  final outcomes=<DayOutcome>[];
  late final HabitStats stats;
  late final Tally tally;
  double points=0;
  int get successful=>outcomes.where((o)=>o==DayOutcome.success).length;
  int together(HabitWindow other)=>[for(var i=0;i<outcomes.length;i++)
    if(outcomes[i]==DayOutcome.success&&other.outcomes[i]==DayOutcome.success)i].length;
}

class Ledger {
  Ledger(Iterable<Expense> rows){
    for(final e in rows){
      if(e.isIncome){income+=e.amountPaise;}else{spent+=e.amountPaise;}
    }
  }
  int income=0,spent=0;
  int get net=>income-spent;
}
DateTime noteDay(Note n)=>dateOnly(n.logDate??n.periodDate??n.createdAt);
bool onDay(Note n,DateTime day)=>n.noteType!=NoteType.monthly&&n.noteType!=NoteType.yearly&&isSameDay(noteDay(n),day);
