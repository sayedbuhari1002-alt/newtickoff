part of 'planning_screens.dart';

Future<int?> _minutes(BuildContext c,String title,int? value) async {
  String text=value?.toString()??'';
  return showDialog<int>(context:c,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(
    title:Text(title),content:TextFormField(autofocus:true,initialValue:text,
      keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Minutes · 1–1440'),
      onChanged:(s)=>update(()=>text=s)),
    actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
      FilledButton(onPressed:validMinutes(int.tryParse(text))?()=>Navigator.pop(ctx,int.parse(text)):null,child:const Text('Apply')),
    ])));
}

class PlanCard extends ConsumerWidget {
  const PlanCard(this.day,{super.key});
  final DateTime day;
  @override Widget build(BuildContext context,WidgetRef ref){
    final plan=ref.watch(planDayProvider(dateKey(day))).valueOrNull;
    final today=isSameDay(ref.watch(todayProvider),day);
    if(!today && (plan?.rev??0)==0)return const SizedBox.shrink();
    return _panel([ListTile(contentPadding:EdgeInsets.zero,
      leading:const Icon(Icons.event_note_outlined),trailing:const Icon(Icons.chevron_right),
      title:Text(today?'Plan today':'Daily plan'),
      subtitle:Text(plan==null||plan.rev==0?'Choose a time budget':plan.summary),
      onTap:()=>context.push('/plan/${dateKey(day)}'))]);
  }
}

class NextCard extends ConsumerWidget {
  const NextCard({super.key});
  @override Widget build(BuildContext context,WidgetRef ref){
    final day=ref.watch(todayProvider);
    final minutes=ref.watch(freeTimeProvider);
    final skips=ref.watch(skippedWorkProvider);
    final next=ref.watch(nextWorkProvider);
    final plan=ref.watch(planDayProvider(dateKey(day))).valueOrNull;
    if(plan==null)return const SizedBox.shrink();
    final pool=ref.watch(dayPoolProvider);
    final choices=eligibleNow(pool,plan);
    final durations=choices.where((w)=>w.minutes!=null&&!skips.contains(w.key)).map((w)=>w.minutes!).toList()..sort();
    final urgent=pool.where((w)=>w.band<2 && !choices.any((e)=>e.key==w.key && e.minutes!=null && e.minutes!<=minutes)).toList();
    return _panel([
      Row(children:[
        Expanded(child:_title('Do next')),
        TextButton(onPressed:()async{
          final m=await _minutes(context,'Free now',minutes);
          if(m!=null && context.mounted)ref.read(freeTimeProvider.notifier).state=m;
        },child:Text('$minutes min free')),
      ]),
      if(urgent.isNotEmpty)Text('Deadline needs attention · ${urgent.first.title}',style:TextStyle(color:AppColors.gold)),
      if(next!=null)ListTile(contentPadding:EdgeInsets.zero,title:Text(next.title),subtitle:Text(next.reason),
        trailing:const Icon(Icons.chevron_right),onTap:()=>context.push(_path(next.key,day)))
      else Text(durations.isNotEmpty?'Next item needs ${durations.first} min.':
        choices.any((w)=>w.minutes==null)?'Add estimates to find a match.':'No more matching work.'),
      Wrap(alignment:WrapAlignment.end,children:[
        if(next!=null)TextButton(onPressed:()=>ref.read(skippedWorkProvider.notifier).state={...skips,next.key},child:const Text('Skip for now')),
        if(skips.isNotEmpty)TextButton(onPressed:()=>ref.read(skippedWorkProvider.notifier).state={},child:const Text('Reset skips')),
      ]),
    ]);
  }
}

class PlanScreen extends ConsumerWidget {
  const PlanScreen(this.day,{super.key,this.invite=const []});
  final DateTime day;
  final List<String> invite;
  @override Widget build(BuildContext context,WidgetRef ref){
    final today=ref.watch(todayProvider);
    final data=ref.watch(appDataProvider).valueOrNull;
    final query=ref.watch(planDayProvider(dateKey(day)));
    final style=Journey.from(data?.settings??const {});
    return Scaffold(appBar:AppBar(title:Text(isSameDay(day,today)?style.plan:dateKey(day),style:style.heading(20)),actions:[
      IconButton(tooltip:'Goals',onPressed:()=>context.push('/goals'),icon:const Icon(Icons.flag_outlined)),
      IconButton(tooltip:style.review,onPressed:()=>context.push('/review/${dateKey(mondayOf(day))}'),icon:const Icon(Icons.date_range)),
    ]),body:data==null?const Center(child:CircularProgressIndicator()):query.when(
      error:(e,_)=>Center(child:Text('$e')),loading:()=>const Center(child:CircularProgressIndicator()),
      data:(p)=>isSameDay(day,today)?_Draft(day,data,p,invite,key:ValueKey('${dateKey(day)}-${p.rev}')):
        ListView(padding:const EdgeInsets.all(16),children:[
          _title(p.summary),
          Agenda(day,p,data,history:true),
          if(p.original.isNotEmpty)_title('Original plan'),
          for(final item in p.original)ListTile(title:Text(_label(data,item.key)),
            subtitle:Text('${item.minutes} min · ${item.met?"Completed":item.outcome=="open"?"Unfinished":item.outcome}')),
        ])));
  }
}

class _Draft extends ConsumerStatefulWidget {
  const _Draft(this.day,this.data,this.plan,this.invite,{super.key});
  final DateTime day;
  final AppData data;
  final PlanDay plan;
  final List<String> invite;
  @override ConsumerState<_Draft> createState()=>_DraftState();
}
class _DraftState extends ConsumerState<_Draft>{
  late AppData snapshot;
  late List<Work> pool;
  late List<Work> chosen;
  final times=<String,int>{};
  Map<String,int> get starts=>{for(final w in chosen)if(times[w.key]!=null)w.key:times[w.key]!};
  Future<void> chooseStart(Work w)async{
    final v=times[w.key];
    final picked=await showTimePicker(context:context,helpText:'Start · ${w.title}',
      initialTime:v==null?TimeOfDay.now():TimeOfDay(hour:v~/60,minute:v%60));
    if(mounted&&picked!=null)setState(()=>times[w.key]=picked.hour*60+picked.minute);
  }
  final capacity=TextEditingController(),reserve=TextEditingController();
  bool busy=false;
  int get cap=>int.tryParse(capacity.text)??0;
  int get hold=>int.tryParse(reserve.text)??-1;
  bool get valid=>validMinutes(cap)&&hold>=0&&hold<=cap;
  @override void initState(){
    super.initState();
    refresh();
  }
  void refresh(){
    snapshot=widget.data;
    final p=widget.plan;
    times..clear()..addEntries([for(final c in p.active)if(c.startMinute!=null)MapEntry(c.key,c.startMinute!) ]);
    capacity.text=p.capacity.toString();
    reserve.text=p.reserve.toString();
    pool=workPool(snapshot,widget.day);
    final sources={for(final w in pool)w.key:w};
    chosen=p.rev==0?draftPlan(pool,cap,hold):[
      for(final i in p.active)if(sources.containsKey(i.key)&&!i.met)sources[i.key]!.withMinutes(i.minutes)
    ];
    for(final w in pool.where((v)=>widget.invite.contains(v.key))){
      if(!chosen.any((x)=>x.key==w.key))chosen.add(w);
    }
  }
  @override void dispose(){capacity.dispose();reserve.dispose();super.dispose();}
  Future<void> replan()async{
    final remaining=await _minutes(context,'Minutes still available',cap);
    if(remaining==null||!mounted)return;
    final buffer=remaining~/10;
    final available={for(final w in chosen)w.key:w};
    final learned=history(snapshot);
    final candidates=<Work>[];
    for(final w in pool){
      final prior=available[w.key];
      if(w.invitedOnly&&prior==null)continue;
      final minutes=prior?.minutes??w.minutes;
      final suggested=minutes==null||prior!=null?null:suggestedMinutes(learned,groupFor(snapshot,w.key),minutes);
      candidates.add(Work(w.key,w.title,suggested??minutes,w.band,w.priority,w.finish,deadline:w.deadline,linked:w.linked,stamp:w.stamp));
    }
    final proposal=draftPlan(candidates,remaining,buffer);
    final now=TimeOfDay.now();
    final expired={for(final w in proposal)if((times[w.key]??1440)<now.hour*60+now.minute)w.key};
    final outside=candidates.where((w)=>!proposal.any((x)=>x.key==w.key));
    final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
      title:const Text('Review remaining day'),
      content:SingleChildScrollView(child:Text([
        '$remaining min available · $buffer reserved',
        'Keeps current estimates and uses learned estimates for new work where available.',
        for(final w in proposal)'${w.title} · ${w.minutes} min',
        if(expired.isNotEmpty)'Past start times will move to Anytime.',
        'Outside this draft',
        for(final w in outside)w.title,
        'Source dates and your original plan stay unchanged.',
      ].join('\n'))),
      actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Use draft'))]));
    if(ok==true&&mounted)setState((){
      capacity.text='$remaining';reserve.text='$buffer';chosen=proposal;times.removeWhere((k,_)=>expired.contains(k));
    });
  }

  Future<void> save()async{
    setState(()=>busy=true);
    try{
      await ref.read(appDataProvider.notifier).savePlan(widget.day,snapshot,widget.plan.rev,cap,hold,List.of(chosen),newId(),starts:starts);
      if(mounted){
        _notice(context,'Plan saved');
        if(context.canPop())context.pop();
      }
    }catch(e){if(mounted)_notice(context,e);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> estimate(Work work,{bool add=false}) async{
    final learned=suggestedMinutes(history(snapshot),groupFor(snapshot,work.key),work.minutes??0);
    final value=await _minutes(context,learned==null?'Today’s estimate':'Suggested $learned min · previous ${work.minutes}',learned??work.minutes);
    if(value==null||!mounted)return;
    setState((){
      final updated=work.withMinutes(value);
      pool=[for(final w in pool)w.key==work.key?updated:w];
      chosen=[for(final w in chosen)w.key==work.key?updated:w,if(add)updated];
    });
  }
  Widget extra(Work w)=>ListTile(contentPadding:EdgeInsets.zero,
    title:Text(w.title),subtitle:Text(w.reason),
    onTap:()=>estimate(w),trailing:IconButton(tooltip:'Add to draft',icon:const Icon(Icons.add_circle_outline),
      onPressed:(){if(w.minutes==null){estimate(w,add:true);}else{setState(()=>chosen.add(w));}}));
  @override Widget build(BuildContext context){
    final plan=widget.plan;
    final used=chosen.fold<int>(0,(n,w)=>n+(w.minutes??0));
    final remaining=cap-hold-used;
    final stale=!identical(snapshot,widget.data);
    final rest=pool.where((w)=>!chosen.any((x)=>x.key==w.key)).toList();
    final conflicts=snapshot.tasks.where((t)=>!t.isPaused&&!t.isCompleted&&t.scheduledDate!=null&&t.dueAt!=null&&
        dateOnly(t.scheduledDate!).isAfter(widget.day)&&!dateOnly(t.dueAt!).isAfter(widget.day));
    final problem=blockProblem(chosen,starts);
    final canSave=problem==null&&chosen.every((w)=>validMinutes(w.minutes)) && valid && remaining>=0 && !busy && !stale && (chosen.isNotEmpty||plan.rev>0);
    return ListView(padding:const EdgeInsets.fromLTRB(16,4,16,50),children:[
      if(plan.rev>0)Agenda(widget.day,plan,snapshot,history:true),
      if(plan.rev>0||pool.any((w)=>!w.invitedOnly && w.minutes!=null))const NextCard(),
      if(plan.rev>0)...[
        _panel([_title('Original plan'),Text(plan.summary),
          for(final c in plan.original)ListTile(contentPadding:EdgeInsets.zero,dense:true,title:Text(_label(snapshot,c.key)),
            subtitle:Text('${c.startMinute==null?"":clockLabel(c.startMinute!)+" · "}${c.minutes} min · ${c.met?"Completed":c.outcome=="open"?"Pending":c.outcome}'),
            onTap:c.outcome.startsWith('removed')?null:()=>context.push(_path(c.key,widget.day))),
          const Text('Revisions change remaining work only. Your first plan stays in the review.'),
        ]),
      ],
      _panel([
        _title(plan.rev==0?'Time budget':'Revise remaining work'),
        const Text('Enter available minutes after other commitments. Reserve time for interruptions.'),
        const SizedBox(height:12),
        Row(children:[
          Expanded(child:TextField(controller:capacity,keyboardType:TextInputType.number,
            decoration:const InputDecoration(labelText:'Available'),onChanged:(_)=>setState((){}))),
          const SizedBox(width:12),
          Expanded(child:TextField(controller:reserve,keyboardType:TextInputType.number,
            decoration:const InputDecoration(labelText:'Reserve'),onChanged:(_)=>setState((){}))),
        ]),
        const SizedBox(height:12),
        Text(!valid?'Use 1–1440 minutes and a reserve within your budget.':remaining<0?
          'Over budget by ${-remaining} min':'$used min planned · $remaining min free',style:TextStyle(color:AppColors.gold)),
        const SizedBox(height:8),
        LinearProgressIndicator(color:AppColors.gold,value:!valid||cap<=hold?0:(used/(cap-hold)).clamp(0,1).toDouble()),
        Wrap(alignment:WrapAlignment.spaceBetween,children:[
          TextButton(onPressed:valid?()=>setState(()=>chosen=draftPlan(pool,cap,hold)):null,child:const Text('Regenerate')),
          TextButton(onPressed:()=>setState(refresh),child:const Text('Reset draft')),
        ]),
        if(stale)const Text('Your data changed. Reset the draft before saving.'),
      ]),
      OutlinedButton.icon(onPressed:stale||busy?null:replan,icon:const Icon(Icons.auto_awesome),label:const Text('Replan remaining day')),
      for(final t in conflicts)ListTile(title:Text(t.title),subtitle:const Text('Planned after its deadline. Review dates.'),
        onTap:()=>context.push(AppRoutes.taskEdit(t.id))),
      if(rest.any((w)=>w.band<2))Text('Due or overdue outside this draft · ${rest.where((w)=>w.band<2).length}',style:TextStyle(color:AppColors.gold)),
      _title('Draft · ${chosen.length}'),
      if(chosen.isEmpty)const Text('Add an item below or change the budget and regenerate.'),
      if(chosen.isNotEmpty)const Text('Tap a title to edit minutes. Start times are optional and use local time.'),
      for(final (i,w) in chosen.indexed)...[
      ListTile(contentPadding:EdgeInsets.zero,title:Text(w.title),subtitle:Text(w.reason),
        onTap:()=>estimate(w),trailing:Row(mainAxisSize:MainAxisSize.min,children:[
          IconButton(tooltip:'Move up',onPressed:i==0?null:()=>setState(()=>chosen.insert(i-1,chosen.removeAt(i))),icon:const Icon(Icons.arrow_upward)),
          IconButton(tooltip:'Remove from draft',onPressed:()=>setState(()=>chosen.removeAt(i)),icon:const Icon(Icons.remove_circle_outline)),
        ])),
      Wrap(crossAxisAlignment:WrapCrossAlignment.center,children:[
        ActionChip(avatar:const Icon(Icons.schedule,size:17),
          label:Text(times[w.key]==null?'Set start time':'${clockLabel(times[w.key]!)} – ${clockLabel(times[w.key]!+(w.minutes??0))}'),
          onPressed:()=>chooseStart(w)),
        if(times[w.key]!=null)TextButton(onPressed:()=>setState(()=>times.remove(w.key)),child:const Text('Anytime')),
      ]),
      const Divider(),
      ],
      if(problem!=null)Text(problem,style:TextStyle(color:AppColors.danger)),
      FilledButton(onPressed:canSave?save:null,child:Text(plan.rev==0?'Accept plan':'Save revised plan')),
      if(rest.isNotEmpty)...[
        _title('Outside this draft'),
        const Text('Tap an item to adjust today’s estimate. Use + to include it.'),
        for(final w in rest.where((w)=>!w.invitedOnly))extra(w),
        if(rest.any((w)=>w.invitedOnly))ExpansionTile(title:const Text('Other tasks'),children:[for(final w in rest.where((w)=>w.invitedOnly))extra(w)]),
      ],
      if(pool.isEmpty)const Text('No eligible work. Create a task or a Build habit to plan your day.'),
      Wrap(children:[
        TextButton.icon(onPressed:()=>context.push(AppRoutes.taskNew),icon:const Icon(Icons.add),label:const Text('New task')),
        TextButton.icon(onPressed:()=>context.push(AppRoutes.habitNew),icon:const Icon(Icons.add),label:const Text('New habit')),
      ]),
    ]);
  }
}
