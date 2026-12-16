import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:tickoff_replacement/core/utils/date_utils.dart';
import 'package:tickoff_replacement/data/database/app_database.dart';
import 'package:tickoff_replacement/data/repositories/sqlite_app_repository.dart';
import 'package:tickoff_replacement/domain/logic/execution.dart';
import 'package:tickoff_replacement/domain/models/models.dart';
import 'package:tickoff_replacement/features/results/records.dart';
import 'package:tickoff_replacement/state/app_state.dart';
import 'package:tickoff_replacement/state/score_book.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  final today = DateTime(2026,12,16);
  Task item(String id, int? age, {bool open=false, bool group=false, String? parent}) =>
    Task(id:id,title:id,createdAt:addDays(today,-120),updatedAt:today,
      completedAt:age==null?null:addDays(today,-age),isCompleted:!open,
      parentTaskId:parent,isGroup:group);
  test('SQLite cleanup keeps live groups, saved scores and history and can safely repeat', () async {
    final db=await AppDatabase.open(path:inMemoryDatabasePath);
    final repo=SqliteAppRepository(db);
    final scope=ProviderContainer(overrides:[
      repositoryProvider.overrideWithValue(repo),
      todayProvider.overrideWithValue(today),
    ]);
    addTearDown(() async {scope.dispose();await db.close();});
    for(final t in [
      item('expired',60),item('young',59),item('missing',null),item('reopened',90,open:true),
      item('group',null,open:true,group:true),item('child',80,parent:'group'),
      item('closed',75,group:true),item('finished',77,parent:'closed'),item('timer',81),
    ]){
      await repo.upsertTask(t);
    }
    await repo.saveSetting(focusKey,FocusRun('a','task/timer','study',30,[],null,0).encode());
    final key=dateKey(addDays(today,-60));
    const snapshot='{"schema":1,"earned":[["expired",5000000,"Task",""]],"cost":[]}';
    await repo.recordDay(key,'test',snapshot);
    await scope.read(appDataProvider.future);
    final writer=scope.read(appDataProvider.notifier);
    await writer.expireCompletedTasks();
    await writer.expireCompletedTasks();
    await writer.reload();
    final data=scope.read(appDataProvider).requireValue;
    expect(data.tasks.map((t)=>t.id),unorderedEquals(['young','missing','reopened','group','child','timer']));
    expect(data.recorded[key],snapshot);
    expect(ScoreBook(data,today).read(addDays(today,-60)).netScore,5);
    expect(finishes(data).where((f)=>f.id=='expired'),hasLength(1));
    expect(data.taskActivities.where((e)=>e.eventType=='task_deleted'),hasLength(3));
  });
}
