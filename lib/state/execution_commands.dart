part of 'app_state.dart';

extension ExecutionCommands on AppDataNotifier {
  Future<void> startFocus(String key,int estimate,int limit)=>_submit('startFocus',(tx)async{
    if(activeRun(tx._current)!=null)throw StateError('Finish your current timer first.');
    if(!validMinutes(estimate)||limit<0||limit>1440)throw ArgumentError('Check the duration.');
    final run=FocusRun(newId(),key,groupFor(tx._current,key),estimate,[],tx._now.millisecondsSinceEpoch,limit);
    await tx.saveSetting(focusKey,run.encode());
  });

  Future<void> controlFocus(FocusRun expected,String command)=>_submit('focus',(tx)async{
    final r=activeRun(tx._current);
    if(r==null||r.encode()!=expected.encode())throw StateError('Timer changed. Please try again.');
    final now=tx._now.millisecondsSinceEpoch;
    if(command=='pause'||command=='resume'){
      await tx.saveSetting(focusKey,(command=='pause'?r.pause(now):r.resume(now)).encode());
      return;
    }
    if(command!='discard'){
      if(!['finish','partial','complete'].contains(command))throw ArgumentError('Invalid timer command');
      final done=r.pause(now,finished:command!='partial');
      if(done.logged<1000)throw StateError('Record at least one second before saving.');
      if(command=='complete'){
        final task=r.key.startsWith('task/')?tx._current.taskById(r.key.substring(5)):null;
        if(task==null||task.isCompleted||task.isPaused||task.taskType!=TaskType.standard||
           tx._current.isGroupTask(task)||task.subtasks.isNotEmpty){
          throw StateError('This task changed. Save the session separately.');
        }
        await tx.setTaskCompleted(task.id,true);
      }
      await tx.saveSetting('$historyPrefix${r.id}',done.encode());
    }
    await tx.saveSetting(focusKey,'');
  });

  Future<void> saveWeek(List<String> days)=>_submit('saveWeek',(tx)async{
    if(days.length!=7)throw ArgumentError('Seven days required.');
    for(final s in days.where((s)=>s.isNotEmpty)){
      final n=double.tryParse(s);
      if(n==null||!n.isFinite||n<0||n>1000)throw ArgumentError('Use 0–1000, or leave blank.');
    }
    await tx.saveSetting('$weekPrefix${dateKey(tx._today)}',days.join(','));
    for(final h in tx._current.activeHabits){tx._effect('habit',h.id);}
  });
}
