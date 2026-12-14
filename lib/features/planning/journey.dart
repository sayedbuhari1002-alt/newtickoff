import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../domain/models/planning.dart';
import '../../state/app_settings.dart';

/// Presentation vocabulary only. Never write these values to goal or work records.
class Journey {
  const Journey(this.art,this.words);
  factory Journey.from(Map<String,String> settings){
    final idx=switch(settings[AppSettingKeys.theme]){
      AppColors.kingdom=>1,AppColors.arena=>2,AppColors.command=>3,_=>0,
    };
    return Journey(idx,settings[AppSettingKeys.themedWords]=='off'?0:idx);
  }
  final int art,words;
  String get goal=>const ['Long-term goal','Conquest','Season goal','Campaign'][words];
  String get steps=>const ['milestones','territories','rounds','objectives'][words];
  String get step=>const ['Milestone','Territory','Round','Objective'][words];
  String get subtasks=>const ['Subtasks','Quest steps','Exercises','Assignments'][words];
  String get rest=>const ['Rest day','Festival','Recovery day','Leave'][words];
  String get streak=>const ['Streak','Legacy','Winning streak','Consistency streak'][words];
  String get awards=>const ['Achievements','Royal honours','Trophies','Medals'][words];
  String get habit=>const ['Habit','Ritual','Training','Drill'][words];
  String get task=>const ['Task','Quest','Event','Mission'][words];
  String get map=>const ['Goal progress','Realm map','Season progress','Campaign map'][words];
  String get focus=>const ['Focus session','Expedition','Practice session','Operation'][words];
  String get review=>const ['Weekly review','Royal council','Performance review','Debrief'][words];
  String get plan=>const ['Daily plan','Royal agenda','Game plan','Daily briefing'][words];
  String get score=>const ['Productivity','Kingdom prosperity','Performance rating','Readiness score'][words];
  Color get panel=>const [Color(0xff2c2548),Color(0xff602b28),Color(0xff152e88),Color(0xff253d36)][art];
  Color get highlight=>const [Color(0xffd6c7ff),Color(0xffffdc94),Color(0xffd7ff78),Color(0xffd4f0a9)][art];
  String level(int stage)=>const [
    ['Starting','Building','Halfway','Final stretch','Complete'],
    ['Village','Town','Fortress','Kingdom','Empire'],
    ['Rookie','Amateur','Professional','Finalist','Champion'],
    ['Recruit','Cadet','Officer','Commander','General'],
  ][words][stage];
  TextStyle heading(double size)=>TextStyle(fontSize:size,fontFamily:art==1?'serif':art==3?'monospace':null,
      fontWeight:art==1?FontWeight.w500:FontWeight.w800,
      fontStyle:art==2?FontStyle.italic:FontStyle.normal,letterSpacing:art==3?0:-.5);
}

Goal? featured(Catalog catalog,Map<String,String> settings) {
  final pinned=catalog.goals[settings[AppSettingKeys.featuredGoal]];
  if(pinned!=null&&!pinned.archived)return pinned;
  final available=catalog.goals.values.where((g)=>!g.archived);
  return available.where((g)=>g.progress!=1).firstOrNull??available.firstOrNull;
}

class JourneyCard extends StatelessWidget {
  const JourneyCard(this.goal,this.style,{super.key,this.details=false});
  final Goal goal;
  final Journey style;
  final bool details;
  @override Widget build(BuildContext context){
    final ratio=goal.progress??0.0;
    final stage=(ratio*4).floor().clamp(0,4).toInt();
    final count=goal.steps.where((m)=>m.completed!=null).length;
    final line=goal.total==0?'Add a milestone':
      '$count of ${goal.steps.length} ${style.steps}';
    return Padding(padding:const EdgeInsets.only(bottom:12),
      child:Material(color:style.panel,borderRadius:BorderRadius.circular(style.art==3?8:20),
        clipBehavior:Clip.antiAlias,child:InkWell(
        onTap:details?null:()=>context.push('/goals/${goal.id}'),
        child:Stack(alignment:Alignment.centerRight,children:[
          Positioned(right:0,top:0,bottom:0,child:IgnorePointer(child:CustomPaint(size:const Size(118,116),painter:_Landscape(style.art,stage)))),
          Padding(padding:const EdgeInsets.fromLTRB(16,14,108,14),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(style.goal.toUpperCase(),style:TextStyle(fontSize:11,letterSpacing:1.25,color:style.highlight,fontWeight:FontWeight.bold)),
            const SizedBox(height:5),
            Text(goal.title,maxLines:2,overflow:TextOverflow.ellipsis,style:style.heading(21).copyWith(color:Colors.white)),
            const SizedBox(height:10),
            LinearProgressIndicator(value:ratio,color:style.highlight,backgroundColor:Colors.white24,borderRadius:BorderRadius.circular(4)),
            const SizedBox(height:7),
            Text('$line  ·  ${style.level(stage)}',style:const TextStyle(fontSize:12,color:Colors.white)),
          ])),
        ]))));
  }
}

/// The stage depends only on weighted milestone progress, never streaks.
class _Landscape extends CustomPainter {
  const _Landscape(this.art,this.stage);
  final int art,stage;
  @override void paint(Canvas c,Size size){
    c.save();
    c.translate(0,(size.height-112)/2);
    void poly(int v,List<double> pts){
      final p=Path()..moveTo(pts[0],pts[1]);
      for(var i=2;i<pts.length;i+=2){p.lineTo(pts[i],pts[i+1]);}
      c.drawPath(p..close(),Paint()..color=Color(v));
    }
    void dot(int v,double x,double y,double radius)=>c.drawCircle(Offset(x,y),radius,Paint()..color=Color(v));
    void line(int v,double x,double y,double xx,double yy,[double width=1])=>
      c.drawLine(Offset(x,y),Offset(xx,yy),Paint()..color=Color(v)..strokeWidth=width);
    for(int i=0;i<19;i++){dot(0x72ffffff,(i*47%115).toDouble(),(i*67%98).toDouble(),.85);}
    if(art==1){
      dot(0xffefb75d,68,54,41);
      poly(0xffce8251,[0,85,28,51,63,78,104,49,125,67,125,113,0,113]);
      poly(0xff923f34,[0,99,56,61,83,77,122,59,122,115,0,115]);
      for(int i=0;i<=stage;i++){
        final x=const [54.0,32.0,75.0,13.0,94.0][i];
        final y=const [34.0,51.0,43.0,70.0,63.0][i]-stage*2;
        poly(0xff44202a,[x,y,x+17,y,x+17,98,x,98]);
        poly(0xff793531,[x,y,x+6,y,x+6,98,x,98]);
        poly(0xff301b26,[x-3,y+2,x+8,y-15,x+20,y+2]);
        for(int n=0;n<3;n++){line(0xffffd07e,x+8,y+8+n*10,x+8,y+12+n*10,2);}
        if(i==0){line(0xffffdea0,x+8,y-14,x+8,y-25);poly(0xfff06242,[x+8,y-25,x+26,y-20,x+8,y-17]);}
      }
      poly(0xff351b23,[0,105,56,84,94,88,120,72,120,128,0,128]);
      c.drawPath(Path()..moveTo(14,117)..cubicTo(102,98,39,98,67,88),Paint()..style=PaintingStyle.stroke..color=const Color(0xfff6c568)..strokeWidth=2);
    }else if(art==2){
      poly(0xff2852d6,[0,116,85,0,128,0,128,116]);
      for(int i=0;i<6;i++){
        line(0xff6894ff,17+i*15.0,122,124,20+i*14.0,2);
      }
      final icon=Icons.emoji_events_rounded;
      final painter=TextPainter(text:TextSpan(text:String.fromCharCode(icon.codePoint),
        style:TextStyle(fontFamily:icon.fontFamily,package:icon.fontPackage,fontSize:80,color:const Color(0xffffcf62))),textDirection:TextDirection.ltr)..layout();
      painter.paint(c,const Offset(15,8));painter.dispose();
      for(var n=0;n<4;n++){dot(n<stage?0xffd7ff78:0x60ffffff,34+n*15.0,93,4);}
    }else if(art==3){
      for(var i=0;i<8;i++){line(0x335ba981,0,i*16.0,118,i*16.0);line(0x335ba981,i*16.0,0,i*16.0,112);}
      for(var n=1;n<9;n++){c.drawCircle(const Offset(76,54),n*8.0,Paint()..style=PaintingStyle.stroke..color=const Color(0x445fae80));}
      const points=[Offset(9,94),Offset(47,75),Offset(32,40),Offset(77,55),Offset(94,16)];
      for(var i=0;i<points.length;i++){
        final p=points[i];
        if(i>0)c.drawLine(points[i-1],p,Paint()..color=Color(i<=stage?0xffcdf285:0x99ffffff)..strokeWidth=1.6);
        dot(i<=stage?0xffcdf285:0xff91ab98,p.dx,p.dy,5);
        if(i==stage)c.drawCircle(p,11,Paint()..style=PaintingStyle.stroke..color=Colors.white);
      }
    }else{
      for(int n=1;n<4;n++){c.drawCircle(const Offset(60,62),n*16.0,Paint()..style=PaintingStyle.stroke..color=Colors.white24);}
      for(int i=0;i<=stage;i++){
        final x=const [54.0,82.0,27.0,101.0,12.0][i],y=12.0+i*14;
        poly(0xff966ee7,[x,y,x+22,y+32,x+15,110,x-18,106,x-20,y+36]);
        poly(0xffd7caff,[x,y,x+5,y+43,x-20,y+36]);
        poly(0xff6043ae,[x+5,y+43,x+22,y+32,x+15,110]);
      }
    }
    c.restore();
  }
  @override bool shouldRepaint(_Landscape oldDelegate)=>oldDelegate.art!=art||oldDelegate.stage!=stage;
}
