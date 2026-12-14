import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_helpers.dart';

void main(){
  testWidgets('Dashboard opens the dated planner and goals', (tester)async{
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Daily plan'));
    await tester.pumpAndSettle();
    expect(find.text('Time budget'),findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Accept plan')).onPressed,isNull);
    await tester.tap(find.byTooltip('Goals'));
    await tester.pumpAndSettle();
    expect(find.text('New goal'),findsOneWidget);
  });
  testWidgets('Current review labels unknown coverage and hides final save', (tester)async{
    await pumpApp(tester,location:'/review/2026-10-26');
    expect(find.text('In progress'),findsOneWidget);
    expect(find.text('No recorded score'),findsNWidgets(2));
    expect(find.text('Save review'),findsNothing);
    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    expect(find.text('Save review'),findsOneWidget);
  });
}
