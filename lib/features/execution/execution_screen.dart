import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/router/routes.dart';
import '../planning/journey.dart';
import '../../core/utils/date_utils.dart';
import '../../domain/logic/execution.dart';
import '../../domain/logic/planning_engine.dart';
import '../../domain/logic/week_rules.dart';
import '../../domain/models/models.dart' show TaskType;
import '../../state/app_data.dart';
import '../../state/app_state.dart';

String _title(AppData data,String key)=>key.startsWith('task/')?
 data.taskById(key.substring(5))?.title??'Removed task':
 data.habitById(key.split('/').last)?.title??'Removed habit';
String _clock(int ms){
  final d=Duration(milliseconds:ms);
  return [d.inHours,d.inMinutes%60,d.inSeconds%60].map((i)=>i.toString().padLeft(2,'0')).join(':');
}
String _focus(String key)=>Uri(path:'/focus',queryParameters:{'key':key}).toString();
void _message(BuildContext c,Object e){
  if(c.mounted)ScaffoldMessenger.of(c).showSnackBar(SnackBar(content:Text('$e')));
}
Widget _heading(String title)=>Padding(padding:const EdgeInsets.symmetric(vertical:12),
 child:Text(title,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w700)));

class FocusScreen extends ConsumerStatefulWidget{
  const FocusScreen(this.source,{super.key,this.minutes});
  final int? minutes;
  final String source;
  @override ConsumerState<FocusScreen> createState()=>_FocusState();
}
class _FocusState extends ConsumerState<FocusScreen>{
  bool adopted=false;
  final minutes=TextEditingController();
  late final Timer timer;
  int? limit;
  bool busy=false;
  @override void initState(){
    super.initState();
    timer=Timer.periodic(const Duration(seconds:1),(_){
      if(mounted&&ref.read(appDataProvider).valueOrNull?.settings[focusKey]?.isNotEmpty==true)setState((){});
    });
  }
  @override void dispose(){timer.cancel();minutes.dispose();super.dispose();}
  Future<void> execute(Future<void> Function() action,{bool leave=false})async{
    if(busy)return;
    setState(()=>busy=true);
    try{
      await action();
      if(mounted&&leave){
        if(context.canPop()){context.pop();}else{context.go('/execution');}
      }
    }catch(e){if(mounted)_message(context,e);}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override Widget build(BuildContext context){
    final d=ref.watch(appDataProvider).valueOrNull;
    if(d==null)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    final active=activeRun(d);
    final key=active?.key??widget.source;
    final task=key.startsWith('task/')?d.taskById(key.substring(5)):null;
    final writer=ref.read(appDataProvider.notifier);
    final now=DateTime.now().millisecondsSinceEpoch;
    if(limit==null){
      minutes.text=(validMinutes(widget.minutes)?widget.minutes!:(d.catalog.profile(key).minutes??25)).toString();
      limit=0;
    }
    final estimate=int.tryParse(minutes.text)??0;
    final suggestion=!adopted&&active==null && key.isNotEmpty?suggestedMinutes(history(d),groupFor(d,key),estimate):null;
    final elapsed=active?.elapsed(now)??0;
    return Scaffold(appBar:AppBar(title:Text(Journey.from(d.settings).focus)),body:ListView(padding:const EdgeInsets.all(20),children:[
      _heading(_title(d,key)),
      if(active==null)...[
        TextField(controller:minutes,keyboardType:TextInputType.number,onChanged:(_)=>setState(()=>adopted=false),
          decoration:const InputDecoration(labelText:'Estimated minutes',helperText:'1–1440 minutes')),
        if(suggestion!=null&&suggestion!=estimate)TextButton(onPressed:()=>setState((){adopted=true;minutes.text='$suggestion';}),
          child:Text('Use $suggestion min from similar work')),
        _heading('Timer'),
        Wrap(spacing:8,children:[for(final mode in [0,25,-1])ChoiceChip(
          label:Text(mode==0?'Stopwatch':mode==25?'25 min':'Countdown'),
          selected:limit==mode,onSelected:(_)=>setState(()=>limit=mode))]),
        const SizedBox(height:20),
        FilledButton(onPressed:busy||!validMinutes(estimate)||key.isEmpty?null:()=>execute(()=>writer.startFocus(key,estimate,limit==-1?estimate:limit!)),
          child:const Text('Start focus')),
      ]else...[
        if(widget.source.isNotEmpty&&widget.source!=key)const Text('Finish the existing timer before switching work.'),
        const SizedBox(height:30),
        Center(child:SizedBox.square(dimension:216,child:Stack(alignment:Alignment.center,children:[
          Positioned.fill(child:CircularProgressIndicator(
            value:(elapsed/(60000*(active.limit==0?active.estimate:active.limit))).clamp(0,1).toDouble(),
            backgroundColor:Theme.of(context).colorScheme.surfaceContainerHighest,strokeWidth:9)),
          Padding(padding:const EdgeInsets.all(18),child:FittedBox(fit:BoxFit.scaleDown,
            child:Text(_clock(active.limit==0?elapsed:active.limit*60000-elapsed),style:Theme.of(context).textTheme.displayMedium))),
        ]))),
        const SizedBox(height:18),
        Center(child:Text(active.ended(now)?'Time is up':active.started==null?'Paused':'In progress')),
        const SizedBox(height:24),
        Text('Estimate · ${active.estimate} min     Actual · ${_clock(elapsed)}'),
        if(!active.ended(now))OutlinedButton(onPressed:busy?null:()=>execute(()=>writer.controlFocus(active,active.started==null?'resume':'pause')),
          child:Text(active.started==null?'Resume':'Pause')),
        if(task!=null&&!task.isCompleted&&!task.isPaused&&task.taskType==TaskType.standard&&!d.isGroupTask(task)&&task.subtasks.isEmpty)
          FilledButton(onPressed:busy?null:()=>execute(()=>writer.controlFocus(active,'complete'),leave:true),child:const Text('Save and complete task')),
        FilledButton(onPressed:busy?null:()=>execute(()=>writer.controlFocus(active,'finish'),leave:true),child:const Text('Save as finished effort')),
        TextButton(onPressed:busy?null:()=>execute(()=>writer.controlFocus(active,'partial'),leave:true),child:const Text('Save partial session')),
        TextButton(onPressed:busy?null:()async{
          final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Discard this timer?'),actions:[
            TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Keep')),
            TextButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Discard'))]));
          if(ok==true&&mounted)await execute(()=>writer.controlFocus(active,'discard'),leave:true);
        },child:const Text('Discard')),
      ],
      const Text('Use finished effort for a full estimate comparison. Partial sessions only count towards focus time. Use the original item for habits, groups and detailed progress. Timers stop counting at the countdown limit without a background alarm.'),
    ]));
  }
}

class ExecutionScreen extends ConsumerWidget{
  const ExecutionScreen({super.key});
  @override Widget build(BuildContext context,WidgetRef ref){
    final d=ref.watch(appDataProvider).valueOrNull;
    if(d==null)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    final day=ref.watch(todayProvider);
    final sessions=history(d),pending=delays(d,day);
    final current=activeRun(d);
    final pool=ref.watch(dayPoolProvider);
    final report=ref.watch(weekProvider(mondayOf(day))).valueOrNull?.summary;
    final totals=[for(var i=0;i<7;i++)sessions.fold<int>(0,(n,r)=>n+r.during(addDays(day,-i)))];
    final samples=sessions.where((r)=>r.sample&&r.logged>=60000).take(20).toList();
    final actual=samples.fold<int>(0,(n,r)=>n+r.logged);
    final estimated=samples.fold<int>(0,(n,r)=>n+r.estimate);
    final change=estimated==0?0:((actual/(estimated*60000)-1)*100).round();
    return Scaffold(appBar:AppBar(title:const Text('Focus and insights'),actions:[
      IconButton(tooltip:'Weekly targets',onPressed:()=>context.push('/week-settings'),icon:const Icon(Icons.calendar_month)),
    ]),body:ListView(padding:const EdgeInsets.all(16),children:[
      if(current!=null)FilledButton(onPressed:()=>context.push('/focus'),child:Text('Open timer · ${_title(d,current.key)}')),
      _heading('Saved focus time'),
      Text(_clock(totals.first),style:Theme.of(context).textTheme.headlineLarge),
      Text('Today · ${_clock(totals.reduce((a,b)=>a+b))} over 7 days'),
      _heading('Patterns'),
      if(samples.isEmpty)const Text('Save a finished effort of at least one minute to compare your estimates.')
      else Text('Last ${samples.length} finished efforts · ${(actual/60000).round()} min actual vs $estimated min estimated. ${change==0?"On estimate":"${change.abs()}% ${change>0?"longer":"shorter"} than planned."}'),
      if(report!=null&&report['total']>0)Text('This week · ${(100*report["earned"]/report["total"]).round()}% of the original planned minutes fulfilled.'),
      if(totals.any((v)=>v>0))Text('Most focus in the last week · ${dateKey(addDays(day,-totals.indexOf(totals.reduce((a,b)=>a>b?a:b))))}'),
      for(final alert in usageAlerts(d,dateKey(day)))ListTile(leading:const Icon(Icons.timer_outlined),title:Text(alert)),
      _heading('Repeated delays · 30 days'),
      if(pending.isEmpty)const Text('No open tasks postponed three or more times.'),
      for(final e in pending.entries)ListTile(title:Text(_title(d,'task/${e.key}')),subtitle:Text('${e.value} postponements · Try a smaller first step'),
        onTap:()=>context.push(AppRoutes.taskDetail(e.key)),trailing:IconButton(tooltip:'Focus',onPressed:()=>context.push(_focus('task/${e.key}')),icon:const Icon(Icons.play_circle_outline))),
      OutlinedButton(onPressed:()=>context.push('/plan/${dateKey(day)}'),child:const Text('Replan remaining day')),
      _heading('Choose work'),
      if(pool.isEmpty)const Text('Open a task or Build habit to start a timer.'),
      for(final item in pool)ListTile(title:Text(item.title),subtitle:Text(item.reason),trailing:const Icon(Icons.play_circle_outline),onTap:()=>context.push(_focus(item.key))),
      _heading('Recent sessions'),
      for(final r in sessions.take(20))ListTile(title:Text(_title(d,r.key)),
        subtitle:Text('${dateKey(DateTime.fromMillisecondsSinceEpoch(r.segments.last.$2))} · ${r.sample?"${r.estimate} min estimate":"Partial effort"}'),trailing:Text(_clock(r.logged))),
    ]));
  }
}

class WeekSettings extends ConsumerStatefulWidget{
  const WeekSettings({super.key});
  @override ConsumerState<WeekSettings> createState()=>_WeekSettingsState();
}
class _WeekSettingsState extends ConsumerState<WeekSettings>{
  final values=<String>[];
  @override Widget build(BuildContext context){
    final d=ref.watch(appDataProvider).valueOrNull;
    final day=ref.watch(todayProvider);
    if(d==null)return const Scaffold(body:Center(child:CircularProgressIndicator()));
    if(values.isEmpty){
      final start=mondayOf(day);
      for(var i=0;i<7;i++){
        final date=addDays(start,i);
        values.add(weekdayTarget(d.settings,date.isBefore(day)?addDays(date,7):date)?.toString()??'');
      }
    }
    return Scaffold(appBar:AppBar(title:const Text('Weekly targets')),body:ListView(padding:const EdgeInsets.all(16),children:[
      const Text('From today onward. Blank uses your default. Zero means rest. Rest pauses habit expectations and reminders. Recorded effort and penalties remain visible. A date-specific target overrides points only.'),
      for(final (i,name) in const ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'].indexed)
        TextFormField(key:ValueKey(name),initialValue:values[i],decoration:InputDecoration(labelText:name,hintText:'Default'),
          keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(v)=>values[i]=v.trim()),
      const SizedBox(height:16),
      FilledButton(onPressed:()async{
        try{await ref.read(appDataProvider.notifier).saveWeek(List.of(values));if(context.mounted)context.pop();}
        catch(e){if(context.mounted)_message(context,e);}
      },child:const Text('Save weekly targets')),
    ]));
  }
}
