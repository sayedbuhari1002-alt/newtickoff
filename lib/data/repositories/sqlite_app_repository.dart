import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import '../../domain/models/models.dart';
import '../../core/utils/date_utils.dart';
import 'app_repository.dart';
import 'planning_store.dart';

/// SQLite-backed [AppRepository].
class SqliteAppRepository implements AppRepository, CommandStore, PlanningAccess {
  @override
  PlanningStore get planning => PlanningStore(_db);
  SqliteAppRepository(this._db);


  final DatabaseExecutor _db;

  Future<T> _transaction<T>(Future<T> Function(Transaction) body) {
    final db = _db;
    if (db is Transaction) return body(db);
    return (db as Database).transaction(body);
  }

  @override
  Future<T> atomic<T>(Future<T> Function(AppRepository) action) =>
      _transaction((tx) => action(SqliteAppRepository(tx)));

  /// Claim in the same transaction as the write. A rollback releases the ID.
  @override
  Future<bool> claimAction(String id, String digest) async {
    if (_db is! Transaction) throw StateError('Action requires a transaction.');
    final rows = await _db.query('command_receipts',
        where: 'action_id = ?', whereArgs: [id], limit: 1);
    if (rows.isNotEmpty) {
      if (rows.single['payload_sha256'] != digest) {
        throw StateError('Action ID was reused with different input.');
      }
      return false;
    }
    await _db.insert('command_receipts', {
      'action_id': id,
      'payload_sha256': digest,
      'committed_at': DateTime.now().toUtc().toIso8601String(),
    });
    return true;
  }

  @override
  Future<String?> anchorsFor(String taskId) async {
    final rows=await _db.query('recurrence_links',where:'successor=?',whereArgs:[taskId]);
    return rows.isEmpty ? null : rows.first['anchor_json'] as String;
  }

  @override
  Future<bool> reserveSuccessor(String previous, String next, String anchors) async {
    final rows=await _db.query('recurrence_links',where:'successor=?',whereArgs:[previous]);
    final parent=rows.isEmpty ? null : rows.first;
    await _db.insert('recurrence_links',{
      'predecessor':previous,'successor':next,'series':parent?['series'] ?? previous,
      'ordinal':((parent?['ordinal'] as int?) ?? 0)+1,'anchor_json':anchors,
    },conflictAlgorithm:ConflictAlgorithm.ignore);
    return Sqflite.firstIntValue(await _db.rawQuery('SELECT changes()')) == 1;
  }

  @override
  Future<void> enqueueEffect(String scope,String token) async {
    await _db.insert('effect_queue',{'scope':scope,'token':token},conflictAlgorithm:ConflictAlgorithm.replace);
  }

  @override
  Future<Map<String,String>> pendingEffects() async => {
    for(final row in await _db.query('effect_queue')) row['scope'] as String:row['token'] as String,
  };

  @override
  Future<void> acknowledge(String scope,String token) async {
    await _db.delete('effect_queue',where:'scope=? AND token=?',whereArgs:[scope,token]);
  }

  @override
  Future<void> saveDefinition(Habit habit,String effective) async {
    await _db.insert('habit_versions',{'habit_id':habit.id,'effective':effective,
      'definition':jsonEncode(habit.toJson())},conflictAlgorithm:ConflictAlgorithm.replace);
  }

  @override
  Future<Map<String,Map<String,Habit>>> definitions() async {
    final result=<String,Map<String,Habit>>{};
    for(final row in await _db.query('habit_versions',orderBy:'effective DESC')){
      (result[row['habit_id'] as String] ??= {})[row['effective'] as String]=
          Habit.fromJson(jsonDecode(row['definition'] as String) as Map<String,dynamic>);
    }
    return result;
  }

  @override
  Future<void> recordDay(String day,String reason,String score) async {
    final rows=await _db.query('daily_revisions',where:'day=?',whereArgs:[day],orderBy:'revision DESC',limit:1);
    if(rows.isNotEmpty && rows.first['score']==score) return;
    await _db.insert('daily_revisions',{'day':day,'revision':rows.isEmpty ? 1 : (rows.first['revision'] as int)+1,
        'reason':reason,'score':score,'recorded_at':DateTime.now().toUtc().toIso8601String()});
  }

  @override
  Future<Map<String,String>> recordedDays(String start,String end) async => {
    for(final row in await _db.rawQuery('''SELECT day,score FROM daily_revisions d
      WHERE day BETWEEN ? AND ? AND revision=(SELECT max(revision) FROM daily_revisions WHERE day=d.day)''',[start,end]))
      row['day'] as String:row['score'] as String,
  };


  /// Update-then-insert. Deliberately not `INSERT OR REPLACE`: replacing a
  /// parent row would fire ON DELETE CASCADE and wipe the habit's history.
  Future<void> _upsert(
    DatabaseExecutor executor,
    String table,
    Map<String, Object?> row,
  ) async {
    final int updated = await executor.update(
      table,
      row,
      where: 'id = ?',
      whereArgs: <Object?>[row['id']],
    );
    if (updated == 0) await executor.insert(table, row);
  }

  // ------------------------------------------------------------- app settings

  @override
  Future<Map<String, String>> loadSettings() async {
    final List<Map<String, Object?>> rows = await _db.query('app_settings');
    return <String, String>{
      for (final Map<String, Object?> row in rows)
        row['setting_key'] as String: row['setting_value'] as String,
    };
  }

  @override
  Future<void> saveSetting(String key, String value) async {
    final int changed = await _db.update(
      'app_settings',
      <String, Object?>{'setting_key': key, 'setting_value': value},
      where: 'setting_key = ?',
      whereArgs: <Object?>[key],
    );
    if (changed == 0) {
      await _db.insert('app_settings', <String, Object?>{
        'setting_key': key,
        'setting_value': value,
      });
    }
  }

  // ------------------------------------------------------------------ habits

  @override
  Future<List<Habit>> loadHabits() async {
    final List<Map<String, Object?>> rows = await _db.query('habits');
    final List<Habit> habits = <Habit>[];
    for (final Map<String, Object?> row in rows) {
      try {
        habits.add(_habitFromRow(row));
      } catch (e) {
        debugPrint('Skipping unreadable habit row: $e');
      }
    }
    return habits;
  }

  @override
  Future<void> upsertHabit(Habit habit) async {
    await _transaction((Transaction txn) async {
      await _upsert(txn, 'habits', _habitToRow(habit));
    });
  }

  @override
  Future<void> deleteHabit(String habitId) async {
    await _db.delete('habit_versions',where:'habit_id=?',whereArgs:[habitId]);
    await _db.delete('habits', where: 'id = ?', whereArgs: <Object?>[habitId]);
  }

  Map<String, Object?> _habitToRow(Habit h) {
    final Map<String, dynamic> j = h.toJson();
    return <String, Object?>{
      'id': h.id,
      'title': h.title,
      'description': h.description,
      'icon_key': h.iconKey,
      'color': h.colorValue,
      'type': h.type.name,
      'tracking': h.tracking.name,
      'schedule_json': jsonEncode(j['schedule']),
      'reminder_json': jsonEncode(j['reminder']),
      'category_id': h.categoryId,
      'show_streaks': h.showStreaksOnTimeline ? 1 : 0,
      'daily_goal': h.dailyGoal,
      'unit': h.unit,
      'step': h.step,
      'checklist_json': jsonEncode(j['checklist']),
      'created_at': h.createdAt.toIso8601String(),
      'archived_at': h.archivedAt?.toIso8601String(),
      'sort_order': h.sortOrder,
      'productivity_points': h.productivityPoints,
      'quit_penalty': h.quitPenalty,
    };
  }

  Habit _habitFromRow(Map<String, Object?> r) {
    return Habit.fromJson(<String, dynamic>{
      'id': r['id'],
      'title': r['title'],
      'description': r['description'],
      'iconKey': r['icon_key'],
      'colorValue': r['color'],
      'type': r['type'],
      'tracking': r['tracking'],
      'schedule': jsonDecode(r['schedule_json'] as String),
      'reminder': jsonDecode(r['reminder_json'] as String),
      'categoryId': r['category_id'],
      'showStreaksOnTimeline': (r['show_streaks'] as int? ?? 1) != 0,
      'dailyGoal': r['daily_goal'],
      'unit': r['unit'],
      'step': r['step'],
      'checklist': jsonDecode(r['checklist_json'] as String),
      'createdAt': r['created_at'],
      'archivedAt': r['archived_at'],
      'sortOrder': r['sort_order'],
      'productivityPoints': r['productivity_points'],
      'quitPenalty': r['quit_penalty'],
    });
  }

  // -------------------------------------------------------------- categories

  @override
  Future<List<HabitCategory>> loadCategories() async {
    final List<Map<String, Object?>> rows = await _db.query('categories');
    return rows
        .map(
          (Map<String, Object?> r) => HabitCategory(
            id: r['id'] as String,
            name: (r['name'] as String?) ?? '',
            iconKey: r['icon_key'] as String?,
            sortOrder: (r['sort_order'] as int?) ?? 0,
          ),
        )
        .toList();
  }

  @override
  Future<void> upsertCategory(HabitCategory c) async {
    await _transaction((Transaction txn) async {
      await _upsert(txn, 'categories', <String, Object?>{
        'id': c.id,
        'name': c.name,
        'icon_key': c.iconKey,
        'sort_order': c.sortOrder,
      });
    });
  }

  @override
  Future<void> deleteCategory(String categoryId) async {
    await _db.delete(
      'categories',
      where: 'id = ?',
      whereArgs: <Object?>[categoryId],
    );
  }

  // ------------------------------------------------------------- completions

  @override
  Future<List<CompletionRecord>> loadCompletions() async {
    final List<Map<String, Object?>> rows = await _db.query('completions');
    final List<CompletionRecord> records = <CompletionRecord>[];
    for (final Map<String, Object?> r in rows) {
      try {
        records.add(
          CompletionRecord.fromJson(<String, dynamic>{
            'habitId': r['habit_id'],
            'dateKey': r['date_key'],
            'done': (r['done'] as int? ?? 0) != 0,
            'count': r['count_value'],
            'checkedItemIds': jsonDecode(r['checked_ids_json'] as String),
            'slipped': (r['slipped'] as int? ?? 0) != 0,
            'productivityPoints': r['productivity_points'],
            'quitPenalty': r['quit_penalty'],
            'habitType': r['habit_type'],
            'trackingMethod': r['tracking_method'],
            'dailyGoalSnapshot': r['daily_goal_snapshot'],
            'checklistItemIds': r['checklist_ids_snapshot_json'] == null ? null : jsonDecode(r['checklist_ids_snapshot_json'] as String),
            'updatedAt': r['updated_at'],
          }),
        );
      } catch (e) {
        debugPrint('Skipping unreadable completion row: $e');
      }
    }
    return records;
  }

  @override
  Future<void> upsertCompletion(CompletionRecord r) async {
    // Safe to REPLACE: completions are leaf rows and (habit_id, date_key) is
    // the primary key, so there can never be two records for one habit/day.
    await _db.insert(
      'completions',
      <String, Object?>{
        'habit_id': r.habitId,
        'date_key': r.dateKey,
        'done': r.done ? 1 : 0,
        'count_value': r.count,
        'checked_ids_json': jsonEncode(r.checkedItemIds.toList()..sort()),
        'slipped': r.slipped ? 1 : 0,
        'productivity_points': r.productivityPoints ?? 1.0,
        'quit_penalty': r.quitPenalty ?? 2.0,
        'habit_type': r.habitType,
        'tracking_method': r.trackingMethod,
        'daily_goal_snapshot': r.dailyGoalSnapshot,
        'checklist_ids_snapshot_json': r.checklistItemIds == null ? null : jsonEncode(r.checklistItemIds!.toList()..sort()),
        'updated_at': r.updatedAt.toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deleteCompletion(String habitId, String dateKey) async {
    await _db.delete(
      'completions',
      where: 'habit_id = ? AND date_key = ?',
      whereArgs: <Object?>[habitId, dateKey],
    );
  }

  // ------------------------------------------------------------------- notes

  @override
  Future<List<Note>> loadNotes() async {
    final List<Map<String, Object?>> rows = await _db.query('notes');
    final List<Note> notes = <Note>[];
    for (final Map<String, Object?> r in rows) {
      try {
        notes.add(
          Note.fromJson(<String, dynamic>{
            'id': r['id'],
            'habitId': r['habit_id'],
            'logDate': r['log_date'] == null ? null : '${r['log_date']}T00:00:00',
            'noteType': r['note_type'] ?? (r['log_date'] == null ? 'general' : 'daily'),
            'periodDate': r['period_date'] == null ? null : '${r['period_date']}T00:00:00',
            'title': r['title'],
            'body': r['body'],
            'createdAt': r['created_at'],
            'updatedAt': r['updated_at'],
            'photoPaths': jsonDecode(r['photos_json'] as String),
            'audioPaths': jsonDecode(r['audio_json'] as String),
            'videoPaths': jsonDecode(r['video_json'] as String? ?? '[]'),
          }),
        );
      } catch (e) {
        debugPrint('Skipping unreadable note row: $e');
      }
    }
    return notes;
  }

  @override
  Future<void> upsertNote(Note n) async {
    await _transaction((Transaction txn) async {
      await _upsert(txn, 'notes', <String, Object?>{
        'id': n.id,
        'habit_id': n.habitId,
        'log_date': n.logDate == null ? null : dateKey(n.logDate!),
        'note_type': n.habitId == null ? n.noteType.name : 'daily',
        'period_date': n.periodDate == null ? null : dateKey(n.periodDate!),
        'title': n.title,
        'body': n.body,
        'created_at': n.createdAt.toIso8601String(),
        'updated_at': n.updatedAt.toIso8601String(),
        'photos_json': jsonEncode(n.photoPaths),
        'audio_json': jsonEncode(n.audioPaths),
        'video_json': jsonEncode(n.videoPaths),
      });
    });
  }

  @override
  Future<void> deleteNote(String noteId) async {
    await _db.delete('notes', where: 'id = ?', whereArgs: <Object?>[noteId]);
  }

  // -------------------------------------------------------------- expenses

  @override
  Future<List<Expense>> loadExpenses() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'expenses',
      orderBy: 'expense_date DESC, created_at DESC',
    );
    return rows.map((Map<String, Object?> row) {
      final String date = row['expense_date'] as String;
      return Expense(
        id: row['id'] as String,
        amountPaise: (row['amount_paise'] as num).toInt(),
        expenseDate: DateTime.tryParse('${date}T00:00:00') ?? DateTime.now(),
        categoryId: row['category_id'] as String?,
        description: row['description'] as String? ?? '',
        paymentMethod: row['payment_method'] as String? ?? '',
        transactionType: enumByName(TransactionType.values, row['transaction_type'], TransactionType.expense),
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.now(),
        updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? '') ?? DateTime.now(),
      );
    }).toList();
  }

  @override
  Future<void> upsertExpense(Expense expense) async {
    await _upsert(_db, 'expenses', <String, Object?>{
      'id': expense.id,
      'amount_paise': expense.amountPaise,
      'expense_date': dateKey(expense.expenseDate),
      'category_id': expense.categoryId,
      'description': expense.description,
      'payment_method': expense.paymentMethod,
      'transaction_type': expense.transactionType.name,
      'created_at': expense.createdAt.toIso8601String(),
      'updated_at': expense.updatedAt.toIso8601String(),
    });
  }

  @override
  Future<void> deleteExpense(String expenseId) async {
    await _db.delete('expenses', where: 'id = ?', whereArgs: <Object?>[expenseId]);
  }

  @override
  Future<List<ExpenseCategory>> loadExpenseCategories() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'expense_categories',
      orderBy: 'sort_order ASC, name COLLATE NOCASE ASC',
    );
    return rows.map((Map<String, Object?> row) => ExpenseCategory(
      id: row['id'] as String,
      name: row['name'] as String,
      iconKey: row['icon_key'] as String? ?? 'category',
      colorValue: row['color_value'] as int? ?? 0xFFA78BFA,
      sortOrder: row['sort_order'] as int? ?? 0,
      isBuiltIn: (row['is_builtin'] as int? ?? 0) != 0,
      transactionType: enumByName(TransactionType.values, row['transaction_type'], TransactionType.expense),
    )).toList();
  }

  @override
  Future<void> upsertExpenseCategory(ExpenseCategory category) async {
    await _upsert(_db, 'expense_categories', <String, Object?>{
      'id': category.id,
      'name': category.name.trim(),
      'icon_key': category.iconKey,
      'color_value': category.colorValue,
      'sort_order': category.sortOrder,
      'is_builtin': category.isBuiltIn ? 1 : 0,
      'transaction_type': category.transactionType.name,
    });
  }

  @override
  Future<void> deleteExpenseCategory(String categoryId) async {
    await _db.delete(
      'expense_categories',
      where: 'id = ? AND is_builtin = 0',
      whereArgs: <Object?>[categoryId],
    );
  }

  // -------------------------------------------------------------------- tasks

  @override
  Future<List<Task>> loadTasks() async {
    final List<Map<String, Object?>> taskRows = await _db.query('tasks');
    final List<Map<String, Object?>> subtaskRows = await _db.query(
      'subtasks', orderBy: 'task_id ASC, sort_order ASC',
    );
    final Map<String, List<Subtask>> byTask = <String, List<Subtask>>{};
    for (final Map<String, Object?> row in subtaskRows) {
      final Subtask subtask = Subtask(
        id: row['id'] as String,
        title: row['title'] as String,
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
        dueAt: DateTime.tryParse(row['due_at'] as String? ?? ''),
        reminderAt: DateTime.tryParse(row['reminder_at'] as String? ?? ''),
        difficultyScore: (row['difficulty_score'] as num?)?.toDouble() ?? 1.0,
        isCompleted: (row['is_completed'] as int? ?? 0) != 0,
        completedAt: DateTime.tryParse(row['completed_at'] as String? ?? ''),
        sortOrder: (row['sort_order'] as int?) ?? 0,
      );
      byTask.putIfAbsent(row['task_id'] as String, () => <Subtask>[]).add(subtask);
    }
    final List<Task> tasks = <Task>[];
    for (final Map<String, Object?> row in taskRows) {
      try {
        final Task task = Task(
          id: row['id'] as String,
          title: row['title'] as String,
          description: row['description'] as String? ?? '',
          dueAt: DateTime.tryParse(row['due_at'] as String? ?? ''),
          reminderAt: DateTime.tryParse(row['reminder_at'] as String? ?? ''),
          scheduledDate: DateTime.tryParse(row['scheduled_date'] as String? ?? ''),
          priority: TaskPriority.values.firstWhere(
            (TaskPriority p) => p.name == row['priority'],
            orElse: () => TaskPriority.medium,
          ),
          category: row['category'] as String? ?? '',
          iconKey: row['icon_key'] as String? ?? 'task',
          colorValue: row['color_value'] as int? ?? 0xFFA78BFA,
          isCompleted: (row['is_completed'] as int? ?? 0) != 0,
          completedAt: DateTime.tryParse(row['completed_at'] as String? ?? ''),
          isPaused: (row['is_paused'] as int? ?? 0) != 0,
          repeat: TaskRepeat.values.firstWhere(
            (TaskRepeat v) => v.name == row['repeat_rule'],
            orElse: () => TaskRepeat.none,
          ),
          notes: row['notes'] as String? ?? '',
          photoPaths: (jsonDecode(row['photo_paths_json'] as String? ?? '[]') as List).whereType<String>().toList(),
          audioPaths: (jsonDecode(row['audio_paths_json'] as String? ?? '[]') as List).whereType<String>().toList(),
          subtasks: byTask[row['id']] ?? const <Subtask>[],
          parentTaskId: row['parent_task_id'] as String?,
          isGroup: (row['is_group'] as int? ?? 0) != 0,
          taskType: TaskType.values.firstWhere((TaskType v) => v.name == row['task_type'], orElse: () => TaskType.standard),
          progressMode: TaskProgressMode.values.firstWhere((TaskProgressMode v) => v.name == row['progress_mode'], orElse: () => TaskProgressMode.percentage),
          progressValue: (row['progress_value'] as num?)?.toDouble() ?? 0,
          progressTarget: (row['progress_target'] as num?)?.toDouble() ?? 100,
          progressUnit: row['progress_unit'] as String? ?? '',
          difficultyScore: (row['difficulty_score'] as num?)?.toDouble() ?? 1.0,
          sortOrder: (row['sort_order'] as int?) ?? 0,
          createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
          updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
        );
        tasks.add(task);
      } catch (e) {
        debugPrint('Skipping unreadable task row: $e');
      }
    }
    return tasks;
  }

  @override
  Future<void> upsertTask(Task task) async {
    await _transaction((Transaction txn) async {
      final Map<String, Object?> row = <String, Object?>{
        'id': task.id,
        'title': task.title.trim(),
        'description': task.description,
        'due_at': task.dueAt?.toIso8601String(),
        'reminder_at': task.reminderAt?.toIso8601String(),
        'priority': task.priority.name,
        'category': task.category,
        'icon_key': task.iconKey,
        'color_value': task.colorValue,
        'is_completed': task.isCompleted ? 1 : 0,
        'completed_at': task.completedAt?.toIso8601String(),
        'is_paused': task.isPaused ? 1 : 0,
        'repeat_rule': task.repeat.name,
        'notes': task.notes,
        'photo_paths_json': jsonEncode(task.photoPaths),
        'audio_paths_json': jsonEncode(task.audioPaths),
        'parent_task_id': task.parentTaskId,
        'is_group': task.isGroup ? 1 : 0,
        'task_type': task.taskType.name,
        'progress_mode': task.progressMode.name,
        'progress_value': task.progressValue,
        'progress_target': task.progressTarget,
        'progress_unit': task.progressUnit,
        'difficulty_score': task.difficultyScore,
        'sort_order': task.sortOrder,
        'scheduled_date': task.scheduledDate?.toIso8601String(),
        'created_at': task.createdAt.toIso8601String(),
        'updated_at': task.updatedAt.toIso8601String(),
      };
      await _upsert(txn, 'tasks', row);
      // Reconcile only the subtask rows. Task history has no FK and is intact.
      final Set<String> keep = task.subtasks.map((Subtask s) => s.id).toSet();
      final List<Map<String, Object?>> existing = await txn.query(
        'subtasks', columns: <String>['id'], where: 'task_id = ?', whereArgs: <Object?>[task.id],
      );
      for (final Map<String, Object?> old in existing) {
        final String id = old['id'] as String;
        if (!keep.contains(id)) await txn.delete('subtasks', where: 'id = ?', whereArgs: <Object?>[id]);
      }
      for (final Subtask subtask in task.subtasks) {
        final Map<String, Object?> subRow = <String, Object?>{
          'id': subtask.id,
          'task_id': task.id,
          'title': subtask.title.trim(),
          'created_at': subtask.createdAt.toIso8601String(),
          'due_at': subtask.dueAt?.toIso8601String(),
          'reminder_at': subtask.reminderAt?.toIso8601String(),
          'is_completed': subtask.isCompleted ? 1 : 0,
          'completed_at': subtask.completedAt?.toIso8601String(),
          'sort_order': subtask.sortOrder,
          'difficulty_score': subtask.difficultyScore,
        };
        final int updated = await txn.update('subtasks', subRow, where: 'id = ?', whereArgs: <Object?>[subtask.id]);
        if (updated == 0) await txn.insert('subtasks', subRow);
      }
    });
  }

  @override
  Future<void> deleteTask(String taskId) async {
    // The task row and its live subtasks are removed; immutable activities stay.
    await _db.delete('tasks', where: 'id = ?', whereArgs: <Object?>[taskId]);
  }

  @override
  Future<List<TaskActivity>> loadTaskActivities() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'task_activities', orderBy: 'occurred_at ASC, rowid ASC',
    );
    return rows.map(TaskActivity.fromMap).toList();
  }

  @override
  Future<void> addTaskActivity(TaskActivity activity) async {
    await _db.insert('task_activities', activity.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  @override
  Future<List<TaskProgressEvent>> loadTaskProgressEvents() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'task_progress_events', orderBy: 'occurred_at ASC, rowid ASC',
    );
    return rows.map(TaskProgressEvent.fromMap).toList();
  }

  @override
  Future<void> addTaskProgressEvent(TaskProgressEvent event) async {
    await _db.insert('task_progress_events', event.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  @override
  Future<List<TaskTemplate>> loadTaskTemplates() async {
    final List<Map<String, Object?>> rows = await _db.query('task_templates', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map((Map<String, Object?> row) => TaskTemplate(
      id: row['id'] as String,
      name: row['name'] as String,
      taskType: TaskType.values.firstWhere((TaskType v) => v.name == row['task_type'], orElse: () => TaskType.standard),
      progressMode: TaskProgressMode.values.firstWhere((TaskProgressMode v) => v.name == row['progress_mode'], orElse: () => TaskProgressMode.percentage),
      progressTarget: (row['progress_target'] as num?)?.toDouble() ?? 100,
      progressUnit: row['progress_unit'] as String? ?? '',
      difficultyScore: (row['difficulty_score'] as num?)?.toDouble() ?? 1.0,
      priority: TaskPriority.values.firstWhere((TaskPriority v) => v.name == row['priority'], orElse: () => TaskPriority.medium),
      category: row['category'] as String? ?? '',
      iconKey: row['icon_key'] as String? ?? 'task',
      colorValue: row['color_value'] as int? ?? 0xFFA78BFA,
      repeat: TaskRepeat.values.firstWhere((TaskRepeat v) => v.name == row['repeat_rule'], orElse: () => TaskRepeat.none),
      notes: row['notes'] as String? ?? '',
      photoPaths: (jsonDecode(row['photo_paths_json'] as String? ?? '[]') as List).whereType<String>().toList(),
      audioPaths: (jsonDecode(row['audio_paths_json'] as String? ?? '[]') as List).whereType<String>().toList(),
      subtasks: (jsonDecode(row['subtasks_json'] as String? ?? '[]') as List)
          .whereType<Map>()
          .map((Map item) => Subtask.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
    )).toList();
  }

  @override
  Future<void> upsertTaskTemplate(TaskTemplate template) async {
    final Map<String, Object?> row = <String, Object?>{
      'id': template.id,
      'name': template.name.trim(),
      'task_type': template.taskType.name,
      'progress_mode': template.progressMode.name,
      'progress_target': template.progressTarget,
      'progress_unit': template.progressUnit,
      'difficulty_score': template.difficultyScore,
      'priority': template.priority.name,
      'category': template.category,
      'icon_key': template.iconKey,
      'color_value': template.colorValue,
      'repeat_rule': template.repeat.name,
      'notes': template.notes,
      'photo_paths_json': jsonEncode(template.photoPaths),
      'audio_paths_json': jsonEncode(template.audioPaths),
      'subtasks_json': jsonEncode(template.subtasks.map((Subtask item) => item.toJson()).toList()),
      'created_at': template.createdAt.toIso8601String(),
      'updated_at': template.updatedAt.toIso8601String(),
    };
    final int changed = await _db.update('task_templates', row, where: 'id = ?', whereArgs: <Object?>[template.id]);
    if (changed == 0) await _db.insert('task_templates', row);
  }

  @override
  Future<void> deleteTaskTemplate(String templateId) async {
    await _db.delete('task_templates', where: 'id = ?', whereArgs: <Object?>[templateId]);
  }

  // ------------------------------------------------------------ achievements

  @override
  Future<Map<String, Map<int, String>>> loadAchievements() async {
    final List<Map<String, Object?>> rows = await _db.query('achievements');
    final Map<String, Map<int, String>> result = <String, Map<int, String>>{};
    for (final Map<String, Object?> r in rows) {
      final String habitId = r['habit_id'] as String;
      result.putIfAbsent(habitId, () => <int, String>{})[r['milestone'] as int] =
          r['unlocked_on'] as String;
    }
    return result;
  }

  @override
  Future<void> saveAchievement(
    String habitId,
    int milestone,
    String unlockedOn,
  ) async {
    await _db.insert(
      'achievements',
      <String, Object?>{
        'habit_id': habitId,
        'milestone': milestone,
        'unlocked_on': unlockedOn,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  // ----------------------------------------------------------- productivity

  @override
  Future<List<Assignment>> loadAssignments() async => (await _db.query('assignments', orderBy: 'due_at ASC, created_at DESC')).map(Assignment.fromMap).toList();

  @override
  Future<void> upsertAssignment(Assignment assignment) async => _upsert(_db, 'assignments', assignment.toMap());

  @override
  Future<void> deleteAssignment(String assignmentId) async {
    await _db.delete('assignments', where: 'id = ?', whereArgs: <Object?>[assignmentId]);
  }

  @override
  Future<List<ProductivityTargetChange>> loadProductivityTargets() async {
    final rows = await _db.query('productivity_target_history', orderBy: 'effective_date ASC');
    return rows.map((Map<String, Object?> row) => ProductivityTargetChange(
      effectiveDate: row['effective_date'] as String,
      target: (row['target'] as num).toDouble(),
    )).toList();
  }

  @override
  Future<void> upsertProductivityTarget(ProductivityTargetChange change) async {
    await _db.insert('productivity_target_history', change.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<Map<String, double>> loadProductivityTargetOverrides() async {
    final rows = await _db.query('productivity_target_overrides');
    return <String, double>{for (final row in rows) row['date_key'] as String: (row['target'] as num).toDouble()};
  }

  @override
  Future<void> upsertProductivityTargetOverride(String dateKey, double target) async {
    await _db.insert('productivity_target_overrides', <String, Object?>{'date_key': dateKey, 'target': target}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<void> deleteProductivityTargetOverride(String dateKey) async {
    await _db.delete('productivity_target_overrides', where: 'date_key = ?', whereArgs: <Object?>[dateKey]);
  }

  @override
  Future<List<DistractionCategory>> loadDistractionCategories() async => (await _db.query('distraction_categories', orderBy: 'name COLLATE NOCASE ASC')).map(DistractionCategory.fromMap).toList();

  @override
  Future<void> upsertDistractionCategory(DistractionCategory category) async => _upsert(_db, 'distraction_categories', category.toMap());

  @override
  Future<void> deleteDistractionCategory(String categoryId) async {
    await _db.delete('distraction_categories', where: 'id = ?', whereArgs: <Object?>[categoryId]);
  }

  @override
  Future<List<DistractionLog>> loadDistractionLogs() async => (await _db.query('distraction_logs', orderBy: 'start_at ASC')).map(DistractionLog.fromMap).toList();

  @override
  Future<void> upsertDistractionLog(DistractionLog log) async => _upsert(_db, 'distraction_logs', log.toMap());

  @override
  Future<void> deleteDistractionLog(String logId) async {
    await _db.delete('distraction_logs', where: 'id = ?', whereArgs: <Object?>[logId]);
  }

  @override
  Future<List<AppUsageRecord>> loadAppUsageRecords() async => (await _db.query('app_usage_records', orderBy: 'start_at ASC')).map(AppUsageRecord.fromMap).toList();

  @override
  Future<void> upsertAppUsageRecord(AppUsageRecord record) async => _upsert(_db, 'app_usage_records', record.toMap());

  @override
  Future<void> deleteAppUsageRecordsForDate(String dateKey) async {
    final DateTime day = DateTime.tryParse(dateKey) ?? DateTime.now();
    final DateTime start = DateTime(day.year, day.month, day.day);
    final DateTime end = addDays(start,1);
    await _db.delete('app_usage_records', where: 'start_at < ? AND end_at > ?', whereArgs: <Object?>[end.toIso8601String(), start.toIso8601String()]);
  }

  @override
  Future<List<AppUsageDailyTotal>> loadAppUsageDailyTotals() async =>
      (await _db.query('app_usage_daily_totals', orderBy: 'date_key ASC, package_name ASC'))
          .map(AppUsageDailyTotal.fromMap).toList();

  @override
  Future<void> upsertAppUsageDailyTotal(AppUsageDailyTotal total) async =>
      _upsert(_db, 'app_usage_daily_totals', total.toMap());

  @override
  Future<void> deleteAppUsageDailyTotalsForDate(String dateKey) async {
    await _db.delete('app_usage_daily_totals', where: 'date_key = ?', whereArgs: <Object?>[dateKey]);
  }

}
