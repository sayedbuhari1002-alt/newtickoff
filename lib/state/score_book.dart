import 'dart:convert';
import '../core/utils/date_utils.dart';
import '../domain/logic/habit_engine.dart';
import '../domain/logic/productivity_engine.dart';
import '../domain/models/models.dart';
import 'app_data.dart';
import 'app_settings.dart';

/// One read model for charts, widgets and the score breakdown. Cached indexes
/// are keyed by immutable list identity, so a task tick does not re-index usage.
class ScoreBook {
  ScoreBook(this.data,DateTime clock):today=dateOnly(clock);
  final DateTime today;
  final AppData data;
  static final _usage=Expando<Map<String,List<AppUsageRecord>>>();
  static final _manual=Expando<Map<String,List<DistractionLog>>>();
  static final _events=Expando<Map<String,List<TaskProgressEvent>>>();
  static final _history=Expando<Map<String,List<TaskActivity>>>();
  static final _results=Expando<Map<String,ProductivityDayScore>>();

  static Map<String,List<T>> _byDay<T>(List<T> list,DateTime Function(T) start,[DateTime Function(T)? end]){
    final result=<String,List<T>>{};
    for(final item in list){
      final first=dateOnly(start(item));
      final stop=end==null ? addDays(first,1) : end(item);
      for(var d=first; d.isBefore(stop); d=addDays(d,1)){
        (result[dateKey(d)] ??= <T>[]).add(item);
      }
    }
    return result;
  }

  ProductivityDayScore read(DateTime day){
    final key=dateKey(day);
    final cache=_results[data] ??= {};
    return cache.putIfAbsent('${dateKey(today)}/$key',(){
      final archived=data.recorded[key];
      if(archived!=null && dateOnly(day).isBefore(today)){
        return decode(day,archived,data.targetForDate(day));
      }
      return compute(day);
    });
  }

  ProductivityDayScore compute(DateTime day){
    final key=dateKey(day);
    final usage=_usage[data.appUsageRecords] ??= _byDay(data.appUsageRecords,(v)=>v.startAt,(v)=>v.endAt);
    final logs=_manual[data.distractionLogs] ??= _byDay(data.distractionLogs,(v)=>v.startAt,(v)=>v.endAt);
    final events=_events[data.taskProgressEvents] ??= _byDay(data.taskProgressEvents,(v)=>v.occurredAt);
    final history=_history[data.taskActivities] ??= _byDay(data.taskActivities,(v)=>v.occurredAt);
    final boundary=DateTime.tryParse(data.settings[AppSettingKeys.productivityScoringStartDate] ?? '');
    final old=boundary==null || dateOnly(day).isBefore(boundary);
    final rules=HabitEngine(today:today,versions:data.versions,settings:data.settings);
    final future=dateOnly(day).isAfter(today);
    // New-format historical rows carry the day's completion and group
    // state. Do not build maps of every live task for empty historical days.
    final emptyHistory=!old && dateOnly(day).isBefore(today) && !history.containsKey(key) && !events.containsKey(key);
    return const ProductivityEngine().calculateDay(
      date:day,today:today,target:data.targetForDate(day),
      habits:future ? const [] : data.habits.map((h)=>rules.rulesOn(h,day)).toList(),
      completions:data.completions,tasks:future || emptyHistory ? const [] : data.tasks,
      activities:future ? const [] : old ? data.taskActivities : history[key] ?? const [],
      progressEvents:future ? const [] : old ? data.taskProgressEvents : events[key] ?? const [],
      assignments:const [],distractionCategories:data.distractionCategories,
      distractionLogs:future ? const [] : logs[key] ?? const [],
      appUsageRecords:future ? const [] : usage[key] ?? const [],
      currentStateScoringStartDate:boundary,
    );
  }

  static String encode(ProductivityDayScore score){
    List<Object> item(ProductivityContribution c)=>[c.label,(c.points*1000000).round(),c.kind,c.detail];
    return jsonEncode({'schema':1,'earned':score.contributions.map(item).toList(),
        'cost':score.penalties.map(item).toList()});
  }

  static ProductivityDayScore decode(DateTime day,String payload,double target){
    final raw=jsonDecode(payload) as Map<String,dynamic>;
    if(raw['schema']!=1) throw const FormatException('Unknown daily summary');
    List<ProductivityContribution> items(String key)=>[
      for(final row in raw[key] as List<dynamic>)
        ProductivityContribution(label:row[0] as String,points:(row[1] as int)/1000000,
          kind:row[2] as String,detail:row[3] as String),
    ];
    final plus=items('earned'),minus=items('cost');
    int sum(List<ProductivityContribution> list)=>list.fold<int>(0,(s,v)=>s+(v.points*1000000).round());
    final a=sum(plus),b=sum(minus);
    return ProductivityDayScore(date:dateOnly(day),target:target,achievementPoints:a/1000000,
      penaltyPoints:b/1000000,rawNetScore:(a-b)/1000000,netScore:a>b ? (a-b)/1000000 : 0,
      contributions:plus,penalties:minus);
  }
}
