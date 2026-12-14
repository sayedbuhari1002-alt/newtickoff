import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/routes.dart';
import '../planning/journey.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_dimens.dart';
import '../../core/utils/date_utils.dart';
import '../../domain/logic/habit_engine.dart';
import '../../domain/models/models.dart';
import '../../shared/utils/format.dart';
import '../../shared/utils/guarded.dart';
import '../../shared/utils/habit_ui.dart';
import '../../shared/widgets/widgets.dart';
import '../../state/app_data.dart';
import '../../state/app_state.dart';
import '../dashboard/day_actions.dart';
import 'habit_sheets.dart';

/// Habit detail: status, streaks, score, quick actions, history and timeline.
class HabitDetailScreen extends ConsumerWidget {
  const HabitDetailScreen({
    super.key,
    required this.habitId,
    this.selectedDate,
    this.returnToDashboard = false,
  });

  final String habitId;
  final DateTime? selectedDate;
  final bool returnToDashboard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppData? data = ref.watch(appDataProvider).valueOrNull;
    if (data == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final Habit? habit = data.habitById(habitId);
    if (habit == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(
          icon: Icons.search_off_rounded,
          title: 'Habit not found',
          message: 'It may have been deleted.',
        ),
      );
    }

    final DateTime today = ref.watch(todayProvider);
    final DateTime trackingDate = selectedDate == null
        ? today
        : dateOnly(selectedDate!);
    final HabitEngine engine = ref.watch(habitEngineProvider);
    final HabitStats stats =
        ref.watch(habitStatsProvider)[habit.id] ?? HabitStats.empty;
    final CompletionRecord? record = data.recordsFor(habit.id)[dateKey(trackingDate)];
    final Color color = habit.color;
    final bool quit = habit.type == HabitType.quit;
    final bool slipped = quit && engine.isSlipped(habit, record);
    final bool complete = quit ? !slipped : engine.isCompleted(habit, record);
    final bool canPop = !returnToDashboard && context.canPop();

    void goBack() {
      if (returnToDashboard) {
        context.go(AppRoutes.dashboard);
      } else if (context.canPop()) {
        context.pop();
      } else {
        // The edit-save flow replaces the form route with this detail route.
        // If there is no prior route to pop, return to the main Dashboard.
        context.go(AppRoutes.dashboard);
      }
    }

    return PopScope<Object?>(
      canPop: canPop,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop && !canPop && context.mounted) {
          context.go(AppRoutes.dashboard);
        }
      },
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[color.withAlpha(70), Colors.black],
              stops: const <double>[0, 0.5],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    children: <Widget>[
                      IconButton(
                        tooltip: 'Back',
                        icon: const Icon(Icons.arrow_back),
                        onPressed: goBack,
                      ),
                      const Spacer(),
                      if(!quit&&!habit.isArchived)IconButton(tooltip:'Focus',icon:const Icon(Icons.timer_outlined),
                        onPressed:()=>context.push(Uri(path:'/focus',queryParameters:{'key':'habit/${habit.id}'}).toString())),
                      IconButton(
                        tooltip: 'Options',
                        icon: const Icon(Icons.more_vert),
                        onPressed: () => _showOptions(context, ref, habit),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(
                      AppDimens.pagePadding,
                      0,
                      AppDimens.pagePadding,
                      AppDimens.gapLg,
                    ),
                    children: <Widget>[
                      Center(
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Icon(habit.icon, color: Colors.black, size: 40),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        habit.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: _StatusChip(
                          color: slipped ? AppColors.danger : color,
                          label: _statusLabel(
                            habit,
                            complete,
                            slipped,
                            record,
                            trackingDate.isAtSameMomentAs(dateOnly(today)),
                          ),
                        ),
                      ),
                      if (habit.tracking == TrackingMethod.count) ...<Widget>[
                        const SizedBox(height: 6),
                        Text(
                          'Current count: ${countLabel(habit, record?.count ?? 0)}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: AppDimens.gapLg),
                      Row(
                        children: <Widget>[
                          _InfoChip(
                            label: frequencyLabel(habit),
                            onTap: () => showHabitInfoSheet(context, habit),
                          ),
                          const Spacer(),
                          _IconAction(
                            icon: Icons.emoji_events_outlined,
                            tooltip: Journey.from(data.settings).awards,
                            onTap: () => showAchievementsSheet(context, habit.id),
                          ),
                          const SizedBox(width: 8),
                          _IconAction(
                            icon: Icons.bar_chart_rounded,
                            tooltip: 'Analytics',
                            onTap: () =>
                                context.push(AppRoutes.habitAnalytics(habit.id)),
                          ),
                          const SizedBox(width: 8),
                          _IconAction(
                            icon: Icons.calendar_month_outlined,
                            tooltip: 'History',
                            onTap: () => showHistorySheet(context, habit.id),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppDimens.gap),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: StatTile(
                              value: '${stats.currentStreak}',
                              label: 'Current Streak',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: StatTile(
                              value: '${stats.bestStreak}',
                              label: 'Best Streak',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: StatTile(
                              value: percentLabel(stats.score),
                              label: 'Score',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppDimens.gap),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _ActionButton(
                              icon: Icons.note_add_outlined,
                              label: 'Note',
                              color: color,
                              onTap: () => context
                                  .push(AppRoutes.noteNew(habitId: habit.id)),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ActionButton(
                              icon: Icons.photo_camera_outlined,
                              label: 'Photo',
                              color: color,
                              onTap: () => showMessage(
                                context,
                                'Photo attachments need the camera plugin, '
                                'planned for Stage 4.',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _ActionButton(
                              icon: Icons.mic_none_rounded,
                              label: 'Audio',
                              color: color,
                              onTap: () => showMessage(
                                context,
                                'Voice notes need the microphone plugin, '
                                'planned for Stage 4.',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (habit.tracking == TrackingMethod.count) ...<Widget>[
                        Row(
                          children: <Widget>[
                            _CountActionButton(
                              icon: Icons.remove_rounded,
                              tooltip: 'Decrease by ${formatNumber(habit.step)}',
                              onTap: () => decreaseCountDay(context, ref, habit, trackingDate),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => tapDay(context, ref, habit, trackingDate),
                                onLongPress: () => longPressDay(context, ref, habit, trackingDate),
                                child: Container(
                                  height: 54,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: slipped
                                        ? AppColors.danger.withAlpha(120)
                                        : color.withAlpha(complete ? 200 : 90),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        slipped ? Icons.close_rounded : Icons.add_rounded,
                                        color: complete && !slipped ? Colors.black : Colors.white,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _doneLabel(habit, complete, slipped),
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w600,
                                          color: complete && !slipped ? Colors.black : Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _CountActionButton(
                              icon: Icons.restart_alt_rounded,
                              tooltip: "Reset this day's count",
                              onTap: () => resetCountDay(context, ref, habit, trackingDate),
                            ),
                          ],
                        ),
                      ] else
                        GestureDetector(
                          onTap: () => tapDay(context, ref, habit, trackingDate),
                          onLongPress: () => longPressDay(context, ref, habit, trackingDate),
                          child: Container(
                            height: 54,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: slipped
                                  ? AppColors.danger.withAlpha(120)
                                  : color.withAlpha(complete ? 200 : 90),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  slipped ? Icons.close_rounded : Icons.check_circle_rounded,
                                  color: complete && !slipped ? Colors.black : Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _doneLabel(habit, complete, slipped),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    color: complete && !slipped ? Colors.black : Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: AppDimens.gapLg),
                      _Timeline(habit: habit, data: data),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _statusLabel(
    Habit habit,
    bool complete,
    bool slipped,
    CompletionRecord? record,
    bool isToday,
  ) {
    if (habit.type == HabitType.quit) {
      if (isToday) return slipped ? 'Slipped today' : 'Slip-free today';
      return slipped ? 'Slip recorded' : 'No slip recorded';
    }
    if (complete) return 'Completed';
    if (habit.tracking == TrackingMethod.count) {
      return 'Not Completed - ${countLabel(habit, record?.count ?? 0)}';
    }
    return 'Not Completed';
  }

  String _doneLabel(Habit habit, bool complete, bool slipped) {
    if (habit.type == HabitType.quit) {
      switch (habit.tracking) {
        case TrackingMethod.tick:
          return slipped ? 'Undo slip' : 'I slipped';
        case TrackingMethod.count:
          return 'Add ${formatNumber(habit.step)} (slip)';
        case TrackingMethod.checklist:
          return 'Mark slips';
      }
    }
    switch (habit.tracking) {
      case TrackingMethod.tick:
        return complete ? 'Mark not done' : 'Done';
      case TrackingMethod.count:
        final String unit = habit.unit.isEmpty ? '' : ' ${habit.unit}';
        return 'Add ${formatNumber(habit.step)}$unit';
      case TrackingMethod.checklist:
        return 'Open checklist';
    }
  }

  Future<void> _showOptions(
    BuildContext context,
    WidgetRef ref,
    Habit habit,
  ) async {
    final GoRouter router = GoRouter.of(context);

    // Return the selected action from the sheet, then wait for the sheet's
    // reverse transition to finish before performing navigation. Previously,
    // the action callback popped the sheet and immediately popped the router;
    // both routes share the root Navigator, so the second pop could consume the
    // still-dismissing sheet instead of the habit detail page.
    final String? action = await showTickSheet<String>(
      context: context,
      title: 'Options',
      builder: (BuildContext sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SheetOptionTile(
              icon: Icons.ios_share_rounded,
              label: 'Share Progress',
              onTap: () => Navigator.of(sheetContext).pop('share'),
            ),
            SheetOptionTile(
              icon: Icons.edit_outlined,
              label: 'Edit',
              onTap: () => Navigator.of(sheetContext).pop('edit'),
            ),
            SheetOptionTile(
              icon: habit.isArchived
                  ? Icons.unarchive_outlined
                  : Icons.archive_outlined,
              label: habit.isArchived ? 'Restore' : 'Archive',
              onTap: () => Navigator.of(sheetContext).pop('archive'),
            ),
            SheetOptionTile(
              icon: Icons.delete_outline_rounded,
              label: 'Delete',
              color: AppColors.danger,
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
            const SizedBox(height: AppDimens.gapSm),
          ],
        );
      },
    );

    if (!context.mounted || action == null) return;

    switch (action) {
      case 'share':
        context.push(AppRoutes.shareProgressFor(habit.id));
        return;
      case 'edit':
        context.push(AppRoutes.habitEdit(habit.id));
        return;
      case 'archive':
        final bool ok = await guarded(
          context,
          () => ref
              .read(appDataProvider.notifier)
              .setArchived(habit.id, !habit.isArchived),
        );
        if (!ok || !context.mounted) return;
        showMessage(
          context,
          habit.isArchived ? 'Habit restored.' : 'Habit archived.',
        );
        // Archive is a terminal action for this detail view. Replace the
        // full-screen route with the Habits destination explicitly.
        router.go(AppRoutes.habits);
        return;
      case 'delete':
        final bool sure = await showConfirmDialog(
          context,
          title: 'Delete habit?',
          message: 'This permanently deletes "${habit.title}" with its '
              'history, achievements and notes.',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (!sure || !context.mounted) return;
        final bool ok = await guarded(
          context,
          () => ref.read(appDataProvider.notifier).deleteHabit(habit.id),
          message: 'Could not delete',
        );
        if (ok && context.mounted) {
          // The deleted detail route is no longer a valid destination.
          router.go(AppRoutes.habits);
        }
        return;
    }
  }

}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: color.withAlpha(50),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _CountActionButton extends StatelessWidget {
  const _CountActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 54,
              child: Icon(icon, color: AppColors.textPrimary),
            ),
          ),
        ),
      );
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.surface.withAlpha(200),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.info_outline_rounded,
              size: 16,
              color: AppColors.textSecondary,
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.surface.withAlpha(200),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 22),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: color.withAlpha(60),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 18),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- timeline

class _TimelineEvent {
  const _TimelineEvent({
    required this.date,
    required this.icon,
    required this.label,
    this.noteId,
  });

  final DateTime date;
  final IconData icon;
  final String label;
  final String? noteId;
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.habit, required this.data});

  final Habit habit;
  final AppData data;

  List<_TimelineEvent> _events() {
    final List<_TimelineEvent> events = <_TimelineEvent>[
      _TimelineEvent(
        date: dateOnly(habit.createdAt),
        icon: Icons.flag_rounded,
        label: 'Task Started',
      ),
    ];
    if (habit.showStreaksOnTimeline) {
      data.achievementsFor(habit.id).forEach((int milestone, String key) {
        final DateTime? d = parseDateKey(key);
        if (d != null) {
          events.add(
            _TimelineEvent(
              date: d,
              icon: Icons.local_fire_department_rounded,
              label: '${daysLabel(milestone)} streak',
            ),
          );
        }
      });
    }
    for (final Note n in data.notes.where((Note n) => n.habitId == habit.id)) {
      final String firstLine = n.body.trim().split('\n').first;
      final String text = n.title.trim().isNotEmpty ? n.title.trim() : firstLine;
      events.add(
        _TimelineEvent(
          date: dateOnly(n.createdAt),
          icon: Icons.sticky_note_2_outlined,
          label: text.isEmpty ? 'Note' : 'Note: $text',
          noteId: n.id,
        ),
      );
    }
    events.sort((_TimelineEvent a, _TimelineEvent b) => b.date.compareTo(a.date));
    return events;
  }

  @override
  Widget build(BuildContext context) {
    final List<_TimelineEvent> events = _events();
    final List<Widget> children = <Widget>[];
    String? currentMonth;
    for (final _TimelineEvent e in events) {
      final String month = monthYear(e.date);
      if (month != currentMonth) {
        currentMonth = month;
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Center(
              child: Text(
                month,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        );
      }
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.surfaceRaised,
                  shape: BoxShape.circle,
                  border: Border.all(color: habit.color, width: 2),
                ),
                child: Icon(habit.icon, size: 20, color: habit.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: e.noteId == null
                      ? null
                      : () => context.push(AppRoutes.noteEdit(e.noteId!)),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(e.icon, size: 18, color: AppColors.gold),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            e.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '${e.date.day} ${monthShort(e.date)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(children: children);
  }
}
