part of 'app_state.dart';

extension _ProductivityCommands on _Change {
  Future<void> saveDefaultProductivityTarget(double target) async {
    if (!target.isFinite || target <= 0 || target > 1000) throw ArgumentError('Daily target must be greater than zero and no more than 1000.');
    final DateTime tomorrow = addDays(_today,1);
    final String effective = dateKey(DateTime(tomorrow.year, tomorrow.month, tomorrow.day));
    final ProductivityTargetChange change = ProductivityTargetChange(effectiveDate: effective, target: target);
    await _repo.upsertProductivityTarget(change);
    final AppData data = _current;
    final List<ProductivityTargetChange> changes = <ProductivityTargetChange>[...data.productivityTargets.where((ProductivityTargetChange v) => v.effectiveDate != effective), change]..sort((a, b) => a.effectiveDate.compareTo(b.effectiveDate));
    _current = (data.copyWith(productivityTargets: changes));
  }

  Future<void> setProductivityTargetForDate(DateTime date, double target) async {
    if (!target.isFinite || target <= 0 || target > 1000) throw ArgumentError('Daily target must be greater than zero and no more than 1000.');
    final String key = dateKey(date);
    changedTargets.add(key);
    await _repo.upsertProductivityTargetOverride(key, target);
    final AppData data = _current;
    _current = (data.copyWith(productivityTargetOverrides: <String, double>{...data.productivityTargetOverrides, key: target}));
  }

  Future<void> clearProductivityTargetOverride(DateTime date) async {
    final String key = dateKey(date);
    changedTargets.add(key);
    await _repo.deleteProductivityTargetOverride(key);
    final AppData data = _current;
    final Map<String, double> values = Map<String, double>.of(data.productivityTargetOverrides)..remove(key);
    _current = (data.copyWith(productivityTargetOverrides: values));
  }
}
