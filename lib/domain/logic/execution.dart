import 'dart:convert';
import '../../core/utils/date_utils.dart';
import '../../state/app_data.dart';
import '../models/planning.dart';

const focusKey='execution.active';
const historyPrefix='execution.finished.';
const weekPrefix='execution.week.';

class FocusRun {
  const FocusRun(this.id,this.key,this.group,this.estimate,this.segments,this.started,this.limit,{this.sample=false});
  final String id,key,group;
  final int estimate,limit;
  // UTC milliseconds. Retain both endpoints so pauses and midnight are exact.
  final List<(int,int)> segments;
  final int? started;
  final bool sample;
  factory FocusRun.decode(String value){
    final v=jsonDecode(value) as Fields;
    return FocusRun(v['id'],v['key'],v['group'],v['estimate'],
      [for(final r in v['segments']) (r[0] as int,r[1] as int)],v['started'],v['limit'],sample:v['sample']==true);
  }
  String encode()=>jsonEncode({'id':id,'key':key,'group':group,'estimate':estimate,
    'segments':[for(final r in segments)[r.$1,r.$2]],'started':started,'limit':limit,'sample':sample});
  int get logged=>segments.fold<int>(0,(n,s)=>n+s.$2-s.$1);
  int until(int now){
    final start=started??now;
    if(now<=start)return start;
    return limit==0?now:now.clamp(start,start+limit*60000-logged).toInt();
  }
  int elapsed(int now)=>logged+until(now)-(started??now);
  bool ended(int now)=>limit>0&&elapsed(now)>=limit*60000;
  FocusRun pause(int now,{bool finished=false})=>FocusRun(id,key,group,estimate,
    [...segments,if(started!=null&&until(now)>started!)(started!,until(now))],null,limit,sample:finished);
  FocusRun resume(int now){
    if(started!=null||ended(now)||segments.isNotEmpty&&segments.last.$2>now)throw StateError('Check timer or device clock.');
    return FocusRun(id,key,group,estimate,segments,now,limit);
  }
  int during(DateTime day){
    final a=dateOnly(day).millisecondsSinceEpoch,b=addDays(day,1).millisecondsSinceEpoch;
    return segments.fold<int>(0,(n,s)=>n+(s.$2.clamp(a,b)-s.$1.clamp(a,b)).toInt());
  }
}
FocusRun? activeRun(AppData data){
  final value=data.settings[focusKey];
  return value==null||value.isEmpty?null:FocusRun.decode(value);
}
List<FocusRun> history(AppData d)=>[for(final e in d.settings.entries)if(e.key.startsWith(historyPrefix))FocusRun.decode(e.value)]
  ..sort((a,b)=>b.segments.last.$2.compareTo(a.segments.last.$2));

String groupFor(AppData d,String key){
  if(key.startsWith('habit/'))return key;
  final t=d.taskById(key.substring(5));
  if(t==null)return key;
  final category=t.category.trim().toLowerCase();
  return category.isEmpty?'title/${t.title.trim().toLowerCase()}':'category/$category';
}

int? suggestedMinutes(Iterable<FocusRun> all,String group,int estimate){
  if(estimate<1)return null;
  final ratios=all.where((x)=>x.group==group&&x.sample&&x.estimate>0&&x.logged>=60000)
    .take(12).map((x)=>x.logged/(60000*x.estimate)).toList()..sort();
  if(ratios.length<3)return null;
  final mid=ratios.length~/2;
  final median=(ratios[mid]+ratios[(ratios.length-1)~/2])/2;
  return (estimate*median.clamp(.5,2)).round().clamp(1,1440).toInt();
}

List<String> usageAlerts(AppData data,String day){
  final result=<String>[];
  for(final row in data.appUsageDailyTotals.where((r)=>r.dateKey==day)){
    for(final c in data.distractionCategories.where((c)=>c.autoTrack&&c.id==row.categoryId)){
      final budget=c.dailyAllowanceMinutesByPackage[row.packageName]??0;
      if(budget<=0)continue;
      final percent=(100*row.displayMillis/(60000*budget)).floor();
      if(percent>=50){
        final level=percent>=100?'Limit reached':percent>=80?'Near limit':'Halfway';
        result.add('$level · ${row.packageName} · ${row.displayMillis~/60000}/$budget min ($percent%)');
      }
    }
  }
  return result;
}

Map<String,int> delays(AppData d,DateTime today){
  final since=addDays(today,-29);
  final open=d.tasks.where((t)=>!t.isCompleted&&!t.isPaused&&!t.isGroup).map((t)=>t.id).toSet();
  final counts=<String,int>{};
  for(final e in d.taskActivities){
    if(open.contains(e.taskId)&&e.eventType=='task_postponed'&&!e.occurredAt.isBefore(since)&&e.occurredAt.isBefore(addDays(today,1))){
      counts[e.taskId]=(counts[e.taskId]??0)+1;
    }
  }
  return counts..removeWhere((_,n)=>n<3);
}
