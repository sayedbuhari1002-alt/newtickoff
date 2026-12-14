part of 'app_state.dart';

PlanningStore? _planning(AppRepository repo) =>
    repo is PlanningAccess ? (repo as PlanningAccess).planning : null;

extension _PlanningChanges on _Change {
  PlanningStore get store=>_planning(_repo)??(throw StateError('Planning requires local storage.'));

  Future<void> refreshCatalog() async {
    _current=_current.copyWith(catalog:await store.catalog());
  }

  Future<void> editProfile(String key,Profile? value) async {
    if(value==null)return;
    if(value.minutes!=null&&!validMinutes(value.minutes))throw ArgumentError('Use 1–1440 minutes.');
    await store.profile(key,value);
    await refreshCatalog();
  }

  Future<void> inheritProfile(String from,String to,{bool repeat=false})async{
    final p=_current.catalog.profile('task/$from');
    final active=_current.catalog.goals[p.goal]?.archived==false;
    final link=repeat&&active?p.goal:null;
    if(p.minutes!=null||link!=null)await editProfile('task/$to',Profile(minutes:p.minutes,goal:link));
  }

  Future<void> syncPlan(AppData before) async {
    if(_planning(_repo)==null)return;
    final d=_current;
    final sourcesChanged=before.tasks!=d.tasks||before.habits!=d.habits;
    if(sourcesChanged && (d.tasks.length<before.tasks.length||d.habits.length<before.habits.length)){
      await refreshCatalog();
    }
    final today=dateKey(_today);
    if(sourcesChanged || before.completions!=d.completions){
      final dates={if(sourcesChanged)today,...changedDays};
      for(final key in dates){
        await store.reconcile(key,(item){
          if(key!=today && item.key.startsWith('task/'))return item.outcome;
          return outcomeFor(d,key,item);
        });
      }
    }
  }
}

final planDayProvider=FutureProvider.autoDispose.family<PlanDay,String>((ref,key) async {
  ref.watch(appDataProvider.select((s)=>s.valueOrNull?.catalog));
  ref.watch(appDataProvider.select((s)=>s.valueOrNull?.completions));
  ref.watch(appDataProvider.select((s)=>s.valueOrNull?.tasks));
  ref.watch(appDataProvider.select((s)=>s.valueOrNull?.habits));
  final store=_planning(ref.watch(repositoryProvider));
  return store==null?const PlanDay():await store.readDay(key);
});

final dayPoolProvider=Provider<List<Work>>((ref){
  final d=ref.watch(planningQueryProvider).valueOrNull;
  return d==null?const []:workPool(d,ref.watch(todayProvider));
});

final freeTimeProvider=StateProvider<int>((ref){
  ref.watch(todayProvider);
  return 30;
});
final skippedWorkProvider=StateProvider<Set<String>>((ref){
  ref.watch(freeTimeProvider);
  ref.watch(todayProvider);
  return <String>{};
});
final nextWorkProvider=Provider.autoDispose<Work?>((ref){
  final p=ref.watch(planDayProvider(dateKey(ref.watch(todayProvider)))).valueOrNull;
  if(p==null)return null;
  return chooseNext(eligibleNow(ref.watch(dayPoolProvider),p),ref.watch(freeTimeProvider),ref.watch(skippedWorkProvider));
});

class WeekReport {
  WeekReport(this.summary,this.saved);
  final Fields summary;
  final List<Map<String,Object?>> saved;
  String get encoded=>jsonEncode(summary);
  String get hash=>sha256.convert(utf8.encode(encoded)).toString();
  bool get stale=>saved.isNotEmpty&&saved.first['evidence_hash']!=hash;
}

Future<WeekReport> _week(PlanningStore? store,AppData data,DateTime monday,DateTime today) async{
  final book=ScoreBook(data,today);
  final daily=<Fields>[];
  int total=0,earned=0,hits=0,coverage=0,raw=0,revised=0,removed=0,planned=0;
  bool partial=false;
  final end=addDays(monday,6).isAfter(today)?today:addDays(monday,6);
  final tracked=data.distractionCategories.where((c)=>c.autoTrack).expand((c)=>c.packageNames).toSet();
  for(var day=monday;!day.isAfter(end);day=addDays(day,1)){
    final k=dateKey(day);
    final p=await store?.readDay(k)??const PlanDay();
    total+=p.total;
    earned+=p.earned;
    partial=partial||p.uncertain;
    if(p.rev>0)planned++;
    if(p.rev>1)revised++;
    removed+=p.original.where((x)=>x.outcome.startsWith('removed')||!p.active.any((y)=>y.key==x.key)).length;
    final score=book.read(day);
    final evidence=data.recorded.containsKey(k)||score.contributions.isNotEmpty||score.penalties.isNotEmpty||
      data.completions.values.any((v)=>v.containsKey(k))||data.appUsageDailyTotals.any((t)=>t.dateKey==k);
    final units=(score.rawNetScore*1000000).round();
    if(evidence){
      coverage++;
      raw+=units;
      if(score.target>0&&score.rawNetScore>=score.target)hits++;
    }
    final observed=data.appUsageDailyTotals.where((t)=>t.dateKey==k && t.nativeStatsAvailable).map((t)=>t.packageName).toSet();
    daily.add({'day':k,'raw':evidence?units:null,'target':score.target,'rev':p.rev,
      'usage':observed.isEmpty?'unknown':observed.containsAll(tracked)?'reported':'partial',
      'outcomes':[for(final c in p.original)[c.key,c.minutes,c.outcome]],
      'score':evidence?sha256.convert(utf8.encode(ScoreBook.encode(score))).toString():null});
  }
  final engine=HabitEngine(today:today,versions:data.versions,settings:data.settings);
  var tally=Tally.zero;
  for(final h in data.habits){
    tally=tally+engine.tallyRange(h,data.recordsFor(h.id),monday,end);
  }
  final summary=<String,dynamic>{'v':1,'raw':raw,'coverage':coverage,'hits':hits,'targetDays':daily.where((r)=>r['raw']!=null&&r['target']>0).length,'total':total,'earned':earned,'partial':partial,
    'planned':planned,'revised':revised,'removed':removed,'days':daily,'expected':tally.expected,'achieved':tally.completed,
    'goals':await store?.goalsAt(dateKey(end))??{},'previous':await store?.goalsAt(dateKey(addDays(monday,-1)))??{}};
  return WeekReport(summary,await store?.reviews(dateKey(monday))??[]);
}

final weekProvider=FutureProvider.autoDispose.family<WeekReport,DateTime>((ref,day) async {
  final today=ref.watch(todayProvider);
  final store=_planning(ref.watch(repositoryProvider));
  final d=ref.watch(appDataProvider).valueOrNull;
  if(d==null)throw StateError('Loading your data');
  return _week(store,d,mondayOf(day),today);
});
