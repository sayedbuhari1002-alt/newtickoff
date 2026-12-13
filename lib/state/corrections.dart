part of 'app_state.dart';

typedef DayChange = ({ProductivityDayScore before, ProductivityDayScore after});
typedef ReviewChanges = Future<bool> Function(List<DayChange> changes);

/// Private rollback signal. Never leave a transaction open while a dialog
/// is visible. A cancelled preview must not consume a command receipt.
class _Preview implements Exception {
  const _Preview(this.snapshot, this.day, this.changes);
  final AppData snapshot;
  final DateTime day;
  final List<DayChange> changes;
}
