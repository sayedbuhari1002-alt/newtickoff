part of 'app_state.dart';

extension _TaskCommands on _Change {
  Map<String, dynamic> _taskSnapshot(Task task, {Subtask? subtask}) => <String, dynamic>{
        'title': task.title,
        'description': task.description,
        'dueAt': task.dueAt?.toIso8601String(),
        'reminderAt': task.reminderAt?.toIso8601String(),
        'priority': task.priority.name,
        'category': task.category,
        'isCompleted': task.isCompleted,
        'completedAt': task.completedAt?.toIso8601String(),
        'isPaused': task.isPaused,
        'subtaskCount': task.subtasks.length,
        'hasSubtasks': task.subtasks.isNotEmpty,
        'parentTaskId': task.parentTaskId,
        'isGroup': task.isGroup,
        'taskType': task.taskType.name,
        'progressMode': task.progressMode.name,
        'progressValue': task.progressValue,
        'progressTarget': task.progressTarget,
        'progressUnit': task.progressUnit,
        'difficultyScore': task.difficultyScore,
        // Snapshot the child set for historical day breakdowns after children
        // are edited, removed, or the parent task is deleted.
        'subtasks': task.subtasks.map((Subtask s) => <String, dynamic>{
          'id': s.id,
          'title': s.title,
          'dueAt': s.dueAt?.toIso8601String(),
          'isCompleted': s.isCompleted,
          'completedAt': s.completedAt?.toIso8601String(),
          'sortOrder': s.sortOrder,
          'difficultyScore': s.difficultyScore,
        }).toList(),
        if (subtask != null) ...<String, dynamic>{
          'subtaskId': subtask.id,
          'subtaskTitle': subtask.title,
          'subtaskDueAt': subtask.dueAt?.toIso8601String(),
          'subtaskCompleted': subtask.isCompleted,
          'subtaskCompletedAt': subtask.completedAt?.toIso8601String(),
          'subtaskDifficultyScore': subtask.difficultyScore,
        },
      };

  Future<void> _recordTaskActivity(
    Task task,
    String eventType, {
    String? entityId,
    String entityType = 'task',
    Subtask? subtask,
    DateTime? occurredAt,
  }) async {
    final DateTime time = occurredAt ?? _now;
    final TaskActivity activity = TaskActivity(
      id: newId(),
      taskId: task.id,
      entityId: entityId ?? task.id,
      entityType: entityType,
      eventType: eventType,
      occurredAt: time,
      snapshotJson: jsonEncode(_taskSnapshot(task, subtask: subtask)),
    );
    await _repo.addTaskActivity(activity);
    final AppData data = _current;
    _current = (data.copyWith(
      taskActivities: <TaskActivity>[...data.taskActivities, activity],
    ));
  }

  /// Creates or updates a task. Updates retain the same ID and append history.
  Future<void> saveTask(Task task,{DateTime? expectedVersion}) async {
    if(expectedVersion!=null && _current.taskById(task.id)?.updatedAt!=expectedVersion){
      throw StateError('This task changed while you were editing. Reopen it to review the changes.');
    }
    final String? issue = task.validate();
    if (issue != null) throw ArgumentError(issue);
    final AppData data = _current;
    final Task? old = data.taskById(task.id);
    final DateTime now = _now;
    final bool shouldBeCompleted = task.taskType == TaskType.progressive
        ? task.progressPercent >= 100
        : task.subtasks.isNotEmpty
            ? task.subtasks.every((Subtask subtask) => subtask.isCompleted)
            : task.isCompleted;
    final Task saved = task.copyWith(
      isCompleted: shouldBeCompleted,
      completedAt: shouldBeCompleted ? (task.completedAt ?? now) : null,
      clearCompletedAt: !shouldBeCompleted,
      updatedAt: now,
    );
    await _repo.upsertTask(saved);
    _effect("task",saved.id, requestPermissions: (saved.reminderAt != null || saved.dueAt != null || saved.subtasks.any((Subtask item) => item.reminderAt != null)) && !saved.isCompleted && !saved.isPaused);
    final List<Task> tasks = List<Task>.of(data.tasks);
    final int at = tasks.indexWhere((Task t) => t.id == saved.id);
    if (at >= 0) {
      tasks[at] = saved;
    } else {
      tasks.add(saved);
    }
    _current = (data.copyWith(tasks: tasks));
    if (old != null) {
      final Set<String> retained = <String>{...saved.photoPaths, ...saved.audioPaths};
      await _cleanupOrphanedAttachments(<String>{...old.photoPaths, ...old.audioPaths}.where((String p) => !retained.contains(p)));
    }
    await _recordTaskActivity(saved, old == null ? 'task_created' : 'task_updated', occurredAt: now);
    if ((old != null && old.isCompleted != saved.isCompleted) || (old == null && saved.isCompleted)) {
      final bool hasChildren = saved.subtasks.isNotEmpty;
      final String event = saved.isCompleted
          ? (hasChildren ? 'task_completed_automatic' : 'task_completed')
          : (hasChildren ? 'task_reopened_automatic' : 'task_reopened');
      await _recordTaskActivity(saved, event, occurredAt: now);
    }
    if (old != null && old.dueAt != saved.dueAt) {
      await _recordTaskActivity(saved, 'deadline_changed', occurredAt: now);
    }

    final Map<String, Subtask> before = <String, Subtask>{
      if (old != null) for (final Subtask subtask in old.subtasks) subtask.id: subtask,
    };
    final Map<String, Subtask> after = <String, Subtask>{
      for (final Subtask subtask in saved.subtasks) subtask.id: subtask,
    };
    for (final Subtask subtask in saved.subtasks) {
      final Subtask? previous = before[subtask.id];
      if (previous == null) {
        await _recordTaskActivity(saved, 'subtask_created', entityId: subtask.id, entityType: 'subtask', subtask: subtask, occurredAt: now);
        if (subtask.isCompleted) {
          await _recordTaskActivity(saved, 'subtask_completed', entityId: subtask.id, entityType: 'subtask', subtask: subtask, occurredAt: subtask.completedAt ?? now);
        }
      } else if (previous.isCompleted != subtask.isCompleted) {
        await _recordTaskActivity(saved, subtask.isCompleted ? 'subtask_completed' : 'subtask_reopened', entityId: subtask.id, entityType: 'subtask', subtask: subtask, occurredAt: subtask.completedAt ?? now);
      } else if (previous.title != subtask.title || previous.dueAt != subtask.dueAt || previous.reminderAt != subtask.reminderAt || previous.sortOrder != subtask.sortOrder) {
        await _recordTaskActivity(saved, 'subtask_updated', entityId: subtask.id, entityType: 'subtask', subtask: subtask, occurredAt: now);
      }
    }
    for (final Subtask previous in before.values) {
      if (!after.containsKey(previous.id)) {
        await _recordTaskActivity(saved, 'subtask_deleted', entityId: previous.id, entityType: 'subtask', subtask: previous, occurredAt: now);
      }
    }
    if(saved.isCompleted && old?.isCompleted!=true) await _createNextRepeat(saved);
    if (saved.parentTaskId != null) {
      await _refreshGroupCompletion(saved.parentTaskId!);
    }
  }

  Future<void> setTaskCompleted(String taskId, bool completed) async {
    final AppData data = _current;
    final Task? current = data.taskById(taskId);
    if (current == null) return;
    if (current.isPaused && completed) return;
    final List<Task> childTasks = data.childrenForTask(taskId);
    if (completed && (current.subtasks.any((Subtask s) => !s.isCompleted) || childTasks.any((Task t) => !t.isCompleted))) {
      throw ArgumentError('Complete all child tasks and checklist items before completing this task.');
    }
    if (current.isCompleted == completed) return;
    final DateTime now = _now;
    final Task updated = current.copyWith(
      isCompleted: completed,
      completedAt: completed ? now : null,
      clearCompletedAt: !completed,
      progressValue: current.taskType == TaskType.progressive
          ? (completed ? (current.progressMode == TaskProgressMode.percentage ? 100 : current.progressTarget) : 0)
          : current.progressValue,
      updatedAt: now,
    );
    await _repo.upsertTask(updated);
    _effect("task",updated.id);
    TaskProgressEvent? progressEvent;
    if (current.taskType == TaskType.progressive && current.progressValue != updated.progressValue) {
      progressEvent = TaskProgressEvent(
        id: newId(), taskId: taskId,
        previousValue: current.progressValue, newValue: updated.progressValue,
        previousPercent: current.progressPercent, newPercent: updated.progressPercent,
        progressDelta: updated.progressPercent - current.progressPercent,
        occurredAt: now, note: completed ? 'Marked complete' : 'Reopened',
        difficultyScore: current.difficultyScore,
      );
      await _repo.addTaskProgressEvent(progressEvent);
    }
    final List<Task> tasks = List<Task>.of(data.tasks);
    tasks[tasks.indexWhere((Task t) => t.id == taskId)] = updated;
    _current = (data.copyWith(
      tasks: tasks,
      taskProgressEvents: progressEvent == null ? data.taskProgressEvents : <TaskProgressEvent>[...data.taskProgressEvents, progressEvent],
    ));
    await _recordTaskActivity(updated, completed ? 'task_completed' : 'task_reopened', occurredAt: now);
    if (updated.parentTaskId != null) await _refreshGroupCompletion(updated.parentTaskId!);
    if (completed) await _createNextRepeat(updated);
  }

  Future<void> _createNextRepeat(Task completed) async {
    if (completed.repeat == TaskRepeat.none) return;
    final storage=_repo;
    final nextId=newId();
    final key='successor.${completed.id}';
    final rawAnchors=storage is CommandStore ? await (storage as CommandStore).anchorsFor(completed.id) : null;
    final anchors=rawAnchors==null ? <String,dynamic>{} : jsonDecode(rawAnchors) as Map<String,dynamic>;
    void anchor(String name, DateTime? d) {
      if(d!=null) anchors.putIfAbsent(name,()=>d.day);
    }
    anchor('due',completed.dueAt);
    anchor('planned',completed.scheduledDate);
    anchor('reminder',completed.reminderAt);
    for(final child in completed.subtasks){
      anchor('due.${child.id}',child.dueAt);
      anchor('reminder.${child.id}',child.reminderAt);
    }
    if(storage is! CommandStore && _current.settings.containsKey(key)) return;
    int days;
    switch (completed.repeat) {
      case TaskRepeat.none: return;
      case TaskRepeat.daily: days = 1; break;
      case TaskRepeat.weekly: days = 7; break;
      case TaskRepeat.monthly: days = 0; break;
    }
    DateTime? shift(DateTime? value,String name) {
      if (value == null) return null;
      if (completed.repeat == TaskRepeat.monthly) {
        final DateTime nextMonth = DateTime(value.year, value.month + 1, 1);
        final int lastDay = DateTime(nextMonth.year, nextMonth.month + 1, 0).day;
        final day=anchors[name] as int? ?? value.day;
        return DateTime(nextMonth.year,nextMonth.month,day>lastDay ? lastDay : day,value.hour,value.minute);
      }
      return DateTime(value.year,value.month,value.day+days,value.hour,value.minute);
    }
    final DateTime now = _now;
    final children=<Subtask>[];
    final nextAnchors=<String,dynamic>{for(final k in ['due','planned','reminder']) if(anchors.containsKey(k)) k:anchors[k]};
    for(final child in completed.subtasks){
      final id=newId();
      for(final field in ['due','reminder']){
        final oldKey='$field.${child.id}';
        if(anchors.containsKey(oldKey)) nextAnchors['$field.$id']=anchors[oldKey];
      }
      children.add(Subtask(id:id,title:child.title,createdAt:now,sortOrder:child.sortOrder,
          difficultyScore:child.difficultyScore,dueAt:shift(child.dueAt,'due.${child.id}'),
          reminderAt:shift(child.reminderAt,'reminder.${child.id}')));
    }
    if(storage is CommandStore){
      if(!await (storage as CommandStore).reserveSuccessor(completed.id,nextId,jsonEncode(nextAnchors))) return;
    } else {
      await saveSetting(key,nextId);
    }
    final Task next = Task(
      id: nextId, title: completed.title, description: completed.description,
      dueAt:shift(completed.dueAt,'due'),reminderAt:shift(completed.reminderAt,'reminder'),
      scheduledDate:shift(completed.scheduledDate,'planned'),
      priority: completed.priority, category: completed.category, iconKey: completed.iconKey,
      colorValue: completed.colorValue, repeat: completed.repeat, notes: completed.notes,
      photoPaths: completed.photoPaths, audioPaths: completed.audioPaths,
      subtasks: children,
      parentTaskId: completed.parentTaskId,
      taskType: completed.taskType,
      progressMode: completed.progressMode,
      progressValue: 0,
      progressTarget: completed.progressTarget,
      progressUnit: completed.progressUnit,
      difficultyScore: completed.difficultyScore,
      createdAt: now, updatedAt: now,
    );
    await _repo.upsertTask(next);
    await inheritProfile(completed.id,next.id,repeat:true);
    _effect("task",next.id);
    final AppData data = _current;
    _current = (data.copyWith(tasks: <Task>[...data.tasks, next]));
    await _recordTaskActivity(next, 'task_created', occurredAt: now);
    if (next.parentTaskId != null) await _refreshGroupCompletion(next.parentTaskId!);
    for (final Subtask child in children) {
      await _recordTaskActivity(next, 'subtask_created', entityId: child.id, entityType: 'subtask', subtask: child, occurredAt: now);
    }
  }

  Future<void> setTaskPaused(String taskId, bool paused) async {
    final Task? task = _current.taskById(taskId);
    if (task == null || task.isPaused == paused || task.isCompleted) return;
    final Task updated = task.copyWith(isPaused: paused, updatedAt: _now);
    await _repo.upsertTask(updated);
    _effect("task",updated.id);
    final AppData data = _current;
    final List<Task> tasks = List<Task>.of(data.tasks);
    tasks[tasks.indexWhere((Task t) => t.id == taskId)] = updated;
    _current = (data.copyWith(tasks: tasks));
    await _recordTaskActivity(updated, paused ? 'task_paused' : 'task_resumed');
  }

  Future<void> postponeTask(String taskId, {required int days}) async {
    if (days <= 0) return;
    final AppData data = _current;
    final Task? root = data.taskById(taskId);
    if (root == null) return;
    DateTime? later(DateTime? d)=>d==null ? null : DateTime(d.year,d.month,d.day+days,d.hour,d.minute,d.second,d.millisecond,d.microsecond);
    final List<Task> affected = <Task>[root, ...data.childrenForTask(taskId)];
    for (final Task task in affected) {
      final Task updated = task.copyWith(
        scheduledDate:later(task.scheduledDate),
        dueAt:later(task.dueAt),
        reminderAt: later(task.reminderAt),
        subtasks: task.subtasks.map((Subtask subtask) => subtask.copyWith(
          dueAt: later(subtask.dueAt),
          reminderAt: later(subtask.reminderAt),
        )).toList(),
        updatedAt: _now,
      );
      await _repo.upsertTask(updated);
      _effect("task",updated.id);
      final AppData latest = _current;
      final List<Task> tasks = List<Task>.of(latest.tasks);
      final int index = tasks.indexWhere((Task item) => item.id == updated.id);
      if (index >= 0) tasks[index] = updated;
      _current = (latest.copyWith(tasks: tasks));
      await _recordTaskActivity(updated, 'task_postponed');
    }
  }

  Future<Task?> duplicateTask(String taskId) async {
    final AppData data = _current;
    final Task? original = data.taskById(taskId);
    if (original == null) return null;
    final DateTime now = _now;
    Task freshCopy(Task source, {String? parentId, bool group = false}) => Task(
      id: newId(), title: source.title, description: source.description,
      scheduledDate: source.scheduledDate, dueAt: source.dueAt, reminderAt: source.reminderAt,
      priority: source.priority, category: source.category, iconKey: source.iconKey,
      colorValue: source.colorValue, isPaused: false,
      repeat: source.repeat, notes: source.notes,
      photoPaths: source.photoPaths, audioPaths: source.audioPaths,
      parentTaskId: parentId ?? source.parentTaskId,
      isGroup: group,
      taskType: source.taskType,
      progressMode: source.progressMode,
      progressValue: 0,
      progressTarget: source.progressTarget,
      progressUnit: source.progressUnit,
      difficultyScore: source.difficultyScore,
      sortOrder: source.sortOrder,
      subtasks: source.subtasks.map((Subtask s) => Subtask(
        id: newId(), title: s.title, createdAt: now, dueAt: s.dueAt,
        reminderAt: s.reminderAt, sortOrder: s.sortOrder,difficultyScore:s.difficultyScore,
      )).toList(),
      createdAt: now, updatedAt: now,
    );

    final bool originalIsGroup = data.isGroupTask(original);
    final Task copy = freshCopy(original, group: originalIsGroup);
    await _repo.upsertTask(copy);
    await inheritProfile(original.id,copy.id);
    _effect("task",copy.id);
    AppData latest = _current;
    _current = (latest.copyWith(tasks: <Task>[...latest.tasks, copy]));
    await _recordTaskActivity(copy, 'task_duplicated', occurredAt: now);

    if (!originalIsGroup && copy.parentTaskId != null) {
      await _refreshGroupCompletion(copy.parentTaskId!);
    }
    if (originalIsGroup) {
      for (final Task child in data.childrenForTask(original.id)) {
        final Task childCopy = freshCopy(child, parentId: copy.id);
        await _repo.upsertTask(childCopy);
        await inheritProfile(child.id,childCopy.id);
        _effect("task",childCopy.id);
        latest = _current;
        _current = (latest.copyWith(tasks: <Task>[...latest.tasks, childCopy]));
        await _recordTaskActivity(childCopy, 'task_duplicated', occurredAt: now);
      }
    }
    return copy;
  }

  Future<void> deleteTask(String taskId, {bool deleteChildren = false}) async {
    final AppData data = _current;
    final Task? task = data.taskById(taskId);
    if (task == null) return;
    final String? previousParentId = task.parentTaskId;
    final List<Task> children = data.childrenForTask(taskId);
    if (!deleteChildren) {
      for (final Task child in children) {
        final Task detached = child.copyWith(clearParentTaskId: true, updatedAt: _now);
        await _repo.upsertTask(detached);
        final AppData latest = _current;
        final List<Task> tasks = List<Task>.of(latest.tasks);
        final int index = tasks.indexWhere((Task item) => item.id == detached.id);
        if (index >= 0) tasks[index] = detached;
        _current = (latest.copyWith(tasks: tasks));
        await _recordTaskActivity(detached, 'task_removed_from_group');
      }
    } else {
      for (final Task child in children) {
        await _recordTaskActivity(child, 'task_deleted');
        await _repo.deleteTask(child.id);
        _effect("task",child.id);
      }
    }
    await _recordTaskActivity(task, 'task_deleted');
    await _repo.deleteTask(taskId);
    _effect("task",taskId);
    final AppData latest = _current;
    _current = (latest.copyWith(tasks: latest.tasks.where((Task t) => t.id != taskId && (!deleteChildren || !children.any((Task c) => c.id == t.id))).toList()));
    await _cleanupOrphanedAttachments(<String>{...task.photoPaths, ...task.audioPaths, ...children.expand((Task c) => <String>[...c.photoPaths, ...c.audioPaths])});
    if (previousParentId != null && _current.taskById(previousParentId) != null) {
      await _refreshGroupCompletion(previousParentId);
    }
  }


  Future<void> updateTaskProgress(String taskId, double newValue, {String note = ''}) async {
    if (!newValue.isFinite) throw ArgumentError('Progress must be a finite number.');
    final AppData data = _current;
    final Task? current = data.taskById(taskId);
    if (current == null || current.taskType != TaskType.progressive || current.isPaused) return;
    final double bounded = newValue.clamp(0, current.progressTarget).toDouble();
    if ((bounded - current.progressValue).abs() < 0.000001) return;
    final double previousPercent = current.progressPercent;
    final double nextPercent = current.progressMode == TaskProgressMode.count
        ? (bounded / current.progressTarget * 100).clamp(0, 100).toDouble()
        : bounded.clamp(0, 100).toDouble();
    final DateTime now = _now;
    final bool completed = nextPercent >= 100;
    final Task updated = current.copyWith(
      progressValue: bounded,
      isCompleted: completed,
      completedAt: completed ? (current.completedAt ?? now) : null,
      clearCompletedAt: !completed,
      updatedAt: now,
    );
    await _repo.upsertTask(updated);
    // Progress persistence must not wait on the platform notification plugin.
    // Reminder scheduling is best-effort background work; in widget tests (and
    // on devices where notification services are slow) waiting here can leave
    // the progress control in its saving state even though the task was saved.
    _effect("task",updated.id);
    final TaskProgressEvent event = TaskProgressEvent(
      id: newId(), taskId: taskId,
      previousValue: current.progressValue, newValue: bounded,
      previousPercent: previousPercent, newPercent: nextPercent,
      progressDelta: nextPercent - previousPercent,
      occurredAt: now, note: note,
      difficultyScore: current.difficultyScore,
    );
    await _repo.addTaskProgressEvent(event);
    final AppData latest = _current;
    final List<Task> tasks = List<Task>.of(latest.tasks);
    final int index = tasks.indexWhere((Task item) => item.id == taskId);
    if (index >= 0) tasks[index] = updated;
    _current = (latest.copyWith(
      tasks: tasks,
      taskProgressEvents: <TaskProgressEvent>[...latest.taskProgressEvents, event],
    ));
    await _recordTaskActivity(updated, 'task_progress_updated', occurredAt: now);
    if (current.isCompleted != updated.isCompleted) {
      await _recordTaskActivity(updated, updated.isCompleted ? 'task_completed' : 'task_reopened', occurredAt: now);
    }
    if (current.isCompleted != updated.isCompleted && updated.parentTaskId != null) {
      await _refreshGroupCompletion(updated.parentTaskId!);
    }
    if (completed && !current.isCompleted) await _createNextRepeat(updated);
  }

  Future<void> _refreshGroupCompletion(String parentId) async {
    final AppData data = _current;
    final Task? parent = data.taskById(parentId);
    if (parent == null || !data.isGroupTask(parent)) return;
    final List<Task> children = data.childrenForTask(parentId);
    final bool allDone = children.isNotEmpty && children.every((Task child) => child.isCompleted);
    if (parent.isCompleted == allDone) return;
    final DateTime now = _now;
    final Task updated = parent.copyWith(
      isCompleted: allDone,
      completedAt: allDone ? now : null,
      clearCompletedAt: !allDone,
      updatedAt: now,
    );
    await _repo.upsertTask(updated);
    _effect("task",updated.id);
    final AppData latest = _current;
    final List<Task> tasks = List<Task>.of(latest.tasks);
    final int index = tasks.indexWhere((Task item) => item.id == parentId);
    if (index >= 0) tasks[index] = updated;
    _current = (latest.copyWith(tasks: tasks));
    await _recordTaskActivity(updated, allDone ? 'task_group_completed_automatic' : 'task_group_reopened_automatic', occurredAt: now);
  }

  Future<Task?> createTaskGroup(String title, List<String> taskIds) async {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) throw ArgumentError('Enter a parent task name.');
    final DateTime now = _now;
    final Task parent = Task(
      id: newId(), title: trimmed, createdAt: now, updatedAt: now,
      isGroup: true, difficultyScore: 1.0,
    );
    await saveTask(parent);
    await moveTasksToGroup(taskIds, parent.id);
    return _current.taskById(parent.id);
  }

  Future<void> moveTasksToGroup(List<String> taskIds, String parentId) async {
    final AppData data = _current;
    final Task? parent = data.taskById(parentId);
    if (parent == null || parent.parentTaskId != null) throw ArgumentError('Choose a top-level parent task.');
    final List<Task> selected = <Task>[];
    for (final String id in taskIds.toSet()) {
      final Task? task = data.taskById(id);
      if (task == null || task.id == parentId) continue;
      if (data.childrenForTask(task.id).isNotEmpty || task.isGroup) {
        throw ArgumentError('Move individual tasks, not an existing parent group.');
      }
      if (task.parentTaskId != parentId) selected.add(task);
    }
    if (selected.isEmpty) return;
    final List<Task> updatedTasks = List<Task>.of(data.tasks);
    int nextOrder = data.childrenForTask(parentId).length;
    final Set<String> previousParents = selected.map((Task task) => task.parentTaskId).whereType<String>().where((String id) => id != parentId).toSet();
    for (final Task task in selected) {
      final Task updated = task.copyWith(parentTaskId: parentId, sortOrder: nextOrder++, updatedAt: _now);
      await _repo.upsertTask(updated);
      final int index = updatedTasks.indexWhere((Task item) => item.id == task.id);
      if (index >= 0) updatedTasks[index] = updated;
      await _recordTaskActivity(updated, 'task_moved_to_group');
    }
    await _repo.upsertTask(parent.copyWith(isGroup: true, updatedAt: _now));
    final AppData latest = _current;
    final Task groupedParent = parent.copyWith(isGroup: true, updatedAt: _now);
    final int parentIndex = updatedTasks.indexWhere((Task item) => item.id == parentId);
    if (parentIndex >= 0) updatedTasks[parentIndex] = groupedParent;
    _current = (latest.copyWith(tasks: updatedTasks));
    await _recordTaskActivity(groupedParent, 'task_group_updated');
    for (final String previousParent in previousParents) {
      if (_current.taskById(previousParent) != null) await _refreshGroupCompletion(previousParent);
    }
    await _refreshGroupCompletion(parentId);
  }

  Future<void> saveTaskTemplate(TaskTemplate template) async {
    if (template.name.trim().isEmpty) throw ArgumentError('Enter a template name.');
    if (!template.difficultyScore.isFinite || template.difficultyScore < 1 || template.difficultyScore > 10) throw ArgumentError('Template difficulty must be between 1 and 10.');
    if (template.taskType == TaskType.progressive && (!template.progressTarget.isFinite || template.progressTarget <= 0)) throw ArgumentError('Progress target must be greater than zero.');
    if (template.subtasks.any((Subtask item) => item.title.trim().isEmpty)) throw ArgumentError('Subtask names cannot be empty.');
    if (template.subtasks.any((Subtask item) => !item.difficultyScore.isFinite || item.difficultyScore < 1 || item.difficultyScore > 10)) throw ArgumentError('Subtask difficulty must be between 1 and 10.');
    final bool duplicateName = _current.taskTemplates.any((TaskTemplate existing) =>
      existing.id != template.id && existing.name.trim().toLowerCase() == template.name.trim().toLowerCase());
    if (duplicateName) throw ArgumentError('A template with this name already exists.');
    final AppData before = _current;
    final TaskTemplate? old = before.taskTemplates.where((TaskTemplate item) => item.id == template.id).firstOrNull;
    final TaskTemplate saved = template.copyWith(name: template.name.trim(), updatedAt: _now);
    await _repo.upsertTaskTemplate(saved);
    final AppData data = _current;
    final List<TaskTemplate> templates = List<TaskTemplate>.of(data.taskTemplates);
    final int index = templates.indexWhere((TaskTemplate item) => item.id == saved.id);
    if (index >= 0) templates[index] = saved; else templates.add(saved);
    templates.sort((TaskTemplate a, TaskTemplate b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _current = (data.copyWith(taskTemplates: templates));
    if (old != null) {
      final Set<String> retained = <String>{...saved.photoPaths, ...saved.audioPaths};
      await _cleanupOrphanedAttachments(<String>{...old.photoPaths, ...old.audioPaths}.where((String path) => !retained.contains(path)));
    }
  }

  Future<void> deleteTaskTemplate(String templateId) async {
    final AppData before = _current;
    final TaskTemplate? removed = before.taskTemplates.where((TaskTemplate item) => item.id == templateId).firstOrNull;
    await _repo.deleteTaskTemplate(templateId);
    final AppData data = _current;
    _current = (data.copyWith(taskTemplates: data.taskTemplates.where((TaskTemplate item) => item.id != templateId).toList()));
    if (removed != null) {
      await _cleanupOrphanedAttachments(<String>{...removed.photoPaths, ...removed.audioPaths});
    }
  }

  Future<void> toggleSubtask(String taskId, String subtaskId) async {
    final AppData data = _current;
    final Task? task = data.taskById(taskId);
    // Allow subtasks to be reopened after automatic parent completion.
    // The parent status is recalculated below from the updated child states.
    if (task == null || task.isPaused) return;
    final Subtask? selected = task.subtasks.where((Subtask s) => s.id == subtaskId).firstOrNull;
    if (selected == null) return;
    final DateTime now = _now;
    final bool completing = !selected.isCompleted;
    final List<Subtask> subtasks = task.subtasks.map((Subtask s) => s.id != subtaskId ? s : s.copyWith(
      isCompleted: completing,
      completedAt: completing ? now : null,
      clearCompletedAt: !completing,
    )).toList();
    final bool allDone = subtasks.isNotEmpty && subtasks.every((Subtask s) => s.isCompleted);
    final Task updated = task.copyWith(
      subtasks: subtasks,
      isCompleted: allDone,
      completedAt: allDone ? (task.completedAt ?? now) : null,
      clearCompletedAt: !allDone,
      updatedAt: now,
    );
    await _repo.upsertTask(updated);
    _effect("task",updated.id);
    final List<Task> tasks = List<Task>.of(data.tasks);
    tasks[tasks.indexWhere((Task t) => t.id == taskId)] = updated;
    _current = (data.copyWith(tasks: tasks));
    final Subtask changed = subtasks.firstWhere((Subtask s) => s.id == subtaskId);
    await _recordTaskActivity(updated, completing ? 'subtask_completed' : 'subtask_reopened', entityId: subtaskId, entityType: 'subtask', subtask: changed, occurredAt: now);
    if (task.isCompleted != updated.isCompleted) {
      await _recordTaskActivity(updated, allDone ? 'task_completed_automatic' : 'task_reopened_automatic', occurredAt: now);
      if (allDone) await _createNextRepeat(updated);
      if (updated.parentTaskId != null) await _refreshGroupCompletion(updated.parentTaskId!);
    }
  }

  Future<void> reorderSubtasks(String taskId, List<Subtask> subtasks) async {
    final Task? task = _current.taskById(taskId);
    if (task == null) return;
    final List<Subtask> ordered = <Subtask>[
      for (int i = 0; i < subtasks.length; i++) subtasks[i].copyWith(sortOrder: i),
    ];
    await saveTask(task.copyWith(subtasks: ordered));
  }

  Future<List<TaskActivity>> taskActivitiesFor(String taskId) async => _current.activitiesForTask(taskId);

  Future<void> scheduleTaskForDate(String taskId, DateTime date) async {
    final Task? task = _current.taskById(taskId);
    if (task == null || task.isCompleted || task.isPaused || _current.isGroupTask(task)) return;
    final DateTime day = DateTime(date.year, date.month, date.day);
    final Task updated = task.copyWith(scheduledDate: day, updatedAt: _now);
    await _repo.upsertTask(updated);
    final AppData data = _current;
    final List<Task> tasks = List<Task>.of(data.tasks);
    final int index = tasks.indexWhere((Task value) => value.id == taskId);
    if (index >= 0) tasks[index] = updated;
    _current = (data.copyWith(tasks: tasks));
    await _recordTaskActivity(updated, 'task_scheduled', occurredAt: _now);
  }


  Future<void> completeFromNotification(String id) async {
    final task=_current.taskById(id);
    if(task==null || task.isCompleted || task.isPaused) return;
    for(final child in _current.childrenForTask(id)){
      if(!child.isCompleted) await completeFromNotification(child.id);
    }
    for(final item in task.subtasks.where((s)=>!s.isCompleted)){
      await toggleSubtask(id,item.id);
    }
    await setTaskCompleted(id,true);
  }
}

/// Keep groups intact until every member has finished its retention period.
/// This avoids changing a live parent's progress by deleting a finished child.
List<Task> _expiredRoots(AppData data, DateTime today) {
  final cutoff = addDays(dateOnly(today), -60);
  final timer = activeRun(data)?.key;
  final children = <String, List<Task>>{};
  for (final task in data.tasks) {
    final parent = task.parentTaskId;
    if (parent != null) (children[parent] ??= <Task>[]).add(task);
  }
  bool eligible(Task task) {
    final completed = task.completedAt;
    return completed != null && task.isCompleted && !task.isPaused &&
        timer != 'task/${task.id}' &&
        task.subtasks.every((item) => item.isCompleted) &&
        !dateOnly(completed.toLocal()).isAfter(cutoff);
  }
  return [
    for (final task in data.tasks)
      if (task.parentTaskId == null && eligible(task) &&
          (children[task.id] ?? const <Task>[]).every(
              (child) => eligible(child) && !children.containsKey(child.id)))
        task,
  ];
}
