part of 'app_state.dart';

extension _HabitCommands on _Change {
  /// Creates or updates a habit after validating it.
  Future<void> saveHabit(Habit habit) async {
    final String? problem = habit.validate();
    if (problem != null) throw ArgumentError(problem);
    AppData data = _current;
    final DateTime today = _today;

    final store=_repo;
    final history={...?_current.versions[habit.id]};
    final previous=data.habitById(habit.id);
    if(history.isEmpty && previous!=null){
      final start=dateKey(previous.createdAt);
      history[start]=previous;
      if(store is CommandStore) await (store as CommandStore).saveDefinition(previous,start);
    }
    history[dateKey(today)]=habit;
    if(store is CommandStore) await (store as CommandStore).saveDefinition(habit,dateKey(today));
    data=data.copyWith(versions:{...data.versions,habit.id:history});
    await _repo.upsertHabit(habit);

    // A completion record snapshots the scoring configuration the first time
    // a habit is touched on a date. If the habit is edited later on that same
    // current date, refresh only today's snapshot so the live score and the
    // score shown after midnight use the same final daily configuration.
    // Records for every earlier date remain immutable.
    final String todayKey = dateKey(today);
    final CompletionRecord? existingTodayRecord =
        data.recordsFor(habit.id)[todayKey];
    CompletionRecord? refreshedTodayRecord;
    if (existingTodayRecord != null) {
      refreshedTodayRecord =
          _refreshHabitDaySnapshot(existingTodayRecord, habit);
      await _repo.upsertCompletion(refreshedTodayRecord);
    }

    final List<Habit> habits = List<Habit>.of(data.habits);
    final int i = habits.indexWhere((Habit h) => h.id == habit.id);
    if (i >= 0) {
      habits[i] = habit;
    } else {
      habits.add(habit);
    }
    Map<String, Map<String, CompletionRecord>> completions = data.completions;
    if (refreshedTodayRecord != null) {
      final Map<String, CompletionRecord> records =
          Map<String, CompletionRecord>.of(data.recordsFor(habit.id));
      records[todayKey] = refreshedTodayRecord;
      completions = <String, Map<String, CompletionRecord>>{
        ...data.completions,
        habit.id: records,
      };
    }
    data = data.copyWith(habits: habits, completions: completions);
    data = await _syncAchievements(data, habit);
    _current = (data);
    // Reminder scheduling uses platform channels and may be slow or
    // unavailable (for example, during widget tests or while Android is
    // starting). It is not part of the local save transaction and must not
    // delay form navigation after the repository and app state are updated.
    _effect("habit",habit.id,
      requestPermissions: habit.reminder.enabled || (habit.tracking == TrackingMethod.checklist && habit.checklist.any((ChecklistItem item) => item.reminder.enabled)),
    );
  }

  Future<void> setArchived(String habitId, bool archived) async {
    final Habit? habit = _current.habitById(habitId);
    if (habit == null) return;
    await saveHabit(
      archived
          ? habit.copyWith(archivedAt: _now)
          : habit.copyWith(clearArchived: true),
    );
  }

  /// Permanently deletes a habit, its history, achievements and notes.
  Future<void> deleteHabit(String habitId) async {
    for(final old in _current.notes.where((n)=>n.habitId==habitId)){
      orphans.addAll([...old.photoPaths,...old.audioPaths,...old.videoPaths]);
    }
    await _repo.deleteHabit(habitId);
    final AppData data = _current;
    final Map<String, Map<String, CompletionRecord>> completions =
        Map<String, Map<String, CompletionRecord>>.of(data.completions)
          ..remove(habitId);
    final Map<String, Map<int, String>> achievements =
        Map<String, Map<int, String>>.of(data.achievements)..remove(habitId);
    _current = (
      data.copyWith(
        versions:{...data.versions}..remove(habitId),
        habits: data.habits.where((Habit h) => h.id != habitId).toList(),
        completions: completions,
        achievements: achievements,
        notes: data.notes.where((Note n) => n.habitId != habitId).toList(),
      )
    );
    // The habit is already deleted locally. Cancelling Android notifications
    // is cleanup and must not hold the delete action or its navigation open.
    _effect("habit",habitId);
  }


  // -------------------------------------------------------------- completions

  Future<void> _edit(
    Habit habit,
    DateTime date,
    CompletionRecord Function(CompletionRecord base) change,
  ) async {
    final AppData data = _current;
    habit=_engine.rulesOn(data.habitById(habit.id) ?? habit,date);
    final String key = dateKey(date);
    changedDays.add(key);
    final DateTime now = _now;
    final CompletionRecord base =
        data.recordsFor(habit.id)[key] ??
        CompletionRecord(habitId: habit.id, dateKey: key, updatedAt: now);
    final CompletionRecord updated = change(base).copyWith(
      updatedAt: now,
      productivityPoints: base.productivityPoints ?? habit.productivityPoints,
      quitPenalty: base.quitPenalty ?? habit.quitPenalty,
      habitType: base.habitType ?? habit.type.name,
      trackingMethod: base.trackingMethod ?? habit.tracking.name,
      dailyGoalSnapshot: base.dailyGoalSnapshot ?? habit.dailyGoal,
      checklistItemIds: base.checklistItemIds ?? habit.checklist.map((ChecklistItem item) => item.id).toSet(),
    );

    final Map<String, CompletionRecord> forHabit =
        Map<String, CompletionRecord>.of(data.recordsFor(habit.id));
    if (updated.isBlank) {
      await _repo.deleteCompletion(habit.id, key);
      forHabit.remove(key);
    } else {
      await _repo.upsertCompletion(updated);
      forHabit[key] = updated;
    }
    final Map<String, Map<String, CompletionRecord>> all =
        Map<String, Map<String, CompletionRecord>>.of(data.completions);
    all[habit.id] = forHabit;
    AppData next = data.copyWith(completions: all);
    next = await _syncAchievements(next, habit);
    _current = (next);

    _effect("habit",habit.id);
  }

  /// Tick habits: toggles done (Build) or slipped (Quit).
  Future<void> toggleTick(Habit habit, DateTime date) {
    habit=_engine.rulesOn(_current.habitById(habit.id) ?? habit,date);
    return _edit(habit, date, (CompletionRecord r) {
      return habit.type == HabitType.quit
          ? r.copyWith(slipped: !r.slipped)
          : r.copyWith(done: !r.done);
    });
  }

  /// Count habits: adds [delta] (may be negative); never below zero.
  Future<void> addCount(Habit habit, DateTime date, double delta) {
    if (!delta.isFinite) {
      throw ArgumentError('The count change must be a finite number.');
    }
    return _edit(habit, date, (CompletionRecord r) {
      return r.copyWith(count: _clean(r.count + delta));
    });
  }

  Future<void> decreaseCount(Habit habit, DateTime date) {
    return addCount(habit, date, -habit.step);
  }

  /// Resets the selected day's count only. Other days' records are untouched.
  Future<void> resetCount(Habit habit, DateTime date) {
    return setCount(habit, date, 0);
  }

  Future<void> setCount(Habit habit, DateTime date, double value) {
    if (!value.isFinite || value < 0) {
      throw ArgumentError('The count must be a finite number that is zero or more.');
    }
    return _edit(habit, date, (CompletionRecord r) {
      return r.copyWith(count: _clean(value));
    });
  }

  /// Checklist habits: ticks/unticks one item (Quit: marks/unmarks a slip).
  Future<void> toggleChecklistItem(Habit habit, DateTime date, String itemId) {
    return _edit(habit, date, (CompletionRecord r) {
      final Set<String> ids = Set<String>.of(r.checkedItemIds);
      if (!ids.add(itemId)) ids.remove(itemId);
      return r.copyWith(checkedItemIds: ids);
    });
  }

  static double _clean(double v) {
    final double rounded = (v * 10000).round() / 10000;
    return rounded < 0 ? 0 : rounded;
  }

  Future<void> saveCategory(HabitCategory category) async {
    if (category.name.trim().isEmpty) {
      throw ArgumentError('Please enter a category name.');
    }
    await _repo.upsertCategory(category);
    final AppData data = _current;
    final List<HabitCategory> list = List<HabitCategory>.of(data.categories);
    final int i = list.indexWhere((HabitCategory c) => c.id == category.id);
    if (i >= 0) {
      list[i] = category;
    } else {
      list.add(category);
    }
    _current = (data.copyWith(categories: list));
  }

  Future<void> deleteCategory(String categoryId) async {
    await _repo.deleteCategory(categoryId);
    final AppData data = _current;
    _current = (
      data.copyWith(
        categories:
            data.categories.where((HabitCategory c) => c.id != categoryId).toList(),
        habits: data.habits
            .map((Habit h) =>
                h.categoryId == categoryId ? h.copyWith(clearCategory: true) : h)
            .toList(),
      )
    );
  }

  // ------------------------------------------------------------------- notes
}
