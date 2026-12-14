import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/ids.dart';
import '../../domain/logic/planning_engine.dart';
import '../../domain/logic/execution.dart';
import '../../domain/models/planning.dart';
import '../../state/app_data.dart';
import '../../state/app_state.dart';

import '../../state/app_settings.dart';
import 'journey.dart';
import '../dashboard/day_actions.dart';
import '../../domain/models/models.dart' show TaskType;
part 'daily_plan.dart';
part 'agenda.dart';
part 'review.dart';

Widget _panel(List<Widget> children)=>Card(
  color:AppColors.surfaceRaised,margin:const EdgeInsets.symmetric(vertical:6),
  child:Padding(padding:const EdgeInsets.all(16),child:Column(
    crossAxisAlignment:CrossAxisAlignment.stretch,children:children)),
);
Widget _title(String s)=>Padding(padding:const EdgeInsets.symmetric(vertical:6),
  child:Text(s,style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)));
void _notice(BuildContext c,Object e){
  if(c.mounted)ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text('$e')));
}
String _path(String key,DateTime date)=>key.startsWith('habit/')
    ? AppRoutes.habitDetail(key.substring(6),date:date)
    : AppRoutes.taskDetail(key.substring(5));
String _label(AppData d,String key)=>key.startsWith('habit/')
    ? d.habitById(key.substring(6))?.title??'Removed habit'
    : d.taskById(key.substring(5))?.title??'Removed task';

/// Kept by the form even if the field scrolls out of a lazy ListView.
class ProfileDraft {
  final minutes=TextEditingController();
  String? goal;
  Profile? initial;
  void load(Profile p){
    if(initial!=null)return;
    initial=p;
    goal=p.goal;
    minutes.text=p.minutes?.toString()??'';
  }
  bool get valid=>minutes.text.trim().isEmpty||validMinutes(int.tryParse(minutes.text.trim()));
  Profile? get change{
    final value=int.tryParse(minutes.text.trim());
    if(initial?.minutes==value && initial?.goal==goal)return null;
    return Profile(minutes:value,goal:goal,version:initial?.version??0);
  }
}

class PlanningFields extends StatefulWidget {
  const PlanningFields(this.draft,this.catalog,{super.key,this.showTime=true});
  final ProfileDraft draft;
  final Catalog catalog;
  final bool showTime;
  @override State<PlanningFields> createState()=>_PlanningFieldsState();
}
class _PlanningFieldsState extends State<PlanningFields>{
  @override Widget build(BuildContext context){
    final draft=widget.draft;
    return _panel([
      _title('Planning'),
      if(widget.showTime)...[
        TextField(controller:draft.minutes,keyboardType:TextInputType.number,
          decoration:const InputDecoration(labelText:'Estimated minutes',hintText:'Optional · 1–1440')),
        Wrap(spacing:6,children:[for(final m in [15,30,45,60])
          ActionChip(label:Text('$m min'),onPressed:()=>draft.minutes.text='$m')]),
      ],
      DropdownButtonFormField<String>(
        key:ValueKey(draft.goal),isExpanded:true,value:draft.goal??'',
        decoration:const InputDecoration(labelText:'Linked goal'),
        items:[
          const DropdownMenuItem(value:'',child:Text('No goal')),
          for(final g in widget.catalog.goals.values)if(!g.archived||g.id==draft.goal)
            DropdownMenuItem(value:g.id,child:Text(g.archived?'${g.title} · Archived':g.title,overflow:TextOverflow.ellipsis)),
        ],onChanged:(v)=>setState(()=>draft.goal=v==''?null:v)),
      Align(alignment:Alignment.centerLeft,child:TextButton(onPressed:()=>context.push('/goals'),child:const Text('Manage goals'))),
    ]);
  }
}

class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key,this.id});
  final String? id;
  Future<void> save(BuildContext c,WidgetRef ref,Goal g)async{
    try{await ref.read(appDataProvider.notifier).saveGoal(g);}catch(e){_notice(c,e);}
  }

  Future<void> edit(BuildContext c,WidgetRef ref,{Goal? goal, bool step=false,Milestone? existing})async{
    var text=step?existing?.label??'':goal?.title??'';
    var weight=(existing?.weight??1).toString();
    var due=goal?.due;
    final ok=await showDialog<bool>(context:c,builder:(ctx)=>StatefulBuilder(builder:(ctx,update){
      final n=int.tryParse(weight)??0;
      return AlertDialog(title:Text(step?'Milestone':goal==null?'New goal':'Edit goal'),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          TextFormField(initialValue:text,autofocus:true,decoration:const InputDecoration(labelText:'Title'),onChanged:(s)=>update(()=>text=s)),
          if(step)TextFormField(initialValue:weight,decoration:const InputDecoration(labelText:'Weight (1–100)'),
             keyboardType:TextInputType.number,onChanged:(s)=>update(()=>weight=s))
          else ListTile(contentPadding:EdgeInsets.zero,title:Text(due??'Set target date'),
            onTap:()async{
              final picked=await showDatePicker(context:ctx,firstDate:DateTime(1900),lastDate:DateTime(2200),
                initialDate:DateTime.tryParse(due??'')??DateTime.now());
              if(picked!=null && ctx.mounted)update(()=>due=dateKey(picked));
            },trailing:due==null?null:IconButton(icon:const Icon(Icons.clear),onPressed:()=>update(()=>due=null))),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),
          FilledButton(onPressed:text.trim().isEmpty||n<1||n>100?null:()=>Navigator.pop(ctx,true),child:const Text('Save')),
        ]);
    }));
    if(ok!=true||!c.mounted)return;
    if(step && goal!=null){
      final value=Milestone(existing?.id??newId(),text.trim(),int.parse(weight),existing?.completed);
      await save(c,ref,goal.edit(milestones:[for(final s in goal.steps) s.id==value.id?value:s,if(existing==null)value]));
    }else{
      await save(c,ref,Goal(goal?.id??newId(),text.trim(),goal?.steps??[],due:due,version:goal?.version??0,archived:goal?.archived??false));
    }
  }

  @override Widget build(BuildContext context,WidgetRef ref){
    final d=ref.watch(planningQueryProvider).valueOrNull;
    final g=d?.catalog.goals[id];
    final style=Journey.from(d?.settings??const {});
    final pinned=g!=null&&d?.settings[AppSettingKeys.featuredGoal]==g.id;
    final today=ref.watch(todayProvider);
    return Scaffold(appBar:AppBar(title:Text(id==null?'Goals':style.map),actions:[
      if(g!=null)IconButton(tooltip:'Edit goal',icon:const Icon(Icons.edit_outlined),onPressed:()=>edit(context,ref,goal:g)),
    ]),body:d==null?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(16),children:[
      if(id==null)...[
        FilledButton.icon(icon:const Icon(Icons.add),label:const Text('New goal'),onPressed:()=>edit(context,ref)),
        if(d.catalog.goals.isEmpty)const Padding(padding:EdgeInsets.all(18),child:Text('Add a goal, define its milestones, then link work from a task or habit editor.')),
        for(final goal in d.catalog.goals.values)
          _panel([ListTile(contentPadding:EdgeInsets.zero,title:Text(goal.title),subtitle:Text(_goalStatus(goal)),
            trailing:const Icon(Icons.chevron_right),onTap:()=>context.push('/goals/${goal.id}')),
            LinearProgressIndicator(value:goal.progress??0,color:AppColors.gold)]),
      ]else if(g==null)const Text('Goal unavailable')else ...[
        JourneyCard(g,style,details:true),
        if(!g.archived)TextButton.icon(icon:Icon(pinned?Icons.push_pin:Icons.push_pin_outlined),
          label:Text(pinned?'Unpin from Today':'Pin to Today'),onPressed:()async{
            try{await ref.read(appDataProvider.notifier).saveSetting(AppSettingKeys.featuredGoal,pinned?'':g.id);}
            catch(e){if(context.mounted)_notice(context,e);}
          }),
        _panel([Text(_goalStatus(g)),const SizedBox(height:10),
          LinearProgressIndicator(value:g.progress??0,color:AppColors.gold),
          TextButton(onPressed:()=>save(context,ref,g.edit(archive:!g.archived)),child:Text(g.archived?'Restore goal':'Archive goal'))]),
        _title('Milestones'),
        const Text('Confirm outcomes here. Linked work earns its usual points only once.'),
        for(final (pos,s) in g.steps.indexed)CheckboxListTile(contentPadding:EdgeInsets.zero,title:Text(s.label),
          subtitle:Text('${style.step} ${pos+1} · Weight ${s.weight} · ${s.completed!=null?"Complete":"Pending"}'),
          value:s.completed!=null,onChanged:g.archived?null:(done)=>save(context,ref,g.edit(milestones:[
            for(final m in g.steps) if(m.id==s.id)Milestone(s.id,s.label,s.weight,done==true?DateTime.now().toUtc().toIso8601String():null)else m])),
          secondary:PopupMenuButton<String>(enabled:!g.archived,tooltip:'Milestone options',
            itemBuilder:(c)=>[
              const PopupMenuItem(value:'edit',child:Text('Edit milestone')),
              if(g.steps.first!=s)const PopupMenuItem(value:'up',child:Text('Move up')),
              const PopupMenuItem(value:'remove',child:Text('Remove milestone')),
            ],onSelected:(action)async{
              if(action=='edit'){await edit(context,ref,goal:g,step:true,existing:s);return;}
              final list=[...g.steps];
              if(action=='up'){
                final pos=list.indexOf(s);
                list.insert(pos-1,list.removeAt(pos));
              }else{
                final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(
                  title:const Text('Remove milestone?'),content:Text(s.label),actions:[
                    TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Cancel')),
                    TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Remove')),
                  ]));
                if(ok!=true||!context.mounted)return;
                list.remove(s);
              }
              await save(context,ref,g.edit(milestones:list));
            })),
        if(!g.archived)OutlinedButton(onPressed:()=>edit(context,ref,goal:g,step:true),child:const Text('Add milestone')),
        _title('Linked work'),
        if(!d.catalog.profiles.values.any((p)=>p.goal==g.id))const Text('Choose this goal in a task or habit editor.'),
        for(final e in d.catalog.profiles.entries)if(e.value.goal==g.id)
          ListTile(title:Text(_label(d,e.key)),subtitle:Text(e.key.split('/').first),
            trailing:const Icon(Icons.chevron_right),onTap:()=>context.push(_path(e.key,today))),
      ],
    ]));
  }

  String _goalStatus(Goal g)=>[
    if(g.archived)'Archived',
    if(g.progress==null)'Add your first milestone' else '${(100*g.progress!).round()}% · ${g.steps.where((m)=>m.completed!=null).length}/${g.steps.length} complete',
    if(g.due!=null)'Due ${g.due}',
  ].join(' · ');
}
