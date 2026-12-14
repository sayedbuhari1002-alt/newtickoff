part of 'planning_screens.dart';

class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen(this.day,{super.key});
  final DateTime day;
  @override ConsumerState<ReviewScreen> createState()=>_ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen>{
  late DateTime monday;
  @override void initState(){super.initState(); monday=mondayOf(widget.day);}
  @override Widget build(BuildContext context){
    final today=ref.watch(todayProvider);
    final report=ref.watch(weekProvider(monday));
    return Scaffold(appBar:AppBar(title:Text(Journey.from(ref.watch(planningQueryProvider).valueOrNull?.settings??const {}).review)),body:SafeArea(child:Column(children:[
      Row(children:[
        IconButton(tooltip:'Previous week',onPressed:()=>setState(()=>monday=addDays(monday,-7)),icon:const Icon(Icons.chevron_left)),
        Expanded(child:Text('${dateKey(monday)} – ${dateKey(addDays(monday,6))}',textAlign:TextAlign.center)),
        IconButton(tooltip:'Next week',onPressed:addDays(monday,7).isAfter(today)?null:()=>setState(()=>monday=addDays(monday,7)),icon:const Icon(Icons.chevron_right)),
      ]),
      Expanded(child:report.when(error:(e,_)=>Center(child:Text('$e')),loading:()=>const Center(child:CircularProgressIndicator()),
        data:(r)=>_ReviewBody(monday,today,r,key:ValueKey('${dateKey(monday)}-${r.saved.length}')))),
    ])));
  }
}

class _ReviewBody extends ConsumerStatefulWidget {
  const _ReviewBody(this.monday,this.today,this.report,{super.key});
  final DateTime monday,today;
  final WeekReport report;
  @override ConsumerState<_ReviewBody> createState()=>_ReviewBodyState();
}
class _ReviewBodyState extends ConsumerState<_ReviewBody>{
  late final TextEditingController reflection;
  bool saving=false;
  @override void initState(){
    super.initState();
    final rows=widget.report.saved;
    reflection=TextEditingController(text:rows.isEmpty?'':rows.first['reflection'] as String);
  }
  @override void dispose(){reflection.dispose();super.dispose();}
  String planRate(Fields m)=>m['total']==0?'No accepted plans':
    '${m["partial"]==true?"At least ":""}${(100*m["earned"]/m["total"]).round()}% · ${m["earned"]}/${m["total"]} planned min';
  String points(Fields m)=>m['coverage']==0?'No measured scores':
    '${(m["raw"]/1000000).toStringAsFixed(2)} raw points · ${m["hits"]}/${m["targetDays"]??m["coverage"]} days at target';
  String goalLine(Fields g,Fields? prior){
    final text=g['total']==0?'No milestones':'${(100*g["earned"]/g["total"]).round()}%';
    if(prior==null||prior['archived']==true||prior['total']==0)return text;
    if(jsonEncode(g['scope'])!=jsonEncode(prior['scope']))return '$text · milestones changed';
    return '${(100*prior["earned"]/prior["total"]).round()}% → $text';
  }
  Future<void> save()async{
    setState(()=>saving=true);
    try{
      await ref.read(appDataProvider.notifier).saveReview(widget.monday,widget.report,reflection.text,newId());
      if(mounted)_notice(context,'Weekly review saved');
    }catch(e){if(mounted)_notice(context,e);}
    finally{if(mounted)setState(()=>saving=false);}
  }
  @override Widget build(BuildContext context){
    final r=widget.report,m=r.summary;
    final days=m['days'] as List<Fields>;
    final closed=addDays(widget.monday,6).isBefore(widget.today);
    final goals=m['goals'] as Map, prior=m['previous'] as Map;
    final carry=<String>{for(final d in days)for(final row in d['outcomes'] as List)if(row[2]=='open')row[0] as String};
    final available=ref.watch(dayPoolProvider).where((w)=>carry.contains(w.key)).toList();
    final reported=days.where((d)=>d['usage']=='reported').length;
    return ListView(padding:const EdgeInsets.fromLTRB(16,0,16,44),children:[
      _panel([
        _title(closed?'Week in review':'In progress'),
        Text(planRate(m),style:TextStyle(fontSize:18,color:AppColors.gold,fontWeight:FontWeight.bold)),
        Text('${m["planned"]} planned days · ${m["revised"]} revised · ${m["removed"]} removed items'),
        const Divider(),
        Text(points(m)),
        Text('Score coverage · ${m["coverage"]} of ${days.length} days'),
        Text('Device usage reported on $reported of ${days.length} days. Missing data is unknown.'),
        if(m['expected']>0)Text('Habit units · ${m["achieved"].toStringAsFixed(1)} of ${m["expected"].toStringAsFixed(1)} expected'),
      ]),
      if(r.stale)const Text('Evidence has changed. Compare the previous snapshot below before saving a revision.'),
      if(goals.isNotEmpty)_panel([_title('Milestones'),
        for(final id in goals.keys)if(goals[id]['archived']!=true)
          Text('${goals[id]["title"]} · ${goalLine(goals[id] as Fields,prior[id] as Fields?)}'),
      ]),
      _title('Daily results'),
      for(final d in days)ListTile(contentPadding:EdgeInsets.zero,title:Text(d['day']),
        subtitle:Text(d['raw']==null?'No recorded score':'${(d["raw"]/1000000).toStringAsFixed(2)} raw · target ${d["target"]}'),
        trailing:d['rev']==0?null:const Icon(Icons.event_note_outlined),
        onTap:d['rev']==0?null:()=>context.push('/plan/${d["day"]}')),
      if(available.isNotEmpty)ExpansionTile(title:const Text('Bring unfinished work into today'),
        children:[for(final w in available)ListTile(title:Text(w.title),subtitle:Text(w.reason),
          trailing:const Icon(Icons.add),onTap:()=>context.push(Uri(path:'/plan/${dateKey(widget.today)}',queryParameters:{'invite':w.key}).toString()))]),
      if(r.saved.isNotEmpty)...[
        _title('Saved snapshots'),
        for(final row in r.saved)Builder(builder:(c){
          final old=jsonDecode(row['summary_json'] as String) as Fields;
          return ExpansionTile(title:Text('Revision ${row["rev"]} · ${planRate(old)}'),subtitle:Text(points(old)),
            children:[Padding(padding:const EdgeInsets.all(16),child:Text(row['reflection'] as String))]);
        }),
      ],
      if(closed)_panel([
        _title('Reflection'),
        TextField(controller:reflection,minLines:3,maxLines:10,
          decoration:const InputDecoration(hintText:'What helped? What got in the way? What will you change?')),
        const SizedBox(height:12),
        FilledButton(onPressed:saving?null:save,child:Text(r.saved.isEmpty?'Save review':'Save new revision')),
      ])else const Text('You can save a reflection after Sunday ends.'),
    ]);
  }
}
