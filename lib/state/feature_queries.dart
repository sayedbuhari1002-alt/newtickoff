part of 'app_state.dart';

/// Each projection subscribes to changes of its own immutable collections.
/// The legacy screen signatures can be retired independently of the writer.
Provider<AsyncValue<AppData>> _project(Object Function(AppData) select) =>
    Provider<AsyncValue<AppData>>((ref) {
      ref.watch(appDataProvider.select((value) {
        final data=value.valueOrNull;
        return (value.isLoading,value.error,data==null ? null : select(data));
      }));
      return ref.read(appDataProvider);
    });

final habitQueryProvider=_project((d)=>(d.habits,d.versions,d.categories,d.completions,d.achievements));
final taskQueryProvider=_project((d)=>(d.catalog,d.tasks,d.taskActivities,d.taskProgressEvents,d.categories,d.taskTemplates));
final planningQueryProvider=_project((d)=>(d.catalog,d.tasks,d.habits,d.categories,d.versions,d.completions,d.settings));
final journalQueryProvider=_project((d)=>(d.notes,d.habits,d.expenses,d.expenseCategories));
final productivityQueryProvider=_project((d)=>(
    d.habits,d.versions,d.completions,d.tasks,d.taskActivities,d.taskProgressEvents,
    d.distractionCategories,d.distractionLogs,d.appUsageRecords,d.appUsageDailyTotals,
    d.productivityTargets,d.productivityTargetOverrides,d.recorded,
    d.settings[AppSettingKeys.productivityScoringStartDate]));
