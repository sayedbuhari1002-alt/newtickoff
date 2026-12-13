import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

/// Runs during bootstrap before any repositories or background writers open.
/// The backup stays in the app's private database directory. External media
/// is referenced by path and must be backed up separately.
class UpgradeBackup {
  static Future<void> prepare(String path, int targetVersion) async {
    if (path == inMemoryDatabasePath || !await File(path).exists()) return;
    final db = await openDatabase(path, singleInstance: false);
    final int oldVersion;
    try {
      oldVersion = await db.getVersion();
      if (oldVersion == 0 || oldVersion >= targetVersion) return;
      final check = await db.rawQuery('PRAGMA integrity_check');
      if (check.length != 1 || check.single.values.first != 'ok') {
        throw StateError('Database integrity check failed. Upgrade cancelled.');
      }
      if (await File('$path-wal').exists()) {
        final status = await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
        if (status.single.values.first != 0) {
          throw StateError('Database is busy. Upgrade cancelled.');
        }
      }
    } finally {
      await db.close();
    }
    final wal = File('$path-wal');
    if (await wal.exists() && await wal.length() != 0) {
      throw StateError('Uncommitted database pages remain. Upgrade cancelled.');
    }
    final source = File(path);
    final digest = await sha256.bind(source.openRead()).first;
    final destination = '$path.v$oldVersion.$digest.bak';
    final existing = File(destination);
    if (await existing.exists() &&
        await sha256.bind(existing.openRead()).first == digest) {
      return;
    }
    final temp = File('$destination.partial');
    try {
      await source.copy(temp.path);
      final handle = await temp.open(mode: FileMode.append);
      try {
        await handle.flush();
      } finally {
        await handle.close();
      }
      if (await sha256.bind(temp.openRead()).first != digest) {
        throw StateError('Backup verification failed. Upgrade cancelled.');
      }
      await temp.rename(destination);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}
