import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/router/routes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/date_utils.dart';
import '../../domain/logic/execution.dart';
import '../../domain/logic/habit_engine.dart';
import '../../domain/logic/productivity_engine.dart';
import '../../domain/models/models.dart';
import '../../state/app_data.dart';
import '../../state/app_state.dart';
import '../../state/score_book.dart';
import '../../shared/widgets/tickoff_bottom_bar.dart';
import '../../shared/widgets/date_strip.dart';
import '../planning/planning_screens.dart';
import 'records.dart';

part 'history.dart';
part 'archive.dart';

String _number(num n)=>n.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'),'');
String _rupees(int n)=>'${n<0?"−":""}₹${_number(n.abs()/100)}';
String _duration(int ms)=>ms>0&&ms<60000?'${ms~/1000}s':'${ms~/60000} min';
String _stamp(DateTime d)=>'${dayMonthLabel(d)} ${d.year}';
String _when(BuildContext c,DateTime d)=>'${_stamp(d)} · ${TimeOfDay.fromDateTime(d).format(c)}';
String _label(AppData data,String key)=>key.startsWith('task/')?data.taskById(key.substring(5))?.title??'Removed task':data.habitById(key.split('/').last)?.title??'Removed habit';
Widget _heading(String label)=>Padding(padding:const EdgeInsets.fromLTRB(2,19,2,9),child:Text(label,style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)));
Widget _card(List<Widget> children,{bool accent=false,VoidCallback? onTap}) {
  final content=Padding(padding:const EdgeInsets.all(15),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children));
  return Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Material(
    color:accent?AppColors.accentDim:AppColors.surfaceRaised,
    borderRadius:BorderRadius.circular(20),clipBehavior:Clip.antiAlias,
    child:onTap==null?content:InkWell(onTap:onTap,child:content)));
}
Widget _tile(IconData icon,String title,VoidCallback press,[String? hint])=>ListTile(
  contentPadding:const EdgeInsets.symmetric(horizontal:4),leading:Icon(icon,color:AppColors.primaryAccent),
  title:Text(title),subtitle:hint==null?null:Text(hint),trailing:const Icon(Icons.chevron_right,size:19),onTap:press);
Widget _route(BuildContext c,IconData i,String title,String path,[String? hint])=>_tile(i,title,(){
  // Never push a second copy of the indexed navigation shell from a detail page.
  if(const {AppRoutes.tasks,AppRoutes.notes,AppRoutes.productivity}.contains(path)){
    c.go(path);
  }else{
    c.push(path);
  }
},hint);
Widget _summary(String label,String value,String caption)=>_card([
  Text(label,style:TextStyle(color:AppColors.primaryAccent,fontWeight:FontWeight.w700)),
  Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Text(value,style:const TextStyle(fontSize:27,fontWeight:FontWeight.bold))),
  Text(caption),
],accent:true);
Widget _row(String title,String value)=>Padding(padding:const EdgeInsets.symmetric(vertical:7),
  child:Row(children:[Expanded(child:Text(title)),const SizedBox(width:8),Flexible(child:Text(value,textAlign:TextAlign.end,style:const TextStyle(fontWeight:FontWeight.bold)))]));
Widget _tabs(List<String> tabs,int active,ValueChanged<int> select)=>Wrap(spacing:6,children:[
  for(var i=0;i<tabs.length;i++)ChoiceChip(showCheckmark:false,label:Text(tabs[i]),selected:i==active,onSelected:(_)=>select(i))]);
Widget _menu(BuildContext c)=>IconButton(tooltip:'Menu',onPressed:()=>c.push('/menu'),icon:const Icon(Icons.menu_rounded));
Widget _score(BuildContext c,ProductivityDayScore score)=>_card([Row(children:[
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Productivity',style:TextStyle(fontWeight:FontWeight.bold)),
      Text('${_number(score.netScore)}${score.target<=0?" pts":" / ${_number(score.target)}"}',style:const TextStyle(fontSize:26,fontWeight:FontWeight.bold)),
      Text('${_number(score.achievementPoints)} earned · ${_number(score.penaltyPoints)} deducted'),
    ])),
    const SizedBox(width:10),
    SizedBox.square(dimension:76,child:Stack(alignment:Alignment.center,children:[
      Positioned.fill(child:CircularProgressIndicator(value:score.targetProgress,backgroundColor:AppColors.border,strokeWidth:7)),
      Text(score.target<=0?'Rest':'${(score.targetProgress*100).round()}%'),
    ])),
  ]),const SizedBox(height:12),const Text('View score breakdown  ›')],accent:true,onTap:()=>c.push(AppRoutes.breakdown(score.date)));

/// One branch per primary tab. Secondary pages are pushed so Back preserves
/// the caller's selected day, period, filters and scroll position.
class ResultsPage extends ConsumerStatefulWidget {
  const ResultsPage(this.view,{super.key,this.date,this.finish});
  final String view;
  final DateTime? date;
  final Finish? finish;
  @override ConsumerState<ResultsPage> createState()=>_ResultsState();
}
class _ResultsState extends ConsumerState<ResultsPage> {
  late DateTime day=dateOnly(widget.date??ref.read(todayProvider));
  void change(VoidCallback action)=>setState(action);
  int period=1,filter=0;
  String? first,second,category;
  String query='';
  DateTime get today=>ref.watch(todayProvider);
  List<DateTime> dates(DateTime end)=>daysEndingAt(end,count:[7,30,90,daysBetween(DateTime(end.year),end)+1][period]);
  Widget get periods=>_tabs(['7 days','30 days','90 days','Year to date'],period,(i)=>setState(()=>period=i));
  Future<void> choose()async{
    final end=ref.read(todayProvider);
    final picked=await showDatePicker(context:context,initialDate:day.isAfter(end)?end:day,firstDate:DateTime(1),lastDate:end);
    if(picked!=null&&mounted)setState((){day=picked;category=null;});
  }
  Widget get dayBar=>Row(children:[
    IconButton(tooltip:'Previous day',onPressed:day.isAfter(DateTime(1))?()=>setState(()=>day=addDays(day,-1)):null,icon:const Icon(Icons.chevron_left)),
    Expanded(child:TextButton.icon(onPressed:choose,icon:const Icon(Icons.calendar_month_outlined),label:Text(_stamp(day)))),
    IconButton(tooltip:'Next day',onPressed:day.isBefore(today)?()=>setState(()=>day=addDays(day,1)):null,icon:const Icon(Icons.chevron_right)),
  ]);
  @override Widget build(BuildContext context){
    final page=widget.view;
    final primary=page=='Plan'||page=='Progress';
    final async=ref.watch(appDataProvider);
    return Scaffold(
      appBar:AppBar(leading:primary?_menu(context):null,title:Text(page),actions:[
        if(page=='Plan')TextButton(onPressed:()=>context.push('/task-history'),child:const Text('Task history')),
        if(page=='Progress'||page=='Menu')IconButton(tooltip:'Settings',onPressed:()=>context.push(AppRoutes.settings),icon:const Icon(Icons.settings_outlined)),
        if(page=='Daily history')TextButton(onPressed:choose,child:const Text('Calendar')),
        if(!primary&&page!='Menu')_menu(context),
      ]),
      bottomNavigationBar:primary?null:TickoffBottomBar(currentIndex:-1,onSelect:(i)=>context.go(
        [AppRoutes.dashboard,AppRoutes.habits,AppRoutes.productivity,AppRoutes.tasks,AppRoutes.notes,AppRoutes.planHome,AppRoutes.progress][i])),
      body:SafeArea(top:false,child:async.when(
        loading:()=>const Center(child:CircularProgressIndicator()),error:(e,_)=>Center(child:Text('Could not load records. $e')),
        data:(data){
          final end=today;
          final book=ScoreBook(data,end);
          final children=switch(page){
            'Menu'=>menu(),
            'Plan'=>plan(data,end),
            'Progress'=>progress(data,end,book),
            'Daily history'=>daily(data,book),
            'Score breakdown'=>breakdown(book.read(day)),
            'Score history'=>scores(book,end),
            'Compare habits'=>compare(data,end),
            'Task history'=>tasks(data,end),
            'Task result'=>result(data),
            'Notes & journal'=>notes(data),
            'Finances'=>money(data),
            'Achievements'=>awards(data),
            _=>[const Text('Section unavailable')],
          };
          return ListView.builder(padding:const EdgeInsets.fromLTRB(17,6,17,26),itemCount:children.length,itemBuilder:(_,i)=>children[i]);
        })),
    );
  }
  List<Widget> menu()=>[
    _heading('History & records'),
    _card([
      _route(context,Icons.history,'Daily history','/day'),
      _route(context,Icons.menu_book_outlined,'Notes & journal','/journal'),
      _route(context,Icons.account_balance_wallet_outlined,'Income & expenses','/finances'),
      _route(context,Icons.task_alt,'Task history','/task-history'),
      _route(context,Icons.compare_arrows,'Compare habits','/compare'),
    ]),
    _heading('Planning & review'),
    _card([
      _route(context,Icons.checklist,'All tasks',AppRoutes.tasks),
      _route(context,Icons.flag_outlined,'Goals & milestones','/goals'),
      _route(context,Icons.timer_outlined,'Focus and insights','/execution'),
      _route(context,Icons.insights,'Detailed analytics',AppRoutes.analytics),
      _route(context,Icons.emoji_events_outlined,'Achievements','/achievements'),
      _route(context,Icons.sticky_note_2_outlined,'Notes and expenses',AppRoutes.notes,'Daily log and monthly analytics'),
      _route(context,Icons.palette_outlined,'Themes',AppRoutes.theme),
      _route(context,Icons.lock_outline,'Backup and restore','/backup'),
    ]),
  ];
  List<Widget> plan(AppData data,DateTime end){
    final p=ref.watch(planDayProvider(dateKey(end)));
    return [
      Row(children:[Expanded(child:Text(_stamp(end))),TextButton.icon(onPressed:()=>context.go(AppRoutes.tasks),icon:const Icon(Icons.checklist),label:const Text('Tasks'))]),
      DateStrip(today:end,selected:end,onSelected:(d)=>context.push(AppRoutes.day(d))),
      const SizedBox(height:12),
      p.when(loading:()=>const LinearProgressIndicator(),error:(e,_)=>Text('Could not load plan. $e'),data:(plan){
        final left=plan.active.where((x)=>x.outcome=='open').fold<int>(0,(n,x)=>n+x.minutes);
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          if(plan.rev>0)_summary('Time budget','$left min remaining','${plan.capacity} min available · ${plan.reserve} min reserved'),
          Agenda(end,plan,data),
        ]);
      }),
      _route(context,Icons.history,'Daily history',AppRoutes.day(end)),
      _route(context,Icons.event_note,'Weekly review','/review/${dateKey(end)}'),
      _route(context,Icons.flag_outlined,'Goals & milestones','/goals'),
      _route(context,Icons.add_task,'Add task',AppRoutes.taskNew),
    ];
  }
  List<Widget> progress(AppData data,DateTime end,ScoreBook book){
    final week=daysEndingAt(end);
    final values=week.map(book.read).toList();
    final total=values.fold<double>(0,(n,v)=>n+v.netScore);
    final peak=values.fold<double>(1,(n,v)=>n>v.netScore?n:v.netScore);
    return [
      _score(context,values.last),
      Wrap(spacing:8,children:[
        TextButton(onPressed:()=>context.push('/day'),child:const Text('Daily history')),
        TextButton(onPressed:()=>context.push(AppRoutes.analytics),child:const Text('Analytics')),
        TextButton(onPressed:()=>context.push('/finances'),child:const Text('Finances')),
      ]),
      _card([_row('Last 7 days','${_number(total)} pts'),
        Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
          for(final v in values)Expanded(child:InkWell(onTap:()=>context.push(AppRoutes.breakdown(v.date)),
            child:Tooltip(message:'${_stamp(v.date)} · ${_number(v.netScore)} pts',child:Column(children:[
              Container(height:5+78*v.netScore.clamp(0,peak)/peak,width:19,decoration:BoxDecoration(
                color:isSameDay(v.date,end)?AppColors.primaryAccent:AppColors.secondaryAccent,borderRadius:BorderRadius.circular(6))),
              const SizedBox(height:8),Text(weekdayShort(v.date).substring(0,1)),
            ])))),
        ]),
      ]),
      _route(context,Icons.bolt_outlined,'Score history','/scores'),
      _route(context,Icons.timer_outlined,'Focus & insights','/execution',_duration(history(data).fold<int>(0,(s,r)=>s+r.during(end)))+' today'),
      _route(context,Icons.compare_arrows,'Compare habits','/compare'),
      _route(context,Icons.task_alt,'Task history','/task-history'),
      _route(context,Icons.emoji_events_outlined,'Achievements','/achievements'),
      _route(context,Icons.edit_note,'Daily review',AppRoutes.noteNew(date:end)),
      _route(context,Icons.tune,'Targets, usage and distractions',AppRoutes.productivity),
    ];
  }
}
