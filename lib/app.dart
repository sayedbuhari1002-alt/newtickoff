import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/router/routes.dart';
import 'data/services/task_reminder_service.dart';
import 'data/services/home_screen_widget_service.dart';
import 'domain/models/models.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'state/app_data.dart';
import 'state/app_settings.dart';
import 'state/app_state.dart';

/// Root widget: dark theme + router.
class TickOffApp extends ConsumerStatefulWidget {
  const TickOffApp({super.key});

  @override
  ConsumerState<TickOffApp> createState() => _TickOffAppState();
}

class _TickOffAppState extends ConsumerState<TickOffApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual<DateTime>(todayProvider, (previous, next) {
      if (previous != next) unawaited(_expireCompletedTasks());
    }, fireImmediately: true);
    TaskReminderService.instance.setTaskActionHandler(
      (String taskId, String actionId,String? version) async {
        try {
          await ref.read(appDataProvider.future);
          if (!mounted) return;
          WidgetsBinding.instance.addPostFrameCallback((_) async {
            if (!mounted) return;
            try {
              final AppData? data = ref.read(appDataProvider).valueOrNull;
              final Task? task = data?.taskById(taskId);
              if (task == null) return;
              final router = ref.read(appRouterProvider);

              if(version!=task.updatedAt.toIso8601String() &&
                  (version!=null || actionId == TaskReminderService.actionMarkTaskCompleted)){
                router.push(AppRoutes.taskDetail(taskId));
                return;
              }
              if (actionId == TaskReminderService.actionPostponeTask) {
                router.push(AppRoutes.taskEdit(taskId));
                return;
              }
              if (actionId == TaskReminderService.actionMarkTaskCompleted) {
                final AppDataNotifier notifier = ref.read(appDataProvider.notifier);
                await notifier.completeFromNotification(taskId,expectedVersion:task.updatedAt);
                return;
              }
              router.push(AppRoutes.taskDetail(taskId));
            } catch (error) {
              debugPrint('Could not process task notification action: $error');
            }
          });
        } catch (error) {
          debugPrint('Could not process task notification action: $error');
        }
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness(){
    if(mounted)setState((){});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshReminders());
    }
  }

  Future<void> _expireCompletedTasks() async {
    try {
      await ref.read(appDataProvider.future);
      if (mounted) await ref.read(appDataProvider.notifier).expireCompletedTasks();
    } catch (error) {
      // A failed transaction leaves the records intact for the next resume.
      debugPrint('Completed task cleanup deferred: $error');
    }
  }

  Future<void> _refreshReminders() async {
    await TaskReminderService.instance.refreshTimeZone();
    // Reconcile the saved data and notification schedules after returning
    // from Android Settings or a task notification action.
    ref.invalidate(todayProvider);
    if (!mounted) return;
    await ref.read(appDataProvider.notifier).reload();
    if (mounted) await _expireCompletedTasks();
  }

  @override
  Widget build(BuildContext context) {
    final themeId=ref.watch(appDataProvider.select((v)=>v.valueOrNull?.settings[AppSettingKeys.theme])) ?? AppColors.obsidian;
    final mode=ref.watch(appDataProvider.select((v)=>v.valueOrNull?.settings[AppSettingKeys.appearance]))??'signature';
    final resolved=AppColors.resolve(themeId,mode,WidgetsBinding.instance.platformDispatcher.platformBrightness);
    final ThemeData selectedTheme = AppTheme.forId(resolved);
    ref.listen<AsyncValue<AppData>>(productivityQueryProvider, (previous, next) {
      final AppData? latest = next.valueOrNull;
      if (latest != null) unawaited(HomeScreenWidgetService.update(latest));
    });
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: AppColors.isLight ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: AppColors.background,
      systemNavigationBarIconBrightness: AppColors.isLight ? Brightness.dark : Brightness.light,
    ));

    return MaterialApp.router(
      title: 'Tazkiyane',
      debugShowCheckedModeBanner: false,
      // Resolve one palette per frame, including on platform brightness changes.
      themeAnimationDuration: Duration.zero,
      theme: selectedTheme,
      routerConfig: ref.watch(appRouterProvider),
    );
  }
}

/// Shown instead of the app when the local database cannot be opened, so the
/// problem is visible rather than a blank screen.
class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  Icons.error_outline_rounded,
                  size: 48,
                  color: AppColors.danger,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Tazkiyane could not open its database',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
