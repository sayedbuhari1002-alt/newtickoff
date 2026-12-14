import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickoff_replacement/core/router/routes.dart';
import 'package:tickoff_replacement/core/theme/app_colors.dart';
import 'package:tickoff_replacement/domain/models/planning.dart';
import 'package:tickoff_replacement/features/planning/planning_screens.dart';
import 'package:tickoff_replacement/state/app_state.dart';
import 'package:tickoff_replacement/state/app_data.dart';
import '../support/test_helpers.dart';

void main(){
  testWidgets('Settings saves independent story and colour choices',(tester)async{
    addTearDown(()=>AppColors.setTheme(AppColors.obsidian));
    final repo=await pumpApp(tester,location:AppRoutes.theme);
    await tester.tap(find.text('Kingdom'));
    await tester.pumpAndSettle();
    expect(repo.settings['ui.theme'],'kingdom');
    expect(AppColors.isLight,isTrue);
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(AppColors.isLight,isFalse);
    await tester.tap(find.text('Themed wording'));
    await tester.pumpAndSettle();
    expect(repo.settings['ui.themedWords'],'off');
    expect(repo.settings['ui.appearance'],'dark');
  });
  testWidgets('Phone layout renders all journeys and orders local blocks before Anytime',(tester)async{
    const plan=PlanDay(rev:1,active:[
      Commitment('task/b',15,{},'open'),
      Commitment('task/a',45,{'startMinute':540},'open'),
    ]);
    const g=Goal('g','Certification',[Milestone('m','Routing',1)]);
    for(final theme in [AppColors.obsidian,'kingdom','arena','command']){
      final d=AppData(settings:{'ui.theme':theme},catalog:const Catalog(goals:{'g':g}));
      await tester.pumpWidget(ProviderScope(overrides:[todayProvider.overrideWithValue(kToday)],
        child:MaterialApp(home:Scaffold(body:SizedBox(width:336,child:ListView(children:[Agenda(kToday,plan,d)]))))));
      await tester.pumpAndSettle();
      expect(find.text('Certification'),findsOneWidget);
      expect(tester.getTopLeft(find.text('09:00')).dy,lessThan(tester.getTopLeft(find.text('Anytime')).dy));
      expect(tester.takeException(),isNull);
    }
  });
}
