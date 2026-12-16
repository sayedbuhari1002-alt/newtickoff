import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/date_utils.dart';
import '../core/utils/ids.dart';
import '../data/repositories/app_repository.dart';
import '../data/services/task_reminder_service.dart';
import '../domain/logic/achievements.dart';
import '../domain/logic/habit_engine.dart';
import '../domain/logic/productivity_engine.dart';
import '../domain/models/models.dart';
import '../domain/models/planning.dart';
import '../domain/logic/planning_engine.dart';
import '../data/repositories/planning_store.dart';
import '../domain/logic/execution.dart';
import '../data/services/portable_backup.dart';
import '../domain/logic/week_rules.dart';
import 'app_data.dart';
import 'app_settings.dart';
import 'score_book.dart';
part 'feature_queries.dart';
part 'planning_commands.dart';
part 'execution_commands.dart';
part 'corrections.dart';
part 'habit_commands.dart';
part 'task_commands.dart';
part 'productivity_commands.dart';
part 'legacy_commands.dart';
part 'distraction_commands.dart';
part 'journal_commands.dart';
part 'finance_commands.dart';
part 'preferences_commands.dart';

/// Private working copy. Nested commands share this scope and publish once.
class _Change {
  _Change(this._repo,this._current,this._today,this._now);
  final AppRepository _repo;
  AppData _current;
  final DateTime _today;
  final DateTime _now;
  HabitEngine get _engine=>HabitEngine(today:_today,versions:_current.versions,settings:_current.settings);
  final effects=<String,bool>{};
  final orphans=<String>{};
  final changedDays=<String>{};
  final changedTargets=<String>{};
  void markInterval(DistractionLog log){
    for(var d=dateOnly(log.startAt);d.isBefore(log.endAt) && !d.isAfter(_today);d=addDays(d,1)){
      changedDays.add(dateKey(d));
    }
  }

  Future<void> updateSummaries(AppData before,String reason) async {
    final next=_current;
    if(next.habits!=before.habits || next.tasks!=before.tasks ||
       next.appUsageRecords!=before.appUsageRecords || next.distractionCategories!=before.distractionCategories){
      changedDays.add(dateKey(_today));
    }
    if(changedDays.isEmpty) return;
    final book=ScoreBook(next,_today);
    final recorded={...next.recorded};
    final store=_repo;
    for(final key in changedDays){
      final d=DateTime.parse(key);
      if(d.isAfter(_today)) continue;
      final value=ScoreBook.encode(book.compute(d));
      if(recorded[key]==value) continue;
      if(store is CommandStore) await (store as CommandStore).recordDay(key,reason,value);
      recorded[key]=value;
    }
    _current=next.copyWith(recorded:recorded);
  }
  void _effect(String kind,String id,{bool requestPermissions=false}){
    final scope='$kind:$id';
    effects[scope]=requestPermissions || effects[scope]==true;
  }
  Future<void> _cleanupOrphanedAttachments(Iterable<String> paths) async {
    orphans.addAll(paths);
  }
  CompletionRecord _refreshHabitDaySnapshot(
    CompletionRecord record,
    Habit habit,
  ) {
    return record.copyWith(
      productivityPoints: habit.productivityPoints,
      quitPenalty: habit.quitPenalty,
      habitType: habit.type.name,
      trackingMethod: habit.tracking.name,
      dailyGoalSnapshot: habit.dailyGoal,
      clearDailyGoalSnapshot: habit.dailyGoal == null,
      checklistItemIds: habit.checklist
          .map((ChecklistItem item) => item.id)
          .toSet(),
    );
  }

  // ------------------------------------------------------------- achievements

  Future<AppData> _syncAchievements(AppData data, Habit habit) async {
    final HabitStats stats = _engine.stats(habit, data.recordsFor(habit.id));
    final Map<int, String> existing = data.achievementsFor(habit.id);
    final List<int> reached = newlyReached(stats.bestStreak, existing.keys);
    if (reached.isEmpty) return data;
    final String today = dateKey(_today);
    final Map<int, String> updated = Map<int, String>.of(existing);
    for (final int m in reached) {
      await _repo.saveAchievement(habit.id, m, today);
      updated[m] = today;
    }
    final Map<String, Map<int, String>> all =
        Map<String, Map<int, String>>.of(data.achievements);
    all[habit.id] = updated;
    return data.copyWith(achievements: all);
  }

}

/// The persistence layer. `main.dart` overrides this with the SQLite
/// repository; tests override it with an in-memory one.
final Provider<AppRepository> repositoryProvider = Provider<AppRepository>(
  (Ref ref) => throw UnimplementedError('repositoryProvider must be overridden'),
);

final clockProvider=Provider<DateTime Function()>((ref)=>DateTime.now);

/// The current calendar day. Refreshes itself just after midnight.
final Provider<DateTime> todayProvider = Provider<DateTime>((Ref ref) {
  final DateTime now = ref.watch(clockProvider)();
  final DateTime today = dateOnly(now);
  final Timer timer = Timer(
    addDays(today, 1).difference(now) + const Duration(seconds: 1),
    ref.invalidateSelf,
  );
  ref.onDispose(timer.cancel);
  return today;
});

/// Streak / completion / score rules bound to today's date.
final Provider<HabitEngine> habitEngineProvider = Provider<HabitEngine>(
  (Ref ref) => HabitEngine(today: ref.watch(todayProvider),settings:ref.watch(appDataProvider.select((s)=>s.valueOrNull?.settings))??const {},versions:ref.watch(appDataProvider.select((s)=>s.valueOrNull?.versions)) ?? const {}),
);

/// Loads everything from the repository and exposes all changes. Every write
/// goes to the database first and only then updates in-memory state, so what
/// is on screen is always what is stored.
class AppDataNotifier extends AsyncNotifier<AppData> {
  AppRepository get _repo => ref.read(repositoryProvider);

  @override
  Future<AppData> build() async {
    final AppRepository repo = ref.watch(repositoryProvider);
    final versions=repo is CommandStore ? await (repo as CommandStore).definitions() : <String,Map<String,Habit>>{};
    final List<Habit> habits = await repo.loadHabits();
    final List<HabitCategory> categories = await repo.loadCategories();
    final List<CompletionRecord> records = await repo.loadCompletions();
    final List<Note> notes = await repo.loadNotes();
    final List<Expense> expenses = await repo.loadExpenses();
    final List<ExpenseCategory> expenseCategories = await repo.loadExpenseCategories();
    final Map<String, Map<int, String>> achievements =
        await repo.loadAchievements();
    final List<Task> tasks = await repo.loadTasks();
    final List<TaskActivity> taskActivities = await repo.loadTaskActivities();
    final List<TaskProgressEvent> taskProgressEvents = await repo.loadTaskProgressEvents();
    final List<TaskTemplate> taskTemplates = await repo.loadTaskTemplates();
    final List<Assignment> assignments = await repo.loadAssignments();
    final List<ProductivityTargetChange> productivityTargets = await repo.loadProductivityTargets();
    final Map<String, double> productivityTargetOverrides = await repo.loadProductivityTargetOverrides();
    final List<DistractionCategory> distractionCategories = await repo.loadDistractionCategories();
    final List<DistractionLog> distractionLogs = await repo.loadDistractionLogs();
    final List<AppUsageRecord> appUsageRecords = await repo.loadAppUsageRecords();
    final List<AppUsageDailyTotal> appUsageDailyTotals = await repo.loadAppUsageDailyTotals();
    final Map<String, String> settings = await repo.loadSettings();
    // Record the first day this version's live-state scoring model is active.
    // Historical dates before this boundary continue using the old scoring
    // calculation, so upgrading does not silently change existing history.
    final String scoringStartKey = AppSettingKeys.productivityScoringStartDate;
    final String? storedScoringStart = settings[scoringStartKey];
    if (storedScoringStart == null || DateTime.tryParse(storedScoringStart) == null) {
      final String effectiveDate = dateKey(ref.read(todayProvider));
      await repo.saveSetting(scoringStartKey, effectiveDate);
      settings[scoringStartKey] = effectiveDate;
    }

    final Map<String, Map<String, CompletionRecord>> index =
        <String, Map<String, CompletionRecord>>{};
    for (final CompletionRecord r in records) {
      index.putIfAbsent(r.habitId, () => <String, CompletionRecord>{})[r.dateKey] = r;
    }

    // Reconcile only the still-open calendar day on launch. This also repairs
    // a current-day completion created by an older app build before the user
    // upgrades: the final settings currently shown by the habit form become
    // the snapshot that will be read after midnight. Past dates are untouched.
    final String openDateKey = dateKey(ref.read(todayProvider));
    for (final Habit habit in habits) {
      final CompletionRecord? openDayRecord = index[habit.id]?[openDateKey];
      if (openDayRecord == null) continue;
      final CompletionRecord refreshed =
          _Change(repo,const AppData(),ref.read(todayProvider),DateTime.now())._refreshHabitDaySnapshot(openDayRecord, habit);
      if (refreshed != openDayRecord) {
        await repo.upsertCompletion(refreshed);
        index[habit.id]![openDateKey] = refreshed;
      }
    }

    AppData data = AppData(
      catalog:await _planning(repo)?.catalog()??const Catalog(),
      recorded:repo is CommandStore ? await (repo as CommandStore).recordedDays('0001-01-01',dateKey(ref.read(todayProvider))) : const {},
      versions:versions,
      habits: habits,
      categories: categories,
      completions: index,
      achievements: achievements,
      notes: notes,
      expenses: expenses,
      expenseCategories: expenseCategories,
      tasks: tasks,
      taskActivities: taskActivities,
      taskProgressEvents: taskProgressEvents,
      taskTemplates: taskTemplates,
      assignments: assignments,
      productivityTargets: productivityTargets,
      productivityTargetOverrides: productivityTargetOverrides,
      distractionCategories: distractionCategories,
      distractionLogs: distractionLogs,
      appUsageRecords: appUsageRecords,
      appUsageDailyTotals: appUsageDailyTotals,
      settings: settings,
    );
    // Refresh local notifications after every launch. A notification failure
    // never prevents local data from loading.
    final DateTime today = ref.read(todayProvider);
    final store = repo is CommandStore ? repo as CommandStore : null;
    final pending = await store?.pendingEffects() ?? <String, String>{};
    final scopes = {
      for (final task in tasks) 'task:${task.id}',
      for (final habit in habits) 'habit:${habit.id}',
      ...pending.keys,
    };
    for (final scope in scopes) {
      unawaited(_dispatch(data,store,scope,pending[scope] ?? '',false,today));
    }
    // Back-fill achievements reached before this version stored them.
    for (final Habit h in habits.where((Habit h) => !h.isArchived)) {
      data = await _Change(repo,data,today,DateTime.now())._syncAchievements(data, h);
    }
    return data;
  }

  AppData get _current {
    final AppData? data = state.valueOrNull;
    if (data == null) throw StateError('App data is not loaded yet.');
    return data;
  }

  Future<void> _tail=Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() work){
    final result=_tail.then((_)=>work());
    _tail=result.then<void>((_) {},onError:(Object _,StackTrace __){});
    return result;
  }

  Future<Bundle> backupData(Directory dir)=>_serial(()async{
    if(state.valueOrNull==null)await future;
    return (_repo as CommandStore).atomic((repo)=>snapshot(_planning(repo)!.db,dir));
  });

  Future<void> restoreData(Bundle bundle,Directory dir,AppData expected)=>_serial(()async{
    if(!identical(expected,_current))throw StateError('Data changed. Review the backup again.');
    final files=<File>[];
    try{
      await (_repo as CommandStore).atomic<void>((repo)=>importBundle(_planning(repo)!.db,bundle,dir,files));
    }catch(_){
      for(final file in files){
        try{if(await file.exists())await file.delete();}catch(_){}
      }
      rethrow;
    }
    for(final task in expected.tasks){await TaskReminderService.instance.cancelTask(task.id);}
    for(final h in expected.habits){await TaskReminderService.instance.cancelHabit(h.id);}
    state=AsyncData(await build());
  });

  Future<void> reload()=>_serial(() async{
    if(state.valueOrNull==null) await future;
    final next=await build();
    state=AsyncData(next);
  });

  Future<T> _submit<T>(String name,Future<T> Function(_Change) action)=>_serial(() async {
    if(state.valueOrNull==null) await future;
    final repo=_repo;
    final store=repo is CommandStore ? repo as CommandStore : null;
    final before=_current;
    final today=ref.read(todayProvider);
    final captured=ref.read(clockProvider)();
    final token=newId();
    late _Change tx;
    Future<T> apply(AppRepository db) async {
      tx=_Change(db,before,today,DateTime(today.year,today.month,today.day,captured.hour,
          captured.minute,captured.second,captured.millisecond,captured.microsecond));
      final result=await action(tx);
      await tx.updateSummaries(before,name);
      await tx.syncPlan(before);
      if(db is CommandStore){
        final commands=db as CommandStore;
        for(final key in tx.effects.keys){
          await commands.enqueueEffect(key,token);
        }
      }
      return result;
    }
    final result=store==null ? await apply(repo) : await store.atomic(apply);
    if(!identical(before,tx._current)) state=AsyncData(tx._current);
    for(final job in tx.effects.entries){
      unawaited(_dispatch(tx._current,store,job.key,token,job.value,today));
    }
    if(tx.orphans.isNotEmpty) await _cleanupOrphanedAttachments(tx.orphans);
    return result;
  });

  // Preserve commit order per alarm, including launch reconciliation. A
  // slow scheduler must finish before a later cancellation for the same ID.
  final _deliveries = <String, Future<void>>{};

  Future<void> _dispatch(AppData data, CommandStore? store, String scope,
      String token, bool request, DateTime today) {
    final previous = _deliveries[scope] ?? Future<void>.value();
    final next = previous.then((_) =>
        _deliver(data, store, scope, token, request, today));
    _deliveries[scope] = next;
    return next.whenComplete(() {
      if (identical(_deliveries[scope], next)) _deliveries.remove(scope);
    });
  }

  Future<void> _deliver(AppData data,CommandStore? store,String scope,String token,bool request,DateTime today) async {
    final id=scope.substring(scope.indexOf(':')+1);
    final service=TaskReminderService.instance;
    try{
      if(scope.startsWith('task:')){
        final task=data.taskById(id);
        if(task==null){
          await service.cancelTask(id);
        }else{
          await service.scheduleTask(task,requestPermissions:request);
        }
      }else{
        final habit=data.habitById(id);
        if(habit==null || habit.isArchived){
          await service.cancelHabit(id);
        }else{
          final done=habit.type==HabitType.build && HabitEngine(today:today).isCompleted(habit,data.recordsFor(id)[dateKey(today)]);
          await service.scheduleHabit(habit,requestPermissions:request,skipToday:done,restWeekdays:{for(int i=0;i<7;i++)if(weekdayTarget(data.settings,addDays(today,i))==0)addDays(today,i).weekday});
        }
      }
      if (token.isNotEmpty) await store?.acknowledge(scope,token);
    }catch(error){
      debugPrint('Reminder delivery deferred: $error');
    }
  }

  Future<void> _cleanupOrphanedAttachments(Iterable<String> paths) async {
    final AppData data = _current;
    for (final String path in paths.toSet()) {
      final bool taskStillUses = data.tasks.any((Task t) => t.photoPaths.contains(path) || t.audioPaths.contains(path));
      final bool noteStillUses = data.notes.any((Note n) => n.photoPaths.contains(path) || n.audioPaths.contains(path) || n.videoPaths.contains(path));
      final bool templateStillUses = data.taskTemplates.any((TaskTemplate template) =>
          template.photoPaths.contains(path) || template.audioPaths.contains(path));
      if (taskStillUses || noteStillUses || templateStillUses || path.trim().isEmpty) continue;
      try {
        final File file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Missing/unavailable attachment files do not invalidate the task.
      }
    }
  }

  Future<void> _reviewed(
    String name,
    Future<void> Function(_Change) apply, {
    DateTime? date,
    ReviewChanges? review,
  }) async {
    if (review == null || _repo is! CommandStore) {
      return _submit(name, apply);
    }
    final preview = await _serial<_Preview?>(() async {
      if (state.valueOrNull == null) await future;
      final today = ref.read(todayProvider);
      if (date != null && !dateOnly(date).isBefore(today)) return null;
      final before = _current;
      try {
        await (_repo as CommandStore).atomic<void>((db) async {
          final tx = _Change(db, before, today, ref.read(clockProvider)());
          await apply(tx);
          await tx.updateSummaries(before, name);
          final keys = {...tx.changedDays, ...tx.changedTargets}.toList()..sort();
          final oldBook = ScoreBook(before, today);
          final newBook = ScoreBook(tx._current, today);
          final changes = <DayChange>[];
          if (keys.any((key) => key.compareTo(dateKey(today)) < 0)) {
            for (final key in keys) {
              final day = DateTime.parse(key);
              changes.add((before: oldBook.read(day), after: newBook.read(day)));
            }
          }
          throw _Preview(before, today, List.unmodifiable(changes));
        });
      } on _Preview catch (result) {
        return result;
      }
      throw StateError('Correction preview failed to roll back.');
    });
    if (preview != null && preview.changes.isNotEmpty &&
        !await review(preview.changes)) return;
    await _submit(name, (tx) async {
      if (preview != null && (!identical(tx._current, preview.snapshot) ||
          tx._today != preview.day)) {
        throw StateError('Data changed during review. Please review the edit again.');
      }
      if (preview == null && date != null && dateOnly(date).isBefore(tx._today)) {
        throw StateError('The day changed. Please review this edit again.');
      }
      await apply(tx);
    });
  }

  /// Reuse the action ID only when retrying the same user intent. The
  /// receipt and the corresponding change commit or roll back together.
  Future<void> _once(String name, String? actionId, List<Object> payload,
      Future<void> Function(_Change) apply, {DateTime? date, ReviewChanges? review}) {
    final id = actionId ?? newId();
    return _reviewed(name, (tx) async {
      final store = tx._repo;
      if (store is CommandStore) {
        final encoded = jsonEncode([name, ...payload]);
        final digest = sha256.convert(utf8.encode(encoded)).toString();
        if (!await (store as CommandStore).claimAction(id, digest)) return;
      }
      await apply(tx);
    }, date: date, review: review);
  }

  Future<void> saveHabit(Habit habit,{Profile? profile})=>_submit('saveHabit',(tx)async{
    await tx.saveHabit(habit);
    await tx.editProfile('habit/${habit.id}',profile);
  });

  Future<void> saveGoal(Goal goal)=>_submit('saveGoal',(tx)async{
    await tx.store.saveGoal(goal,dateKey(tx._today));
    await tx.refreshCatalog();
  });

  Future<void> savePlan(DateTime day,AppData snapshot,int rev,int capacity,int reserve,List<Work> items,String actionId,{Map<String,int> starts=const {}}){
    final times=Map<String,int>.unmodifiable(starts);
    final problem=blockProblem(items,times);
    if(problem!=null)return Future<void>.error(ArgumentError(problem));
    return _once('acceptPlan',actionId,[dateKey(day),rev,capacity,reserve,for(final w in items)[w.key,w.minutes,w.stamp,w.finish,if(times.containsKey(w.key))times[w.key]]],(tx)async{
      if(!isSameDay(tx._today,day)||!identical(snapshot,tx._current)){
        throw StateError('Day or work changed. Refresh the draft before saving.');
      }
      if(!validMinutes(capacity)||reserve<0||reserve>capacity||(rev==0&&items.isEmpty)||
          items.any((w)=>!validMinutes(w.minutes))||items.fold<int>(0,(n,w)=>n+w.minutes!)>capacity-reserve){
        throw ArgumentError('Check capacity, reserve and estimates.');
      }
      final pool={for(final w in workPool(tx._current,day))w.key:w};
      final resolved=<Work>[];
      for(final item in items){
        final live=pool.remove(item.key);
        if(live==null)throw StateError('This work is unavailable or already included.');
        resolved.add(live.withMinutes(item.minutes));
      }
      await tx.store.accept(dateKey(day),rev,capacity,reserve,resolved,starts:times);
      await tx.saveSetting('plan.enabled','true');
      await tx.refreshCatalog();
    });

  }

  Future<void> saveReview(DateTime monday,WeekReport report,String reflection,String actionId)=>
    _once('saveReview',actionId,[dateKey(monday),report.saved.length,report.hash,reflection],(tx)async{
      if(monday.weekday!=1||!addDays(monday,6).isBefore(tx._today))throw StateError('Only complete weeks can be saved.');
      final current=await _week(tx.store,tx._current,monday,tx._today);
      if(current.hash!=report.hash||current.saved.length!=report.saved.length)throw StateError('Review changed. Refresh first.');
      await tx.store.saveReview(dateKey(monday),report.saved.length,report.encoded,report.hash,reflection);
      await tx.refreshCatalog();
    });
  Future<void> setArchived(String habitId, bool archived) => _submit('setArchived',(tx)=>tx.setArchived(habitId,archived));
  Future<void> deleteHabit(String habitId) => _submit('deleteHabit',(tx)=>tx.deleteHabit(habitId));
  Future<void> toggleTick(Habit habit, DateTime date, {String? actionId, ReviewChanges? review}) =>
      _once('toggleTick', actionId, [habit.id, dateKey(date)], (tx) => tx.toggleTick(habit,date), date: date, review: review);
  Future<void> addCount(Habit habit, DateTime date, double delta, {String? actionId, ReviewChanges? review}) =>
      _once('addCount', actionId, [habit.id, dateKey(date), delta], (tx) => tx.addCount(habit,date,delta), date: date, review: review);
  Future<void> decreaseCount(Habit habit, DateTime date, {String? actionId, ReviewChanges? review}) =>
      _once('decreaseCount', actionId, [habit.id, dateKey(date), habit.step], (tx) => tx.decreaseCount(habit,date), date: date, review: review);
  Future<void> resetCount(Habit habit, DateTime date, {String? actionId, ReviewChanges? review}) =>
      _once('resetCount', actionId, [habit.id, dateKey(date)], (tx) => tx.resetCount(habit,date), date: date, review: review);
  Future<void> setCount(Habit habit, DateTime date, double value, {String? actionId, ReviewChanges? review}) =>
      _once('setCount', actionId, [habit.id, dateKey(date), value], (tx) => tx.setCount(habit,date,value), date: date, review: review);
  Future<void> toggleChecklistItem(Habit habit, DateTime date, String itemId, {String? actionId, ReviewChanges? review}) =>
      _once('toggleChecklistItem', actionId, [habit.id, dateKey(date), itemId], (tx) => tx.toggleChecklistItem(habit,date,itemId), date: date, review: review);
  Future<void> saveCategory(HabitCategory category) => _submit('saveCategory',(tx)=>tx.saveCategory(category));
  Future<void> deleteCategory(String categoryId) => _submit('deleteCategory',(tx)=>tx.deleteCategory(categoryId));
  Future<void> saveTask(Task task,{DateTime? expectedVersion,Profile? profile}) => _submit('saveTask',(tx)async{
    await tx.saveTask(task,expectedVersion:expectedVersion);
    await tx.editProfile('task/${task.id}',profile);
  });
  Future<void> setTaskCompleted(String taskId, bool completed, {String? actionId}) =>
      _once('setTaskCompleted', actionId, [taskId, completed], (tx) => tx.setTaskCompleted(taskId,completed));
  Future<void> setTaskPaused(String taskId, bool paused) => _submit('setTaskPaused',(tx)=>tx.setTaskPaused(taskId,paused));
  Future<void> postponeTask(String taskId, {required int days, String? actionId}) =>
      _once('postponeTask', actionId, [taskId, days], (tx) => tx.postponeTask(taskId,days:days));
  Future<Task?> duplicateTask(String taskId) => _submit('duplicateTask',(tx)=>tx.duplicateTask(taskId));
  Future<void> expireCompletedTasks() async {
    if (state.valueOrNull == null) await future;
    if (_expiredRoots(_current, ref.read(todayProvider)).isEmpty) return;
    // Recheck after entering the serialized write queue. A reopen may have
    // been submitted while this operation was waiting.
    await _submit<void>('expireCompletedTasks', (tx) async {
      final data = tx._current;
      final roots = _expiredRoots(data, tx._today);
      if (roots.isEmpty) return;
      final expired = [
        for (final root in roots) ...[root, ...data.childrenForTask(root.id)],
      ];
      final ids = expired.map((t) => t.id).toSet();
      final completionDays = <(String,String)>{};
      final dates = <String>{};
      for (final activity in data.taskActivities) {
        if (!ids.contains(activity.taskId)) continue;
        final day = dateKey(activity.occurredAt.toLocal());
        dates.add(day);
        if (activity.entityType == 'task' &&
            (activity.eventType == 'task_completed' ||
             activity.eventType == 'task_completed_automatic')) {
          completionDays.add((activity.taskId, day));
        }
      }
      for (final event in data.taskProgressEvents) {
        if (ids.contains(event.taskId)) dates.add(dateKey(event.occurredAt.toLocal()));
      }
      for (final task in expired) {
        final at = task.completedAt!.toLocal();
        final day = dateKey(at);
        dates.add(day);
        for (final sub in task.subtasks) {
          if (sub.completedAt != null) dates.add(dateKey(sub.completedAt!.toLocal()));
        }
        // Some imported tasks predate the activity log. Retain the same
        // dated completion that Task History showed before cleanup.
        if (!completionDays.contains((task.id, day))) {
          await tx._recordTaskActivity(task, 'task_completed', occurredAt: at);
        }
      }
      // Preserve legacy, computed results before removing their source rows.
      // Explicitly recorded history always wins.
      final book = ScoreBook(data, tx._today);
      final recorded = {...data.recorded};
      final repo = tx._repo;
      for (final key in dates) {
        final day = parseDateKey(key);
        if (day == null || !day.isBefore(tx._today) || recorded.containsKey(key)) continue;
        final score = ScoreBook.encode(book.read(day));
        if (repo is CommandStore) {
          await (repo as CommandStore).recordDay(key, 'beforeTaskExpiry', score);
        }
        recorded[key] = score;
      }
      tx._current = tx._current.copyWith(recorded: recorded);
      for (final task in roots) {
        await tx.deleteTask(task.id, deleteChildren: true);
      }
    });
  }

  Future<void> deleteTask(String taskId, {bool deleteChildren = false}) => _submit('deleteTask',(tx)=>tx.deleteTask(taskId,deleteChildren:deleteChildren));
  Future<void> updateTaskProgress(String taskId, double newValue, {String note = '', String? actionId}) =>
      _once('updateTaskProgress', actionId, [taskId, newValue, note], (tx) => tx.updateTaskProgress(taskId,newValue,note:note));
  Future<Task?> createTaskGroup(String title, List<String> taskIds) => _submit('createTaskGroup',(tx)=>tx.createTaskGroup(title,taskIds));
  Future<void> moveTasksToGroup(List<String> taskIds, String parentId) => _submit('moveTasksToGroup',(tx)=>tx.moveTasksToGroup(taskIds,parentId));
  Future<void> saveTaskTemplate(TaskTemplate template) => _submit('saveTaskTemplate',(tx)=>tx.saveTaskTemplate(template));
  Future<void> deleteTaskTemplate(String templateId) => _submit('deleteTaskTemplate',(tx)=>tx.deleteTaskTemplate(templateId));
  Future<void> toggleSubtask(String taskId, String subtaskId, {String? actionId}) =>
      _once('toggleSubtask', actionId, [taskId, subtaskId], (tx) => tx.toggleSubtask(taskId,subtaskId));
  Future<void> reorderSubtasks(String taskId, List<Subtask> subtasks) => _submit('reorderSubtasks',(tx)=>tx.reorderSubtasks(taskId,subtasks));
  Future<List<TaskActivity>> taskActivitiesFor(String taskId) => _submit('taskActivitiesFor',(tx)=>tx.taskActivitiesFor(taskId));
  Future<void> scheduleTaskForDate(String taskId, DateTime date) => _submit('scheduleTaskForDate',(tx)=>tx.scheduleTaskForDate(taskId,date));
  Future<void> completeFromNotification(String id,{required DateTime expectedVersion}) =>
      _once('completeFromNotification',
          'notification:$id:${expectedVersion.microsecondsSinceEpoch}',
          [id, expectedVersion.microsecondsSinceEpoch], (tx) async {
        if(tx._current.taskById(id)?.updatedAt==expectedVersion){
          await tx.completeFromNotification(id);
        }
      });
  Future<void> saveDefaultProductivityTarget(double target) => _submit('saveDefaultProductivityTarget',(tx)=>tx.saveDefaultProductivityTarget(target));
  Future<void> setProductivityTargetForDate(DateTime date, double target, {ReviewChanges? review}) =>
      _reviewed('setProductivityTargetForDate',(tx)=>tx.setProductivityTargetForDate(date,target), date: date, review: review);
  Future<void> clearProductivityTargetOverride(DateTime date, {ReviewChanges? review}) =>
      _reviewed('clearProductivityTargetOverride',(tx)=>tx.clearProductivityTargetOverride(date), date: date, review: review);
  Future<void> saveAssignment(Assignment assignment) => _submit('saveAssignment',(tx)=>tx.saveAssignment(assignment));
  Future<void> deleteAssignment(String id) => _submit('deleteAssignment',(tx)=>tx.deleteAssignment(id));
  Future<void> saveDistractionCategory(DistractionCategory category) => _submit('saveDistractionCategory',(tx)=>tx.saveDistractionCategory(category));
  Future<void> deleteDistractionCategory(String id) => _submit('deleteDistractionCategory',(tx)=>tx.deleteDistractionCategory(id));
  Future<void> saveDistractionLog(DistractionLog log, {ReviewChanges? review}) =>
      _reviewed('saveDistractionLog',(tx)=>tx.saveDistractionLog(log), review: review);
  Future<void> deleteDistractionLog(String id, {ReviewChanges? review}) =>
      _reviewed('deleteDistractionLog',(tx)=>tx.deleteDistractionLog(id), review: review);
  int _usageGeneration=0;
  int beginUsageCapture()=>++_usageGeneration;
  Future<void> replaceAutomaticUsageForDate(
    DateTime date,
    List<AppUsageRecord> records, {
    List<AppUsageDailyTotal> dailyTotals = const <AppUsageDailyTotal>[],
    int? generation,
    List<DistractionCategory>? rules,
  }) => _submit('replaceAutomaticUsageForDate',(tx) async{
    if((generation!=null && generation!=_usageGeneration) ||
        (rules!=null && !identical(rules,tx._current.distractionCategories))){
      throw StateError('Usage settings changed during capture. Refresh again.');
    }
    await tx.replaceAutomaticUsageForDate(date,records,dailyTotals:dailyTotals);
  });
  Future<void> saveNote(Note note) => _submit('saveNote',(tx)=>tx.saveNote(note));
  Future<void> deleteNote(String noteId) => _submit('deleteNote',(tx)=>tx.deleteNote(noteId));
  Future<void> saveExpense(Expense expense) => _submit('saveExpense',(tx)=>tx.saveExpense(expense));
  Future<void> deleteExpense(String expenseId) => _submit('deleteExpense',(tx)=>tx.deleteExpense(expenseId));
  Future<void> saveExpenseCategory(ExpenseCategory category) => _submit('saveExpenseCategory',(tx)=>tx.saveExpenseCategory(category));
  Future<void> deleteExpenseCategory(String categoryId) => _submit('deleteExpenseCategory',(tx)=>tx.deleteExpenseCategory(categoryId));
  Future<void> saveSetting(String key, String value) => _submit('saveSetting',(tx)=>tx.saveSetting(key,value));
}
final AsyncNotifierProvider<AppDataNotifier, AppData> appDataProvider =
    AsyncNotifierProvider<AppDataNotifier, AppData>(AppDataNotifier.new);
final reminderPermissionProvider =
    FutureProvider.autoDispose<ReminderPermissionStatus>(
  (ref) => TaskReminderService.instance.checkPermissions(),
);

/// Stats for every habit, recomputed only when data or the date changes.
final Provider<Map<String, HabitStats>> habitStatsProvider =
    Provider<Map<String, HabitStats>>((Ref ref) {
  final AppData? data = ref.watch(habitQueryProvider).valueOrNull;
  if (data == null) return const <String, HabitStats>{};
  final HabitEngine engine = ref.watch(habitEngineProvider);
  return <String, HabitStats>{
    for (final Habit h in data.habits)
      h.id: engine.stats(h, data.recordsFor(h.id)),
  };
});

/// Overall Habit Score as a percentage (0..100).
final Provider<double> overallScoreProvider = Provider<double>((Ref ref) {
  final AppData? data = ref.watch(habitQueryProvider).valueOrNull;
  if (data == null) return 0;
  final Map<String, HabitStats> stats = ref.watch(habitStatsProvider);
  final HabitEngine engine = ref.watch(habitEngineProvider);
  final Iterable<HabitStats> active = data.activeHabits
      .map((Habit h) => stats[h.id])
      .whereType<HabitStats>();
  return engine.overallScore(active) * 100;
});

extension _StateFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
