part of 'results.dart';

extension _History on _ResultsState {
  List<Widget> daily(AppData data,ScoreBook book){
    final rules=ref.watch(habitEngineProvider);
    final key=dateKey(day);
    final tasks=finishes(data).where((f)=>isSameDay(f.at,day)).toList();
    final habits=<Habit,DayOutcome>{};
    for(final h in data.habits){
      final records=data.recordsFor(h.id);
      final status=rules.outcomeOn(h,day,records,rules.startDate(h,records));
      if(status==DayOutcome.beforeStart||status==DayOutcome.future)continue;
      if(status!=DayOutcome.notScheduled||records.containsKey(key))habits[h]=status;
    }
    final done=habits.values.where((o)=>o==DayOutcome.success).length;
    final runs=history(data).where((r)=>r.during(day)>0).toList();
    final focus=runs.fold<int>(0,(n,r)=>n+r.during(day));
    final ns=data.notes.where((n)=>onDay(n,day)).toList();
    final entries=data.expenses.where((e)=>isSameDay(e.expenseDate,day)).toList();
    final totals=Ledger(entries);
    final start=day.millisecondsSinceEpoch,stop=addDays(day,1).millisecondsSinceEpoch;
    int overlap(DateTime a,DateTime b)=>(b.millisecondsSinceEpoch.clamp(start,stop)-a.millisecondsSinceEpoch.clamp(start,stop)).toInt();
    final usage=<String,int>{};
    for(final r in data.appUsageRecords){
      final ms=overlap(r.startAt,r.endAt);
      if(ms>0)usage[r.packageName]=(usage[r.packageName]??0)+ms;
    }
    for(final r in data.appUsageDailyTotals.where((t)=>t.dateKey==key)){
      usage[r.packageName]=r.displayMillis;
    }
    final manual=data.distractionLogs.where((r)=>overlap(r.startAt,r.endAt)>0);
    Widget group(IconData icon,String title,String value,List<Widget> items)=>ExpansionTile(
      key:PageStorageKey('$key-$title'),tilePadding:EdgeInsets.zero,leading:Icon(icon),
      title:Text(title),subtitle:Text(value),children:items.isEmpty?[const ListTile(title:Text('No entries on this day'))]:items);
    return [
      dayBar,_score(context,book.read(day)),_heading('Activity'),
      _card([
        group(Icons.spa_outlined,'Habits','$done of ${habits.length} successful',[
          for(final e in habits.entries)_route(context,Icons.chevron_right,e.key.title,
            AppRoutes.habitDetail(e.key.id,date:day),_outcome(e.value)),
        ]),
        group(Icons.task_alt,'Tasks','${tasks.length} completion events',[for(final t in tasks)taskTile(t)]),
        group(Icons.timer_outlined,'Focus time',_duration(focus),[
          for(final r in runs)_route(context,Icons.timelapse,_label(data,r.key),'/execution',
            '${_duration(r.during(day))} on this date · ${r.estimate} min estimate'),
        ]),
        group(Icons.phone_android,'Distractions','${_duration(usage.values.fold<int>(0,(a,b)=>a+b))} tracked · ${manual.length} manual logs',[
          for(final e in usage.entries)_row(e.key,_duration(e.value)),
          for(final r in manual)_row(r.details.isEmpty?'Manual log':r.details,_duration(overlap(r.startAt,r.endAt))),
          _route(context,Icons.info_outline,'See deductions',AppRoutes.breakdown(day)),
        ]),
      ]),
      _heading('Journal & money'),
      _card([
        group(Icons.menu_book,'Notes','${ns.length} entries',[
          for(final n in ns)noteTile(n),
          _route(context,Icons.edit_note,'Write a daily note',AppRoutes.noteNew(date:day))]),
        group(Icons.account_balance_wallet_outlined,'Net cash flow','${_rupees(totals.net)} · ${entries.length} transactions',[
          for(final e in entries)transaction(data,e),
          _route(context,Icons.bar_chart,'Monthly finances',AppRoutes.moneyFor(day))]),
      ]),
      _route(context,Icons.calendar_today_outlined,'Schedule','/plan/$key'),
      _route(context,Icons.event_note,'Weekly review','/review/${dateKey(addDays(day,1-day.weekday))}'),
    ];
  }
  List<Widget> breakdown(AppData data,ProductivityDayScore score){
    Widget entry(ProductivityContribution v,bool cost)=>ListTile(contentPadding:EdgeInsets.zero,
      title:Text(v.label),subtitle:Text([v.kind,v.detail].where((s)=>s.isNotEmpty).join(' · ')),
      trailing:Text('${cost?"−":"+"}${_number(v.points)}',style:TextStyle(color:cost?AppColors.danger:AppColors.primaryAccent)));
    return [
      dayBar,
      _summary('Net productivity','${_number(score.netScore)} pts','${_number(score.achievementPoints)} earned · ${_number(score.penaltyPoints)} deducted'),
      if(score.deficit>0)Text('Below zero by ${_number(score.deficit)} points. The displayed score has a floor of zero.'),
      _heading('Earned points'),
      _card([if(score.contributions.isEmpty)const Text('No points earned'),for(final v in score.contributions)entry(v,false)]),
      _heading('Deductions'),
      _card([if(score.penalties.isEmpty)const Text('No deductions'),for(final v in score.penalties)entry(v,true)]),
      _route(context,Icons.history,'Daily history',AppRoutes.day(day)),
      _route(context,Icons.tune,'Review usage and targets','/productivity-day/${dateKey(day)}'),
    ];
  }
  List<Widget> scores(ScoreBook book,DateTime end){
    final entries=dates(end).reversed.map(book.read).toList();
    final total=entries.fold<double>(0,(n,v)=>n+v.netScore);
    return [periods,_summary('Net points','${_number(total)} pts','${_number(total/entries.length)} per calendar day'),
      for(final v in entries)_route(context,Icons.bolt,'${_stamp(v.date)} · ${_number(v.netScore)} pts',AppRoutes.breakdown(v.date),
        '${_number(v.achievementPoints)} earned · ${_number(v.penaltyPoints)} deducted')];
  }
  String _outcome(DayOutcome o)=>switch(o){
    DayOutcome.success=>'Successful',DayOutcome.pending=>'Pending',DayOutcome.failure=>'Missed or slipped',
    DayOutcome.beforeStart=>'Before start',DayOutcome.notScheduled=>'Unscheduled',DayOutcome.future=>'Future'};
  List<Widget> compare(AppData data,DateTime end){
    final hs=data.habits;
    if(hs.length<2)return [const Text('Add two habits to compare their history.'),_route(context,Icons.add,'Add Habit',AppRoutes.habitNew)];
    final range=dates(end);
    final rules=ref.watch(habitEngineProvider);
    final a=data.habitById(first??'')??hs.first;
    final b=hs.where((h)=>h.id!=a.id&&h.id==second).firstOrNull??hs.firstWhere((h)=>h.id!=a.id);
    final x=HabitWindow(a,data,rules,end,range),y=HabitWindow(b,data,rules,end,range);
    Widget pick(String name,Habit current,bool left)=>Expanded(child:DropdownButton<String>(
      value:current.id,isExpanded:true,items:[for(final h in hs)DropdownMenuItem(value:h.id,child:Text('$name · ${h.title}',overflow:TextOverflow.ellipsis))],
      onChanged:(id)=>change((){
        first=left?id:(a.id==id?b.id:a.id);
        second=!left?id:(b.id==id?a.id:b.id);
      })));
    Widget row(String label,String l,String r)=>Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Row(children:[
      Expanded(flex:3,child:Text(label)),Expanded(flex:2,child:Text(l,textAlign:TextAlign.end)),
      Expanded(flex:2,child:Text(r,textAlign:TextAlign.end))]));
    String rate(HabitWindow w)=>w.tally.hasData?'${(100*w.tally.rate).round()}%':'—';
    Widget heat(HabitWindow w,Color color)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      TextButton(onPressed:()=>context.push(AppRoutes.habitDetail(w.habit.id)),child:Text(w.habit.title)),
      Wrap(spacing:3,runSpacing:3,children:[
        for(var i=range.length>30?range.length-30:0;i<range.length;i++)
          Tooltip(message:'${_stamp(range[i])} · ${_outcome(w.outcomes[i])}',child:InkWell(
            onTap:()=>context.push(AppRoutes.day(range[i])),
            child:Container(width:23,height:23,alignment:Alignment.center,
              decoration:BoxDecoration(borderRadius:BorderRadius.circular(5),
                color:w.outcomes[i]==DayOutcome.success?color:AppColors.border),
              child:Text(switch(w.outcomes[i]){DayOutcome.success=>'✓',DayOutcome.failure=>'×',DayOutcome.pending=>'·',_=>'–'},
                style:TextStyle(color:w.outcomes[i]==DayOutcome.success?ThemeData.estimateBrightnessForColor(color)==Brightness.dark?Colors.white:Colors.black:AppColors.textPrimary))))),
      ])]);
    return [
      periods,Row(children:[pick('A',a,true),const SizedBox(width:12),pick('B',b,false)]),
      _summary('Successful together','${x.together(y)} days','${_stamp(range.first)} – ${_stamp(end)}'),
      _card([row('Measure','A','B'),const Divider(),row('Successful days','${x.successful}','${y.successful}'),
        row('Completion',rate(x),rate(y)),row('Current streak','${x.stats.currentStreak}','${y.stats.currentStreak}'),
        row('Best streak','${x.stats.bestStreak}','${y.stats.bestStreak}'),row('Habit points',_number(x.points),_number(y.points))]),
      _heading('Last ${range.length.clamp(1,30)} days'),
      _card([heat(x,AppColors.primaryAccent),heat(y,AppColors.secondaryAccent)]),
      const Text('Oldest first. Tap a square for the day. ✓ success, × missed or slipped, · pending, – outside schedule.'),
      const SizedBox(height:10),
      const Text('Completion includes partial progress. Streaks cover the full history. Clean quit days count as successes. Habit points use recorded progress and slip penalties. Saved daily scores remain authoritative.'),
    ];
  }
  Widget taskTile(Finish t)=>_tile(Icons.task_alt,t.title,()=>context.push('/task-result',extra:t),
    '${_when(context,t.at)} · ${t.late?"Late":t.due==null?"No deadline":"On time"}');
  List<Widget> tasks(AppData data,DateTime end){
    final start=dates(end).first;
    final events=finishes(data).where((f)=>!f.at.isBefore(start)&&f.at.isBefore(addDays(end,1))).toList();
    final subset=events.where((e)=>filter==0||(filter==1?e.late:e.moved>0)).toList();
    return [periods,_summary('Completion events','${events.length} completed','${events.where((e)=>e.late).length} late · ${events.where((e)=>e.moved>0).length} postponed'),
      _tabs(['Completed','Late','Postponed'],filter,(i)=>change(()=>filter=i)),
      _route(context,Icons.checklist,'All active tasks',AppRoutes.tasks),
      if(subset.isEmpty)const Text('No matching completions in this period.'),
      for(final t in subset)taskTile(t)];
  }
  List<Widget> result(AppData data){
    final t=widget.finish;
    if(t==null)return [_route(context,Icons.history,'Choose a completion','/task-history')];
    final task=data.taskById(t.id);
    final events=data.taskActivities.where((e)=>e.taskId==t.id).toList()..sort((a,b)=>b.occurredAt.compareTo(a.occurredAt));
    final runs=history(data).where((r)=>r.key=='task/${t.id}'&&r.during(t.at)>0).toList();
    return [_summary('Completed',t.title,_when(context,t.at)),
      _card([_row('Deadline',t.due==null?'None':_stamp(t.due!)),_row('Deadline extensions','${t.moved}'),
        if(runs.isEmpty)const Text('No focus sessions on this date.'),
        for(final run in runs)_row('${run.estimate} min estimate','${_duration(run.during(t.at))} on this date')]),
      _route(context,Icons.bolt,'Review this day’s points',AppRoutes.breakdown(t.at)),
      if(task!=null)_route(context,Icons.open_in_new,'Open task',AppRoutes.taskDetail(task.id),task.isCompleted?'Completed':'Currently open'),
      _heading('Activity history'),
      for(final a in events)ListTile(title:Text(a.eventType.replaceAll('_',' ')),subtitle:Text(_when(context,a.occurredAt)))];
  }
  List<Widget> awards(AppData data){
    final rules=ref.watch(habitEngineProvider);
    final rows=[for(final h in data.habits) for(final item in data.achievementsFor(h.id).entries)(h,item.key,item.value)]
      ..sort((a,b)=>b.$3.compareTo(a.$3));
    return [
      _summary('Milestones','${rows.length} earned','${finishes(data).length} recorded task completions'),
      _route(context,Icons.flag_outlined,'Goals & milestones','/goals'),
      _heading('Habit streaks'),
      for(final h in data.habits)_route(context,Icons.whatshot_outlined,h.title,AppRoutes.habitDetail(h.id),
        'Best streak · ${rules.stats(h,data.recordsFor(h.id)).bestStreak}'),
      _heading('Unlocked'),
      if(rows.isEmpty)const Text('Your first achievement will appear here.'),
      for(final r in rows)_route(context,Icons.emoji_events_outlined,r.$1.title,AppRoutes.habitDetail(r.$1.id),'${r.$2} · ${r.$3}')];
  }
}
