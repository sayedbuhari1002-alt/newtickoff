part of 'results.dart';

extension _Archive on _ResultsState {
  Widget noteTile(Note n){
    final d=noteDay(n);
    final caption=switch(n.noteType){
      NoteType.monthly=>monthYear(d),NoteType.yearly=>'${d.year}',_=>_stamp(d)};
    final attachments=n.photoPaths.length+n.audioPaths.length+n.videoPaths.length;
    return _route(context,attachments>0?Icons.attach_file:Icons.description_outlined,
      n.title.trim().isEmpty?(n.body.isEmpty?'Untitled note':n.body.split('\n').first):n.title,AppRoutes.noteEdit(n.id),
      '${n.habitId==null?n.noteType.name:"habit"} · $caption${attachments==0?"":" · $attachments media"}');
  }
  List<Widget> notes(AppData data){
    final labels=['All','Daily','General','Habit','Weekly','Monthly','Yearly','Media'];
    final matches=data.notes.where((n){
      final d=noteDay(n);
      final habit=data.habitById(n.habitId??'');
      final text=[n.title,n.body,monthYear(d),dateKey(d),habit?.title??''].join(' ').toLowerCase();
      if(!text.contains(query.trim().toLowerCase()))return false;
      return switch(filter){
        0=>true,3=>n.habitId!=null,7=>n.photoPaths.isNotEmpty||n.audioPaths.isNotEmpty||n.videoPaths.isNotEmpty,
        _=>n.habitId==null&&n.noteType.name==labels[filter].toLowerCase()};
    }).toList()..sort((a,b){
      final result=noteDay(b).compareTo(noteDay(a));
      return result==0?b.updatedAt.compareTo(a.updatedAt):result;
    });
    final end=today;
    return [
      _tabs(labels,filter,(i)=>change(()=>filter=i)),
      if(filter==4)...[
        _route(context,Icons.edit_calendar,'Weekly reflections','/review/${dateKey(end)}','Open the current week, then use the arrows to revisit earlier weeks.'),
        _tile(Icons.calendar_month,'Choose a week',()async{
          final picked=await showDatePicker(context:context,initialDate:end,firstDate:DateTime(1),lastDate:end);
          if(picked!=null&&mounted)context.push('/review/${dateKey(picked)}');
        }),
      ]else...[
        const SizedBox(height:10),
        TextFormField(key:const ValueKey('journal-search'),initialValue:query,
          decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'Search text, habit or month'),
          onChanged:(s)=>change(()=>query=s)),
        Wrap(spacing:8,children:[
          TextButton.icon(onPressed:()=>context.push(AppRoutes.noteNew(noteType:switch(filter){
            2=>NoteType.general,5=>NoteType.monthly,6=>NoteType.yearly,_=>NoteType.daily})),
            icon:const Icon(Icons.add),label:const Text('New note')),
          TextButton(onPressed:()=>context.push(AppRoutes.noteLibrary),child:const Text('Notes Library')),
        ]),
        if(matches.isEmpty)const Text('No matching notes. Try another type or search term.'),
        for(final n in matches)_card([noteTile(n),
          if(n.body.isNotEmpty)Text(n.body,maxLines:2,overflow:TextOverflow.ellipsis),
          if(n.noteType==NoteType.daily)TextButton(onPressed:()=>context.push(AppRoutes.day(noteDay(n))),child:const Text('Open daily history')),
        ]),
      ],
    ];
  }

  String categoryName(AppData data,Expense e)=>data.expenseCategoryById(e.categoryId)?.name??'Uncategorised';
  Widget transaction(AppData data,Expense e)=>_tile(e.isIncome?Icons.south_west:Icons.north_east,
    '${e.isIncome?"+":"−"}${_rupees(e.amountPaise)} · ${e.description.isEmpty?categoryName(data,e):e.description}',
    ()=>showModalBottomSheet<void>(context:context,showDragHandle:true,builder:(c)=>SafeArea(child:ListView(shrinkWrap:true,padding:const EdgeInsets.all(18),children:[
      _summary(e.isIncome?'Income':'Expense',_rupees(e.amountPaise),_stamp(e.expenseDate)),
      Text(e.description),_row('Category',categoryName(data,e)),_row('Payment',e.paymentMethod),
      _tile(Icons.history,'View this day',(){Navigator.pop(c);context.push(AppRoutes.day(e.expenseDate));}),
      _tile(Icons.edit,'Edit entry',(){Navigator.pop(c);context.push(AppRoutes.expenseEdit(e.id));}),
    ]))), '${_stamp(e.expenseDate)} · ${categoryName(data,e)}');

  List<Widget> money(AppData data){
    final end=today;
    final year=filter==3;
    final month=DateTime(day.year,day.month);
    final next=year?DateTime(day.year+1):DateTime(day.year,day.month+1);
    final previous=year?DateTime(day.year-1):DateTime(day.year,day.month-1);
    final selected=data.expenses.where((e)=>e.expenseDate.year==day.year&&(year||e.expenseDate.month==day.month)).toList()
      ..sort((a,b)=>b.expenseDate.compareTo(a.expenseDate));
    final totals=Ledger(selected);
    final groups=<String,List<Expense>>{};
    final perDay=<int,List<Expense>>{};
    for(final e in selected){
      (groups[categoryName(data,e)]??=[]).add(e);
      (perDay[year?e.expenseDate.month:e.expenseDate.day]??=[]).add(e);
    }
    final length=year?12:daysInMonth(day.year,day.month);
    final buckets=List.generate(length,(i)=>Ledger(perDay[i+1]??const []));
    final scale=buckets.fold<int>(0,(a,b)=>[a,b.spent,if(year)b.income].reduce((x,y)=>x>y?x:y));
    void move(DateTime d)=>change((){day=d;category=null;});
    bool available(int n)=>!(year?DateTime(day.year,n):DateTime(day.year,day.month,n)).isAfter(end);
    void open(int n){
      if(year){change((){day=DateTime(day.year,n);filter=0;category=null;});}
      else{context.push(AppRoutes.day(DateTime(day.year,day.month,n)));}
    }
    final displayed=category==null?selected:groups[category]??<Expense>[];
    final text=year?'${day.year}':monthYear(day);
    return [
      Row(children:[
        IconButton(tooltip:'Previous',onPressed:previous.year>0?()=>move(previous):null,icon:const Icon(Icons.chevron_left)),
        Expanded(child:TextButton(onPressed:choose,child:Text(text))),
        IconButton(tooltip:'Next',onPressed:next.isAfter(end)?null:()=>move(next),icon:const Icon(Icons.chevron_right)),
        IconButton(tooltip:'Add entry',onPressed:()=>context.push(AppRoutes.expenseNew(date:day)),icon:const Icon(Icons.add)),
      ]),
      _tabs(['Overview','Ledger','Calendar','Year'],filter,(i)=>change((){filter=i;category=null;})),
      if(filter==0||year)...[
        _summary('Net cash flow',_rupees(totals.net),'${selected.length} transactions'),
        _card([_row('Income',_rupees(totals.income)),_row('Expenses',_rupees(totals.spent))]),
        _heading(year?'Monthly income and spending':'Daily expenses'),
        _card([
          _row(year?'Highest monthly amount':'Highest day',_rupees(scale)),
          SizedBox(height:112,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
            for(var i=0;i<length;i++)Expanded(child:Tooltip(
              message:'${i+1} · ${_rupees(buckets[i].spent)} spent',
              child:InkWell(onTap:available(i+1)?()=>open(i+1):null,child:SizedBox.expand(child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
                if(year)Expanded(child:Container(height:buckets[i].income==0?0:3+105*buckets[i].income/(scale==0?1:scale),color:AppColors.secondaryAccent)),
                Expanded(child:Container(height:buckets[i].spent==0?0:3+105*buckets[i].spent/(scale==0?1:scale),margin:const EdgeInsets.symmetric(horizontal:1),color:AppColors.primaryAccent)),
              ]))))),
          ])),
          _row(year?'Jan':'1 ${monthShort(month)}',year?'Dec':'$length ${monthShort(month)}'),
          if(year)const Text('Each pair shows income on the left and spending on the right.'),
        ]),
        if(year)for(var i=0;i<12&&available(i+1);i++)_tile(Icons.calendar_today,monthShort(DateTime(day.year,i+1)),()=>open(i+1),
          'Income ${_rupees(buckets[i].income)} · Expenses ${_rupees(buckets[i].spent)}')
        else ...[
          _heading('By category'),
          for(final entry in groups.entries)_tile(Icons.pie_chart_outline,entry.key,
            ()=>change((){category=entry.key;filter=1;}),
            'Spent ${_rupees(Ledger(entry.value).spent)} · Received ${_rupees(Ledger(entry.value).income)}'),
          _heading('Recent entries'),
          for(final e in selected.take(5))transaction(data,e),
        ],
      ]else if(filter==1)...[
        Wrap(spacing:5,children:[
          for(final name in <String?>[null,...groups.keys])ChoiceChip(label:Text(name??'All'),selected:category==name,onSelected:(_)=>change(()=>category=name))]),
        for(final e in displayed)transaction(data,e),
      ]else ...[
        _heading('Daily spending'),
        GridView.count(crossAxisCount:7,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),children:[
          for(final w in ['M','T','W','T','F','S','S'])Center(child:Text(w)),
          for(var i=1;i<month.weekday;i++)const SizedBox.shrink(),
          for(var i=1;i<=length;i++)InkWell(onTap:available(i)?()=>open(i):null,child:Container(margin:const EdgeInsets.all(2),alignment:Alignment.center,
            decoration:BoxDecoration(color:perDay.containsKey(i)?AppColors.accentDim:AppColors.surface,borderRadius:BorderRadius.circular(10)),
            child:Text('$i${perDay.containsKey(i)?"•":""}',style:TextStyle(color:available(i)?AppColors.textPrimary:AppColors.textHint)))),
        ]),
        const Text('Dots mark transactions. Choose a day to view its history.'),
      ],
      if(selected.isEmpty)const Text('No transactions for this period.'),
      _route(context,Icons.receipt_long_outlined,'Daily log and money analytics',AppRoutes.notes),
    ];
  }
}
