part of 'app_state.dart';

extension _LegacyCommands on _Change {
  Future<void> saveAssignment(Assignment assignment) async {
    final String? problem = assignment.validate();
    if (problem != null) throw ArgumentError(problem);
    final AppData data = _current;
    final Assignment? old = data.assignments.where((Assignment value) => value.id == assignment.id).firstOrNull;
    final DateTime now = _now;
    final Assignment saved = assignment.copyWith(
      completedAt: assignment.isCompleted ? (assignment.completedAt ?? (old?.completedAt) ?? now) : assignment.completedAt,
      completedPoints: assignment.isCompleted ? (assignment.completedPoints ?? old?.completedPoints ?? assignment.difficultyScore) : assignment.completedPoints,
      updatedAt: now,
    );
    await _repo.upsertAssignment(saved);
    final List<Assignment> values = List<Assignment>.of(data.assignments);
    final int index = values.indexWhere((Assignment value) => value.id == saved.id);
    if (index < 0) values.add(saved); else values[index] = saved;
    _current = (data.copyWith(assignments: values));
  }

  Future<void> deleteAssignment(String id) async {
    await _repo.deleteAssignment(id);
    final AppData data = _current;
    _current = (data.copyWith(assignments: data.assignments.where((Assignment value) => value.id != id).toList()));
  }
}
