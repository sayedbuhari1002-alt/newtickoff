import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickoff_replacement/core/theme/app_colors.dart';
import 'package:tickoff_replacement/core/theme/app_theme.dart';
import 'package:tickoff_replacement/domain/logic/planning_engine.dart';
import 'package:tickoff_replacement/domain/models/planning.dart';
import 'package:tickoff_replacement/features/planning/journey.dart';

void main(){
  const a=Work('task/a','Lab',45,0,0,{}),b=Work('habit/b','Walk',15,0,0,{});
  test('Clock blocks reject overlaps and crossing midnight but allow adjacency',(){
    expect(blockProblem([a,b],{a.key:540,b.key:584}),contains('overlaps'));
    expect(blockProblem([a,b],{a.key:540,b.key:585}),isNull);
    expect(blockProblem([a,b],{b.key:1425}),isNull);
    expect(blockProblem([a,b],{b.key:1426}),isNotNull);
    expect(blockProblem([a],{b.key:90}),isNotNull);
    expect(blockProblem([a],{a.key:-1}),isNotNull);
    expect(clockLabel(540),'09:00');
  });
  test('All six palettes resolve explicit and system brightness independently',(){
    addTearDown(()=>AppColors.setTheme(AppColors.obsidian));
    for(final id in [AppColors.obsidian,AppColors.kingdom,AppColors.arena,AppColors.command,AppColors.ocean,AppColors.porcelain]){
      for(final brightness in Brightness.values){
        final name=AppColors.resolve(id,'system',brightness);
        expect(AppTheme.forId(name).brightness,brightness);
        expect(AppColors.family,id);
        expect(AppColors.resolve(id,brightness.name,brightness==Brightness.dark?Brightness.light:Brightness.dark),name);
      }
    }
  });
  test('Themed labels and pins never change weighted goal progress',(){
    const g=Goal('g','Test',[Milestone('a','One',3,'done'),Milestone('b','Two',1)]);
    const catalog=Catalog(goals:{'g':g,'z':Goal('z','Archive',[],archived:true)});
    expect(featured(catalog,{'ui.featuredGoal':'z'}),g);
    expect(Journey.from({'ui.theme':'kingdom'}).steps,'territories');
    expect(Journey.from({'ui.theme':'kingdom','ui.themedWords':'off'}).steps,'milestones');
    expect(g.progress,.75);
  });
}
