import 'dart:math' as math;
import 'week_rules.dart';

import '../../core/utils/date_utils.dart';
import '../models/models.dart';

/// Result of evaluating one habit on one calendar day.
enum DayOutcome {
  /// After today.
  future,

  /// Before the habit was created (or its first record).
  beforeStart,

  /// A day the habit is not due; never affects streaks or rates.
  notScheduled,

  /// Today, not completed yet. Neither breaks nor extends a streak.
  pending,

  /// Build: completed. Quit: slip-free.
  success,

  /// Build: due day that passed without completion. Quit: slipped.
  failure,
}

/// "Expected" vs "completed" units over some days. Count/checklist Build
/// habits may contribute fractional completed units based on their daily
/// progress. Regular habits expect 1 per due day; flexible habits expect the
/// period target distributed across the period's calendar days.
class Tally {
  const Tally({this.expected = 0, this.completed = 0});

  static const Tally zero = Tally();

  final double expected;
  final double completed;

  bool get hasData => expected > 0;

  /// completed / expected, limited to 0..1. Zero when nothing was expected.
  double get rate {
    if (expected <= 0) return 0;
    final double r = completed / expected;
    return r > 1 ? 1 : r;
  }

  Tally operator +(Tally other) => Tally(
        expected: expected + other.expected,
        completed: completed + other.completed,
      );
}

/// Everything shown about one habit's performance.
class HabitStats {
  const HabitStats({
    required this.currentStreak,
    required this.bestStreak,
    required this.score,
    required this.hasScoreData,
    required this.totalCompletions,
    required this.daysTracked,
    required this.completionRate,
  });

  static const HabitStats empty = HabitStats(
    currentStreak: 0,
    bestStreak: 0,
    score: 0,
    hasScoreData: false,
    totalCompletions: 0,
    daysTracked: 0,
    completionRate: 0,
  );

  /// Current run, in days.
  final int currentStreak;

  /// Longest run ever, in days.
  final int bestStreak;

  /// 0..1: completion rate over the last 30 days (see README).
  final double score;

  /// False when there were no due days in the score window.
  final bool hasScoreData;

  /// Days completed (Build) or slip-free (Quit) since the habit started.
  final int totalCompletions;

  /// Calendar days from the habit's start to today, inclusive.
  final int daysTracked;

  /// 0..1: completion rate since the habit started.
  final double completionRate;
}

class _Streaks {
  const _Streaks(this.current, this.best);
  final int current;
  final int best;
}

/// All streak, completion and score rules in one place so every screen uses
/// the same formulas. Pure Dart: no Flutter, no database.
///
/// [today] must be a date-only value in local time.
class HabitEngine {
  const HabitEngine({required this.today,this.versions=const {},this.settings=const {}});
  final Map<String,String> settings;
  bool resting(DateTime d)=>weekdayTarget(settings,d)==0;
  final Map<String,Map<String,Habit>> versions;

  final DateTime today;

  /// Score = completion rate over this many most recent days.
  static const int scoreWindowDays = 30;

  Habit rulesOn(Habit current, DateTime date) {
    if (!date.isBefore(today)) return current;
    final key=dateKey(date);
    final history=versions[current.id];
    if(history==null) return current;
    String? best;
    for(final effective in history.keys){
      if(effective.compareTo(key)<=0 && (best==null || effective.compareTo(best)>0)) best=effective;
    }
    return history[best] ?? current;
  }

  HabitDay _day(Habit habit,CompletionRecord? record) =>
      HabitDay(habit,record,historical:record!=null && record.dateKey.compareTo(dateKey(today))<0);

  bool isCompleted(Habit habit,CompletionRecord? record) => _day(habit,record).complete;
  bool isSlipped(Habit habit,CompletionRecord? record) => _day(habit,record).slipped;
  bool isSuccess(Habit habit,CompletionRecord? record) => _day(habit,record).success;
  double dayProgress(Habit habit,CompletionRecord? record) => _day(habit,record).progress;

  bool _isFlexible(Habit habit) =>
      habit.type == HabitType.build && habit.schedule.isFlexible;

  /// Build count/checklist habits contribute their actual daily progress to
  /// analytics. Streaks and day-level completion still require the full goal.
  bool _usesPartialAnalyticsProgress(Habit habit) =>
      habit.type == HabitType.build &&
      (habit.tracking == TrackingMethod.count ||
          habit.tracking == TrackingMethod.checklist);

  /// First day that counts for [habit]: its creation day, or an earlier day
  /// that already has a record (so back-filled history is never ignored).
  DateTime startDate(Habit habit, Map<String, CompletionRecord> records) {
    DateTime start = dateOnly(habit.createdAt);
    for (final String key in records.keys) {
      final DateTime? d = parseDateKey(key);
      if (d != null && d.isBefore(start)) start = d;
    }
    return start;
  }

  /// Outcome of [habit] on [date]. [start] comes from [startDate].
  DayOutcome outcomeOn(
    Habit habit,
    DateTime date,
    Map<String, CompletionRecord> records,
    DateTime start,
  ) {
    final DateTime day = dateOnly(date);
    if (day.isAfter(today)) return DayOutcome.future;
    if(resting(day))return DayOutcome.notScheduled;
    if (day.isBefore(start)) return DayOutcome.beforeStart;
    final CompletionRecord? record = records[dateKey(day)];
    habit = rulesOn(habit,day);

    if (habit.archivedAt != null && dateOnly(habit.archivedAt!).isBefore(day)) return DayOutcome.notScheduled;
    if (_day(habit,record).quit) {
      // Quit habits are always "everyday": clean unless a slip was recorded.
      return isSlipped(habit, record) ? DayOutcome.failure : DayOutcome.success;
    }
    if (_isFlexible(habit)) {
      // Days are optional; only a completed day is shown.
      return isCompleted(habit, record)
          ? DayOutcome.success
          : DayOutcome.notScheduled;
    }
    if (!habit.schedule.isScheduledOn(day)) return DayOutcome.notScheduled;
    if (isCompleted(habit, record)) return DayOutcome.success;
    return isSameDay(day, today) ? DayOutcome.pending : DayOutcome.failure;
  }

  /// Whether a Build habit is scheduled for a calendar date. Unlike
  /// [isDueOn], this also evaluates future dates so the Tasks page can preview
  /// upcoming scheduled habits.
  bool isScheduledOn(
    Habit habit,
    DateTime date,
    Map<String, CompletionRecord> records,
  ) {
    final DateTime day = dateOnly(date);
    habit=rulesOn(habit,day);
    if (resting(day)||habit.isArchived || habit.type != HabitType.build) return false;
    if (day.isBefore(startDate(habit, records))) return false;
    if (_isFlexible(habit)) {
      if (isCompleted(habit, records[dateKey(day)])) return true;
      return _completedInPeriodBefore(habit, day, records) <
          habit.schedule.timesPerPeriod;
    }
    return habit.schedule.isScheduledOn(day);
  }

  /// Whether the habit should appear under the dashboard "Due" filter on
  /// [date]. Future dates are deliberately excluded from the dashboard.
  bool isDueOn(
    Habit habit,
    DateTime date,
    Map<String, CompletionRecord> records,
  ) {
    final DateTime day = dateOnly(date);
    final DateTime start = startDate(habit, records);
    if (resting(day)||day.isAfter(today) || day.isBefore(start)) return false;
    if (habit.type == HabitType.quit) return true;
    return isScheduledOn(habit, day, records);
  }

  int _completedInPeriodBefore(
    Habit habit,
    DateTime day,
    Map<String, CompletionRecord> records,
  ) {
    final DateTime ps = _periodStart(habit, day);
    int count = 0;
    for (DateTime d = ps; d.isBefore(day); d = addDays(d, 1)) {
      if (!resting(d)&&isCompleted(habit, records[dateKey(d)])) count++;
    }
    return count;
  }

  // ----------------------------------------------------------------- periods

  bool _weekly(Habit habit) => habit.schedule.period == PeriodUnit.week;

  DateTime _periodStart(Habit habit, DateTime d) =>
      _weekly(habit) ? weekStart(d) : monthStart(d);

  DateTime _periodEnd(Habit habit, DateTime ps) =>
      _weekly(habit) ? addDays(ps, 6) : monthEnd(ps);

  DateTime _nextPeriod(Habit habit, DateTime ps) => _weekly(habit)
      ? addDays(ps, 7)
      : DateTime(ps.year, ps.month + 1, 1);

  /// Expected completions per day for a "some days per period" habit.
  double _flexRate(Habit habit, DateTime day) {
    final int length = _weekly(habit) ? 7 : daysInMonth(day.year, day.month);
    return math.min(1.0, habit.schedule.timesPerPeriod / length);
  }

  // ------------------------------------------------------------------ tallies

  /// Expected/completed units for one day. Build count/checklist habits
  /// contribute their actual fraction of progress, even before full completion.
  Tally tallyDay(
    Habit habit,
    DateTime date,
    Map<String, CompletionRecord> records,
    DateTime start,
  ) {
    final DateTime day = dateOnly(date);
    if (resting(day)||day.isAfter(today) || day.isBefore(start)) return Tally.zero;
    final CompletionRecord? record = records[dateKey(day)];
    habit = rulesOn(habit,day);
    final bool partialProgress = _usesPartialAnalyticsProgress(habit);

    if (_isFlexible(habit)) {
      final double progress = partialProgress
          ? dayProgress(habit, record)
          : (isCompleted(habit, record) ? 1 : 0);
      if (isSameDay(day, today) && progress <= 0) return Tally.zero;
      return Tally(
        expected: _flexRate(habit, day),
        completed: progress,
      );
    }

    final DayOutcome outcome = outcomeOn(habit, day, records, start);
    if (partialProgress) {
      final double progress = dayProgress(habit, record);
      switch (outcome) {
        case DayOutcome.success:
        case DayOutcome.failure:
          return Tally(expected: 1, completed: progress);
        case DayOutcome.pending:
          // Keep an untouched current day out of the denominator, but include
          // any count/checklist work already recorded for today.
          return progress > 0
              ? Tally(expected: 1, completed: progress)
              : Tally.zero;
        case DayOutcome.future:
        case DayOutcome.beforeStart:
        case DayOutcome.notScheduled:
          return Tally.zero;
      }
    }

    switch (outcome) {
      case DayOutcome.success:
        return const Tally(expected: 1, completed: 1);
      case DayOutcome.failure:
        return const Tally(expected: 1, completed: 0);
      case DayOutcome.future:
      case DayOutcome.beforeStart:
      case DayOutcome.notScheduled:
      case DayOutcome.pending:
        return Tally.zero;
    }
  }

  /// Sum of [tallyDay] over [from]..[to] (inclusive), clipped to the habit's
  /// lifetime.
  Tally tallyRange(
    Habit habit,
    Map<String, CompletionRecord> records,
    DateTime from,
    DateTime to, {
    DateTime? start,
  }) {
    final DateTime s = start ?? startDate(habit, records);
    DateTime first = dateOnly(from);
    DateTime last = dateOnly(to);
    if (first.isBefore(s)) first = s;
    if (last.isAfter(today)) last = today;
    Tally total = Tally.zero;
    for (DateTime d = first; !d.isAfter(last); d = addDays(d, 1)) {
      total += tallyDay(habit, d, records, s);
    }
    return total;
  }

  // ----------------------------------------------------------------- streaks

  _Streaks _regularStreaks(
    Habit habit,
    Map<String, CompletionRecord> records,
    DateTime start,
  ) {
    int run = 0;
    int best = 0;
    for (DateTime d = start; !d.isAfter(today); d = addDays(d, 1)) {
      switch (outcomeOn(habit, d, records, start)) {
        case DayOutcome.success:
          run++;
          if (run > best) best = run;
        case DayOutcome.failure:
          run = 0;
        case DayOutcome.future:
        case DayOutcome.beforeStart:
        case DayOutcome.notScheduled:
        case DayOutcome.pending:
          break;
      }
    }
    return _Streaks(run, best);
  }

  /// "Some days per period": a period (week or month) succeeds when it has at
  /// least `timesPerPeriod` completed days. The streak is the number of
  /// completed days inside consecutive successful periods. The period that is
  /// still running neither breaks nor ends the streak; a first, partial period
  /// is never penalised.
  _Streaks _flexibleStreaks(
    Habit habit,
    Map<String, CompletionRecord> records,
    DateTime start,
  ) {

    int run = 0;
    int best = 0;
    int inProgress = 0;
    for (DateTime ps = _periodStart(habit, start);
        !ps.isAfter(today);
        ps = _nextPeriod(habit, ps)) {
      final initial=rulesOn(habit,ps.isBefore(start) ? start : ps);
      final target=initial.schedule.isFlexible ? initial.schedule.timesPerPeriod : habit.schedule.timesPerPeriod;
      final DateTime pe = _periodEnd(habit, ps);
      int completed = 0;
      int eligible=0;
      for (DateTime d = ps; !d.isAfter(pe) && !d.isAfter(today); d = addDays(d, 1)) {
        if (d.isBefore(start)||resting(d)) continue;
        eligible++;
        if (isCompleted(habit, records[dateKey(d)])) completed++;
      }
      final bool closed = pe.isBefore(today);
      final bool partialFirst = start.isAfter(ps);
      if(eligible==0)continue;
      if (completed >= (closed?math.min(target,eligible):target)) {
        run += completed;
        if (run > best) best = run;
      } else if (!closed) {
        inProgress = completed;
        if (run + completed > best) best = run + completed;
      } else if (partialFirst) {
        run += completed;
        if (run > best) best = run;
      } else {
        run = 0;
      }
    }
    return _Streaks(run + inProgress, best);
  }

  // ------------------------------------------------------------------- stats

  HabitStats stats(Habit habit, Map<String, CompletionRecord> records) {
    final DateTime start = startDate(habit, records);
    if (start.isAfter(today)) return HabitStats.empty;

    final _Streaks streaks = _isFlexible(habit)
        ? _flexibleStreaks(habit, records, start)
        : _regularStreaks(habit, records, start);

    DateTime windowStart = addDays(today, -(scoreWindowDays - 1));
    if (windowStart.isBefore(start)) windowStart = start;
    final Tally window =
        tallyRange(habit, records, windowStart, today, start: start);
    final Tally lifetime = tallyRange(habit, records, start, today, start: start);

    int completions = 0;
    for (DateTime d = start; !d.isAfter(today); d = addDays(d, 1)) {
      final CompletionRecord? r = records[dateKey(d)];
      if (_day(rulesOn(habit,d),r).quit) {
        if (!isSlipped(habit, r)) completions++;
      } else if (isCompleted(habit, r)) {
        completions++;
      }
    }

    return HabitStats(
      currentStreak: streaks.current,
      bestStreak: streaks.best,
      score: window.rate,
      hasScoreData: window.hasData,
      totalCompletions: completions,
      daysTracked: daysBetween(start, today) + 1,
      completionRate: lifetime.rate,
    );
  }

  /// Overall Habit Score (0..1): the mean score of habits that have data.
  double overallScore(Iterable<HabitStats> all) {
    double sum = 0;
    int n = 0;
    for (final HabitStats s in all) {
      if (s.hasScoreData) {
        sum += s.score;
        n++;
      }
    }
    return n == 0 ? 0 : sum / n;
  }
}

/// Shared by dashboard, analytics, streaks and productivity. An optional
/// goal absent in a saved rule is different from a pre-snapshot record.
class HabitDay {
  HabitDay(this.habit,this.input,{required bool historical})
      : saved=historical ? input : null;
  final Habit habit;
  final CompletionRecord? input;
  final CompletionRecord? saved;
  bool get quit => (saved?.habitType ?? habit.type.name)==HabitType.quit.name;
  String get method => saved?.trackingMethod ?? habit.tracking.name;
  double get goal => (saved?.trackingMethod==null ? habit.dailyGoal : saved?.dailyGoalSnapshot) ?? 0;
  Set<String> get ids => saved?.checklistItemIds ?? habit.checklist.map((i)=>i.id).toSet();
  double get count => input?.count ?? 0;
  bool get slipped => switch(method){
    'count'=>count>goal+1e-9,
    'checklist'=>input?.checkedItemIds.any(ids.contains) ?? false,
    _=>input?.slipped ?? false,
  };
  double get fraction {
    if(input==null) return 0;
    if(method=='count') return goal<=0 ? (count>1e-9 ? 1 : 0) : (count/goal).clamp(0,1).toDouble();
    if(method=='checklist'){
      final active=ids;
      return active.isEmpty ? 0 : input!.checkedItemIds.intersection(active).length/active.length;
    }
    return input!.done ? 1 : 0;
  }
  bool get complete => method=='count' && goal>0 ? count>=goal-1e-9 : fraction>=1;
  bool get success => quit ? !slipped : complete;
  double get progress => quit ? (slipped?0:1) : fraction;
}
