import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart';
import 'package:tickoff_replacement/data/database/app_database.dart';
import 'package:tickoff_replacement/data/repositories/sqlite_app_repository.dart';
import 'package:tickoff_replacement/data/services/portable_backup.dart';
import 'package:tickoff_replacement/domain/models/models.dart';

void main(){
  sqfliteFfiInit();
  databaseFactory=databaseFactoryFfi;
  test('Encrypted portable backup remaps media, authenticates and rolls back invalid rows',()async{
    final db=await AppDatabase.open(path:inMemoryDatabasePath);
    final dir=await Directory.systemTemp.createTemp('v4');
    try{
      final media=File('${dir.path}/example.jpg');
      await media.writeAsBytes([1,2,3]);
      final repo=SqliteAppRepository(db);
      final day=DateTime(2026,12,14);
      await repo.upsertNote(Note(id:'note',createdAt:day,updatedAt:day,body:'Before',photoPaths:[media.path]));
      await repo.saveSetting('execution.week.2026-12-14','0,20,,,,,');
      const pass='test backup phrase';
      final bytes=await sealBackup((await snapshot(db,dir),pass));
      final data=await unlockBackup((bytes,pass));
      bytes.last=bytes.last^1;
      await expectLater(unlockBackup((bytes,pass)),throwsA(anything));
      await repo.deleteNote('note');
      await db.transaction((tx)=>importBundle(tx,data,dir,[]));
      final restored=(await repo.loadNotes()).single;
      expect(restored.photoPaths.single,isNot(media.path));
      expect(await File(restored.photoPaths.single).readAsBytes(),[1,2,3]);
      await repo.saveSetting('after','survives');
      data['tables']['tasks']=[{'unknown_column':1}];
      await expectLater(db.transaction((tx)=>importBundle(tx,data,dir,[])),throwsFormatException);
      expect((await repo.loadSettings())['after'],'survives');
      expect((await repo.loadNotes()).single.body,'Before');
    }finally{await db.close();await dir.delete(recursive:true);}
  },timeout:const Timeout(Duration(minutes:2)));
}
