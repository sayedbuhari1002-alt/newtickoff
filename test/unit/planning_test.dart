import 'package:flutter_test/flutter_test.dart';
import 'package:tickoff_replacement/domain/logic/planning_engine.dart';
import 'package:tickoff_replacement/domain/models/models.dart';
import 'package:tickoff_replacement/domain/models/planning.dart';
import 'package:tickoff_replacement/state/app_data.dart';

void main(){
  const a=Work('task/a','Apply',15,1,2,{'type':'done'});
  const b=Work('task/b','Lab',45,2,2,{'type':'done'},linked:true);
  const c=Work('habit/c','Read',20,3,1,{'type':'tick'});
  const d=Work('task/d','Course',120,3,1,{'type':'done'});
  const pool=[a,b,c,d];
  final day=DateTime(2026,12,14);
  test('Milestone weight stays independent from task completion',(){
    const g=Goal('g','Study',[Milestone('1','Read',2,'today'),Milestone('2','Lab',3)]);
    expect(g.progress,.4);
    expect(g.edit(milestones:[]).progress,isNull);
    expect(g.edit(archive:true).progress,.4);
  });
  test('A missing or invalid estimate is never free work',(){
    for(final m in [null,0,-1,1441]){
      expect(draftPlan([a.withMinutes(m)],90,10),isEmpty);
      expect(chooseNext([a.withMinutes(m)],30,{}),isNull);
    }
  });
  test('One ordered draft, no duplicates, reserve protected at every capacity',(){
    expect(draftPlan([d,a,c,b,a],90,10),[a,b,c]);
    expect(draftPlan(pool,45,10),[a,c]);
    expect(()=>draftPlan(pool,30,31),throwsArgumentError);
    for(var n=1;n<=1440;n++){
      final selected=draftPlan(pool,n,n~/10);
      expect(selected.fold<int>(0,(total,w)=>total+w.minutes!),lessThanOrEqualTo(n-n~/10));
    }
  });
  test('Do next considers time, skips, priority and overdue status',(){
    expect(chooseNext(pool,30,{}),a);
    expect(chooseNext(pool,30,{a.key}),c);
    expect(chooseNext(pool,50,{a.key}),b);
    expect(chooseNext(pool,10,{}),isNull);
    const late=Work('task/x','Late',30,0,0,{});
    expect(chooseNext([...pool,late],30,{}),late);
    expect(chooseNext([...pool,late],20,{}),a);
  });
  test('A group and a habit link never create duplicate work',(){
    Task task(String id)=>Task(id:id,title:id,createdAt:day,updatedAt:day,scheduledDate:day);
    final data=AppData(tasks:[
      task('group').copyWith(isGroup:true),task('child').copyWith(parentTaskId:'group'),
      task('paused').copyWith(isPaused:true),task('future').copyWith(scheduledDate:DateTime(2026,12,15)),
    ],habits:[Habit(id:'h',title:'Read',createdAt:day),Habit(id:'q',title:'Quit',createdAt:day,type:HabitType.quit)]);
    expect(workPool(data,day).map((e)=>e.key),unorderedEquals(['task/child','habit/h']));
  });
  test('A changed count target cannot rewrite the original promise',(){
    final data=AppData(habits:[Habit(id:'h',title:'Read',tracking:TrackingMethod.count,unit:'pages',createdAt:day,dailyGoal:20)],
      completions:{'h':{'2026-12-14':CompletionRecord(habitId:'h',dateKey:'2026-12-14',count:10,updatedAt:day)}});
    const item=Commitment('habit/h',20,{'type':'count','target':10,'unit':'pages'},'open');
    expect(outcomeFor(data,'2026-12-14',item),'met');
    expect(outcomeFor(data.copyWith(completions:{}),'2026-12-14',item),'open');
  });
  test('Weekly boundaries use calendar dates and Monday starts',(){
    expect(mondayOf(DateTime(2026,12,20)),day);
    expect(mondayOf(DateTime(2027,1,1)),DateTime(2026,12,28));
  });
}
