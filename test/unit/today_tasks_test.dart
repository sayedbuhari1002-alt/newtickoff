import 'package:flutter_test/flutter_test.dart';
import 'package:tickoff_replacement/core/utils/date_utils.dart';
import 'package:tickoff_replacement/domain/logic/task_engine.dart';
import 'package:tickoff_replacement/domain/models/models.dart';

void main() {
  final day = DateTime(2026, 12, 16);
  final old = addDays(day, -8);
  Task done(String id, {DateTime? reminder, DateTime? scheduled, DateTime? completion}) =>
      Task(id: id, title: id, createdAt: old, updatedAt: old,
        isCompleted: true, completedAt: completion ?? old,
        reminderAt: reminder, scheduledDate: scheduled);
  final tasks = [
    done('no dates'),
    done('reminder only', reminder: old),
    done('scheduled again', scheduled: day),
    done('just done', completion: day),
    Task(id: 'late', title: 'late', dueAt: old, createdAt: old, updatedAt: old),
    Task(id: 'open', title: 'open', scheduledDate: day, createdAt: old, updatedAt: old),
  ];
  List<String> visible(TaskListFilter filter, DateTime selected) =>
      filterAndSortTasks(tasks, filter: filter, selectedDate: selected, todayOverride: day)
          .map((t) => t.id).toList();
  test('Today excludes all completions and keeps overdue work first', () {
    expect(visible(TaskListFilter.today, day), ['late', 'open']);
    expect(visible(TaskListFilter.due, day), ['open']);
  });
  test('All Tasks and historical browsing still include completed items', () {
    expect(visible(TaskListFilter.all, day), hasLength(tasks.length));
    expect(visible(TaskListFilter.selectedDate, old), contains('no dates'));
    expect(visible(TaskListFilter.selectedDate, day), contains('just done'));
  });
}
