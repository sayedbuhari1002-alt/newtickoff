part of 'app_state.dart';

extension _DistractionCommands on _Change {
  Future<void> saveDistractionCategory(DistractionCategory category) async {
    final String name = category.name.trim();
    if (name.isEmpty) throw ArgumentError('Enter a distraction category name.');
    if (!category.severityPointsPerHour.isFinite || category.severityPointsPerHour < 0 || category.severityPointsPerHour > 100) throw ArgumentError('Severity must be between 0 and 100 points per hour.');
    final Set<String> packages = category.packageNames.map((String value) => value.trim()).where((String value) => value.isNotEmpty).toSet();
    if (category.autoTrack && packages.isEmpty) throw ArgumentError('Choose at least one installed app to enable automatic tracking.');
    for (final MapEntry<String, int> entry in category.dailyAllowanceMinutesByPackage.entries) {
      if (entry.value < 0 || entry.value > 1440) {
        throw ArgumentError('Daily app allowances must be between 0 and 1440 minutes.');
      }
    }
    String normalise(String value) => value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    final bool duplicate = _current.distractionCategories.any((DistractionCategory value) => value.id != category.id && normalise(value.name) == normalise(name));
    if (duplicate) throw ArgumentError('A category with this name already exists.');
    final Set<String> otherPackages = <String>{
      for (final DistractionCategory value in _current.distractionCategories.where((DistractionCategory value) => value.id != category.id))
        if (value.autoTrack) ...value.packageNames.map((String packageName) => packageName.trim()),
    };
    if (category.autoTrack && category.packageNames.any((String packageName) => otherPackages.contains(packageName.trim()))) {
      throw ArgumentError('An app can be assigned to only one automatic tracking category.');
    }
    await _repo.upsertDistractionCategory(category);
    final AppData data = _current;
    final List<DistractionCategory> values = List<DistractionCategory>.of(data.distractionCategories);
    final int index = values.indexWhere((DistractionCategory value) => value.id == category.id);
    if (index < 0) values.add(category); else values[index] = category;
    values.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    // Reprice existing open-day evidence even while Android access is off.
    final usage=<AppUsageRecord>[];
    for(final r in data.appUsageRecords){
      if(r.categoryId!=category.id || !isSameDay(r.startAt,_today)){
        usage.add(r);
        continue;
      }
      final revised=AppUsageRecord(id:r.id,categoryId:r.categoryId,packageName:r.packageName,
        startAt:r.startAt,endAt:r.endAt,severityPointsPerHour:category.severityPointsPerHour,
        dailyAllowanceMinutes:category.dailyAllowanceMinutesByPackage[r.packageName] ?? r.dailyAllowanceMinutes);
      await _repo.upsertAppUsageRecord(revised);
      usage.add(revised);
    }
    final logs=<DistractionLog>[];
    for(final log in data.distractionLogs){
      if(log.categoryId!=category.id || !isSameDay(log.startAt,_today)){
        logs.add(log);
        continue;
      }
      final revised=DistractionLog(id:log.id,categoryId:log.categoryId,startAt:log.startAt,
        endAt:log.endAt,details:log.details,severityPointsPerHour:category.severityPointsPerHour);
      await _repo.upsertDistractionLog(revised);
      logs.add(revised);
    }
    _current=data.copyWith(distractionCategories:values,appUsageRecords:usage,distractionLogs:logs);
  }

  Future<void> deleteDistractionCategory(String id) async {
    await _repo.deleteDistractionCategory(id);
    final AppData data = _current;
    _current = (data.copyWith(
      distractionCategories: data.distractionCategories.where((DistractionCategory value) => value.id != id).toList(),
      distractionLogs: data.distractionLogs.where((DistractionLog value) => value.categoryId != id).toList(),
      appUsageRecords: data.appUsageRecords.where((AppUsageRecord value) => value.categoryId != id).toList(),
      appUsageDailyTotals: data.appUsageDailyTotals.where((AppUsageDailyTotal value) => value.categoryId != id).toList(),
    ));
  }

  Future<void> saveDistractionLog(DistractionLog log) async {
    if (!log.endAt.isAfter(log.startAt)) throw ArgumentError('The distraction duration must be greater than zero.');
    if (!_current.distractionCategories.any((DistractionCategory value) => value.id == log.categoryId)) throw ArgumentError('Choose an existing distraction category.');
    final DistractionCategory category = _current.distractionCategories.firstWhere((DistractionCategory value) => value.id == log.categoryId);
    final DistractionLog savedLog = DistractionLog(
      id: log.id, categoryId: log.categoryId, startAt: log.startAt, endAt: log.endAt,
      details: log.details, severityPointsPerHour: log.severityPointsPerHour ?? category.severityPointsPerHour,
    );
    for(final old in _current.distractionLogs.where((v)=>v.id==log.id)){markInterval(old);}
    markInterval(savedLog);
    await _repo.upsertDistractionLog(savedLog);
    final AppData data = _current;
    final List<DistractionLog> values = List<DistractionLog>.of(data.distractionLogs);
    final int index = values.indexWhere((DistractionLog value) => value.id == savedLog.id);
    if (index < 0) values.add(savedLog); else values[index] = savedLog;
    _current = (data.copyWith(distractionLogs: values));
  }

  Future<void> deleteDistractionLog(String id) async {
    for(final old in _current.distractionLogs.where((v)=>v.id==id)){markInterval(old);}
    await _repo.deleteDistractionLog(id);
    final AppData data = _current;
    _current = (data.copyWith(distractionLogs: data.distractionLogs.where((DistractionLog value) => value.id != id).toList()));
  }

  Future<void> replaceAutomaticUsageForDate(
    DateTime date,
    List<AppUsageRecord> records, {
    List<AppUsageDailyTotal> dailyTotals = const <AppUsageDailyTotal>[],
  }) async {
    if(!isSameDay(date,_today)) throw StateError('Historical usage is read-only.');
    final String key = dateKey(date);
    if(records.any((r)=>dateKey(r.startAt)!=key || r.endAt.isAfter(addDays(date,1)) || !r.endAt.isAfter(r.startAt)) ||
       dailyTotals.any((v)=>v.dateKey!=key)) throw StateError('Usage response did not match the requested date.');

    final startOfDay=dateOnly(date);
    final nextDay=addDays(date,1);
    for(final existing in _current.appUsageRecords.where((v)=>v.startAt.isBefore(nextDay) && v.endAt.isAfter(startOfDay))){
      if(existing.startAt.isBefore(startOfDay) || existing.endAt.isAfter(nextDay)) {
        throw StateError('A saved session crosses a day boundary.');
      }
    }
    // Keep evidence collected before a package was deselected. It must
    // neither block refresh of other apps nor disappear during replacement.
    final active={for(final c in _current.distractionCategories) if(c.autoTrack) ...c.packageNames};
    final prior=_current.appUsageDailyTotals.where((v)=>v.dateKey==key && active.contains(v.packageName));
    final retained=_current.appUsageRecords.where((r)=>dateKey(r.startAt)==key && !active.contains(r.packageName));
    final retainedTotals=_current.appUsageDailyTotals.where((r)=>r.dateKey==key && !active.contains(r.packageName));
    if(records.any((r)=>!active.contains(r.packageName)) || dailyTotals.any((v)=>!active.contains(v.packageName))){
      throw StateError('App selection changed during refresh.');
    }
    for(final old in prior){
      if(!dailyTotals.any((v)=>v.packageName==old.packageName && v.reconstructedMillis>=old.reconstructedMillis)){
        throw StateError('Incomplete usage coverage. Saved usage retained.');
      }
    }
    if(records.isEmpty && _current.appUsageRecords.any((v)=>dateKey(v.startAt)==key && active.contains(v.packageName))){
      throw StateError('No new usage evidence. Saved usage retained.');
    }
    await _repo.deleteAppUsageRecordsForDate(key);
    await _repo.deleteAppUsageDailyTotalsForDate(key);
    final Map<String, DistractionCategory> categories = <String, DistractionCategory>{
      for (final DistractionCategory value in _current.distractionCategories) value.id: value,
    };
    final List<AppUsageRecord> savedRecords = <AppUsageRecord>[];
    for (final AppUsageRecord record in [...records,...retained]) {
      if (!record.endAt.isAfter(record.startAt)) continue;
      final DistractionCategory? category = categories[record.categoryId];
      final AppUsageRecord saved = AppUsageRecord(
        id: record.id, categoryId: record.categoryId, packageName: record.packageName,
        startAt: record.startAt, endAt: record.endAt,
        severityPointsPerHour: record.severityPointsPerHour ?? category?.severityPointsPerHour,
        dailyAllowanceMinutes: record.dailyAllowanceMinutes,
      );
      await _repo.upsertAppUsageRecord(saved);
      savedRecords.add(saved);
    }
    final List<AppUsageDailyTotal> savedTotals = <AppUsageDailyTotal>[];
    for (final AppUsageDailyTotal total in [...dailyTotals,...retainedTotals]) {
      if (total.dateKey != key || !categories.containsKey(total.categoryId)) continue;
      await _repo.upsertAppUsageDailyTotal(total);
      savedTotals.add(total);
    }
    final AppData data = _current;
    final DateTime start = DateTime(date.year, date.month, date.day);
    final DateTime end = addDays(start,1);
    final List<AppUsageRecord> keepRecords = data.appUsageRecords.where((AppUsageRecord record) => !record.startAt.isBefore(end) || !record.endAt.isAfter(start)).toList();
    final List<AppUsageDailyTotal> keepTotals = data.appUsageDailyTotals.where((AppUsageDailyTotal total) => total.dateKey != key).toList();
    _current = (data.copyWith(
      appUsageRecords: <AppUsageRecord>[...keepRecords, ...savedRecords],
      appUsageDailyTotals: <AppUsageDailyTotal>[...keepTotals, ...savedTotals],
    ));
  }
}
