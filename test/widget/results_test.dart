import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/in_memory_repository.dart';
import '../support/test_helpers.dart';

void main(){
  testWidgets('Menu opens the dated record and Back retains its day',(tester)async{
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Daily history'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    expect(find.text('26th Oct 2026'),findsOneWidget);
    await tester.tap(find.textContaining('View score breakdown'));
    await tester.pumpAndSettle();
    expect(find.text('Deductions'),findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('26th Oct 2026'),findsOneWidget);
  });
  testWidgets('Compare two habits on a compact screen',(tester)async{
    final repo=InMemoryAppRepository()
      ..habits['a']=sampleHabit(id:'a',title:'Reading')
      ..habits['b']=sampleHabit(id:'b',title:'Walking');
    await pumpApp(tester,repo:repo,location:'/compare');
    tester.view.physicalSize=const Size(360,780);
    await tester.pumpAndSettle();
    expect(find.text('Successful together'),findsOneWidget);
    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(find.text('Best streak'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('Finance and journal filters remain accessible on empty data',(tester)async{
    await pumpApp(tester,location:'/finances');
    await tester.tap(find.text('Ledger'));
    await tester.pumpAndSettle();
    expect(find.text('No transactions for this period.'),findsOneWidget);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notes & journal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(find.text('New note'),findsOneWidget);
  });
}
