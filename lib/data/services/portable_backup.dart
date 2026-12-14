import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../../core/utils/ids.dart';
import '../database/app_database.dart';
import '../repositories/sqlite_app_repository.dart';

typedef Bundle=Map<String,dynamic>;
const maxArchive=32*1024*1024;
// Foreign-key parents precede dependants. No identifiers come from the archive.
const tables=['goals','milestones','categories','habits','completions','notes','achievements',
  'tasks','subtasks','task_activities','task_progress_events','task_templates','work_profiles',
  'plan_revisions','plan_items','plan_results','weekly_reviews','goal_history',
  'command_receipts','recurrence_links','effect_queue','daily_revisions','habit_versions',
  'assignments','productivity_target_history','productivity_target_overrides','distraction_categories',
  'distraction_logs','app_usage_records','app_usage_daily_totals','expense_categories','expenses','app_settings'];
const attachments={
 'tasks':['photo_paths_json','audio_paths_json'],
 'task_templates':['photo_paths_json','audio_paths_json'],
 'notes':['photos_json','audio_json','video_json']
};
const _magic=[84,90,75,4];
Future<SecretKey> _derive(String password,List<int> salt)=>Pbkdf2(
  macAlgorithm:Hmac.sha256(),iterations:210000,bits:256
).deriveKey(secretKey:SecretKey(utf8.encode(password)),nonce:salt);

Future<Uint8List> sealBackup((Bundle,String) input)async{
  final random=Random.secure();
  final salt=List.generate(16,(_)=>random.nextInt(256));
  final clear=utf8.encode(jsonEncode(input.$1));
  if(clear.length>maxArchive-48)throw StateError('Backup exceeds 32 MiB.');
  final box=await AesGcm.with256bits().encrypt(clear,secretKey:await _derive(input.$2,salt));
  final out=BytesBuilder(copy:false)..add(_magic)..add(salt)..add(box.concatenation());
  return out.takeBytes();
}
Future<Bundle> unlockBackup((Uint8List,String) input)async{
  final bytes=input.$1;
  if(bytes.length<48||bytes.length>maxArchive||!bytes.take(4).toList().asMap().entries.every((e)=>e.value==_magic[e.key])){
    throw const FormatException('Unsupported backup');
  }
  final box=SecretBox.fromConcatenation(bytes.sublist(20),nonceLength:12,macLength:16);
  final clear=await AesGcm.with256bits().decrypt(box,secretKey:await _derive(input.$2,bytes.sublist(4,20)));
  final data=jsonDecode(utf8.decode(clear)) as Bundle;
  if(data['schema']!=AppDatabase.version||data['format']!=1)throw const FormatException('Incompatible backup version');
  return data;
}

Future<Bundle> snapshot(DatabaseExecutor db,Directory dir)async{
  final all=<String,dynamic>{};
  final media=<String,String>{};
  var size=0;
  for(final name in tables){
    final rows=await db.query(name);
    all[name]=rows.map((r)=>Map<String,Object?>.of(r)).toList();
    for(final row in rows){
      size+=utf8.encode(jsonEncode(row)).length;
      if(size>maxArchive)throw StateError('Backup exceeds 32 MiB.');
      for(final col in attachments[name]??const <String>[]){
        for(final path in (jsonDecode(row[col] as String? ?? '[]') as List).cast<String>()){
          if(media.containsKey(path))continue;
          final file=File(path);
          if(!await file.exists()||!p.isWithin(await dir.resolveSymbolicLinks(),await file.resolveSymbolicLinks())){
            throw StateError('Missing or external attachment. No partial backup was created.');
          }
          size+=((await file.length()+2)~/3)*4;
          if(size>maxArchive)throw StateError('Backup exceeds 32 MiB.');
          media[path]=base64Encode(await file.readAsBytes());
        }
      }
    }
  }
  return {'format':1,'schema':AppDatabase.version,'created':DateTime.now().toUtc().toIso8601String(),'tables':all,'media':media};
}

// Always called inside a single transaction. Old attachments remain intact
// until after the commit. All imported file names are generated locally.
Future<void> importBundle(DatabaseExecutor db,Bundle data,Directory dir,List<File> staged)async{
  if(data['schema']!=AppDatabase.version||data['format']!=1)throw const FormatException('Incompatible backup');
  final rows=data['tables'] as Map;
  final media=data['media'] as Map;
  final paths=<String,String>{};
  await dir.create(recursive:true);
  final triggers=await db.rawQuery("SELECT name,sql FROM sqlite_master WHERE type='trigger' AND (name LIKE 'plan%no_DELETE' OR name='weekly_reviews_no_DELETE')");
  for(final t in triggers){
    await db.execute('DROP TRIGGER "${t["name"]}"');
  }
  for(final name in tables.reversed){await db.delete(name);}
  for(final t in triggers){await db.execute(t['sql'] as String);}
  for(final name in tables){
    final columns=(await db.rawQuery('PRAGMA table_info($name)')).map((r)=>r['name']).toSet();
    final batch=db.batch();
    for(final record in rows[name] as List){
      final row=Map<String,Object?>.from(record as Map);
      if(!columns.containsAll(row.keys))throw const FormatException('Incompatible columns');
      for(final col in attachments[name]??const <String>[]){
        final local=<String>[];
        for(final old in (jsonDecode(row[col] as String? ?? '[]') as List).cast<String>()){
          if(!paths.containsKey(old)){
            final ext=p.extension(old);
            if(!RegExp(r'^([.][A-Za-z0-9]{1,12})?$').hasMatch(ext))throw const FormatException('Invalid media extension');
            final file=File(p.join(dir.path,'${newId()}$ext'));
            staged.add(file);
            final bytes=base64Decode(media[old] as String);
            await file.writeAsBytes(bytes,flush:true);
            if(await file.length()!=bytes.length)throw StateError('Incomplete attachment');
            paths[old]=file.path;
          }
          local.add(paths[old]!);
        }
        row[col]=jsonEncode(local);
      }
      batch.insert(name,row);
    }
    await batch.commit(noResult:true);
  }
  if(paths.length!=media.length||(await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty||
    (await db.rawQuery('PRAGMA integrity_check')).single.values.first!='ok')throw StateError('Backup verification failed');
  final test=SqliteAppRepository(db);
  await test.loadHabits();
  await test.loadTasks();
  await test.loadNotes();
  await test.loadTaskTemplates();
  await test.planning.catalog();
}
