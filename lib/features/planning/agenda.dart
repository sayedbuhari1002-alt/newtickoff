part of 'planning_screens.dart';

/// Render the accepted revision. Never infer clock times from a deadline.
class Agenda extends ConsumerWidget {
  const Agenda(this.day,this.plan,this.data,{super.key,this.history=false});
  final DateTime day;
  final PlanDay plan;
  final AppData data;
  final bool history;

  @override Widget build(BuildContext context,WidgetRef ref){
    final style=Journey.from(data.settings);
    final today=isSameDay(day,ref.watch(todayProvider));
    final goal=featured(data.catalog,data.settings);
    final timed=plan.active.where((i)=>i.startMinute!=null).toList()
      ..sort((a,b)=>a.startMinute!.compareTo(b.startMinute!));
    final anytime=plan.active.where((i)=>i.startMinute==null);
    final ordered=[...timed,...anytime];
    final remaining=ordered.where((i)=>i.outcome=='open').fold<int>(0,(n,i)=>n+i.minutes);
    final open=ordered.where((i)=>i.outcome=='open').firstOrNull;
    final active=activeRun(data);
    final selected=ordered.where((i)=>i.key==active?.key).firstOrNull??open;
    if(!today&&plan.rev==0)return const SizedBox.shrink();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(!history&&goal!=null&&today)JourneyCard(goal,style),
      Row(children:[
        Expanded(child:Text('Schedule',style:style.heading(21))),
        if(plan.rev>0)Text(today?'$remaining min left':'Revision ${plan.rev}',style:TextStyle(color:AppColors.primaryAccent,fontWeight:FontWeight.w700)),
        if(!history&&goal==null&&today)TextButton.icon(icon:const Icon(Icons.flag_outlined,size:18),onPressed:()=>context.push('/goals'),label:const Text('Goals')),
      ]),
      if(timed.isEmpty&&plan.rev==0)Text('Choose your work and add optional start times.',style:TextStyle(color:AppColors.textSecondary)),
      if(ordered.isEmpty&&plan.rev>0)const Text('No work in this revision.'),
      for(final item in ordered)...[
        if(item==anytime.firstOrNull)Padding(padding:const EdgeInsets.only(top:12,bottom:4),child:Text('Anytime',style:style.heading(17))),
        _Block(day,item,data,style,highlight:today&&item==selected&&!item.met,
          actionable:today&&!history,last:item==ordered.last||item==timed.lastOrNull),
      ],
      if(!history&&today)Padding(padding:const EdgeInsets.only(top:10),child:Material(
        color:AppColors.surface,borderRadius:BorderRadius.circular(14),
        child:ListTile(dense:true,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14)),
          leading:Icon(plan.rev==0?Icons.calendar_today_outlined:Icons.refresh_rounded,color:AppColors.primaryAccent),
          title:Text(plan.rev==0?'Plan today':'Replan today',style:const TextStyle(fontWeight:FontWeight.w700)),
          trailing:const Icon(Icons.chevron_right),
          onTap:()=>context.push('/plan/${dateKey(day)}')))),
      if(history)const Divider(height:26),
    ]);
  }
}

class _Block extends ConsumerWidget {
  const _Block(this.day,this.item,this.data,this.style,{required this.highlight,required this.actionable,required this.last});
  final DateTime day;
  final Commitment item;
  final AppData data;
  final Journey style;
  final bool highlight,actionable,last;

  @override Widget build(BuildContext context,WidgetRef ref){
    final habit=item.key.startsWith('habit/');
    final id=item.key.split('/').last;
    final h=habit?data.habitById(id):null;
    final t=habit?null:data.taskById(id);
    final exists=h!=null||t!=null;
    final active=activeRun(data);
    final canStart=actionable&&exists&&item.outcome=='open'&&t?.isPaused!=true;
    final title=_label(data,item.key);
    final time=item.startMinute;
    final color=highlight||item.met?AppColors.primaryAccent:AppColors.textSecondary;
    final caption=[if(time!=null)'Until ${clockLabel(time+item.minutes)}','${item.minutes} min',
      habit?style.habit:style.task,if(item.met)'Complete' else if(!exists)'Removed' else if(item.outcome=='unknown')'Review changes',
      if(active?.key==item.key)'Timer open'].join(' · ');
    void open()=>context.push(_path(item.key,day));
    return IntrinsicHeight(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(time!=null)...[
        SizedBox(width:53,child:Padding(padding:const EdgeInsets.only(top:14),child:Text(clockLabel(time),
          style:TextStyle(color:color,fontSize:13,fontWeight:highlight?FontWeight.bold:FontWeight.normal)))),
        SizedBox(width:14,child:Stack(alignment:Alignment.topCenter,children:[
          if(!last)Positioned(top:20,bottom:0,child:Container(width:2,color:AppColors.border)),
          Positioned(top:17,child:Container(width:11,height:11,decoration:BoxDecoration(shape:BoxShape.circle,
            color:highlight||item.met?color:AppColors.background,border:Border.all(color:color,width:1.5)))),
        ])),
        const SizedBox(width:8),
      ],
      Expanded(child:Padding(padding:const EdgeInsets.symmetric(vertical:3),child:Material(
        color:highlight?AppColors.accentDim:Colors.transparent,
        borderRadius:BorderRadius.circular(style.art==3?6:14),clipBehavior:Clip.antiAlias,
        child:InkWell(onTap:exists?open:null,child:Padding(padding:const EdgeInsets.fromLTRB(11,9,3,9),
          child:Row(children:[
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(title,maxLines:2,overflow:TextOverflow.ellipsis,style:TextStyle(fontWeight:FontWeight.w700,
                color:item.met?AppColors.textSecondary:AppColors.textPrimary,
                decoration:item.met?TextDecoration.lineThrough:null)),
              const SizedBox(height:4),
              Text(caption,style:TextStyle(fontSize:12,color:highlight?AppColors.primaryAccent:AppColors.textSecondary)),
            ])),
            if(canStart&&highlight)IconButton.filled(tooltip:active==null?'Focus on $title':'Open current timer',
              onPressed:()=>context.push(active!=null?'/focus':Uri(path:'/focus',queryParameters:{'key':item.key,'minutes':'${item.minutes}'}).toString()),
              icon:Icon(active==null?Icons.play_arrow_rounded:Icons.timer_outlined))
            else if(item.met)Icon(Icons.check_circle,color:AppColors.primaryAccent)
            else if(canStart)IconButton(tooltip:'Update $title',icon:const Icon(Icons.radio_button_unchecked),onPressed:()async{
              if(h!=null){await tapDay(context,ref,h,day);return;}
              if(t==null||t.taskType!=TaskType.standard||t.subtasks.isNotEmpty){open();return;}
              try{await ref.read(appDataProvider.notifier).setTaskCompleted(id,true);}
              catch(e){if(context.mounted)_notice(context,e);}
            }),
          ])))))),
    ]));
  }
}
