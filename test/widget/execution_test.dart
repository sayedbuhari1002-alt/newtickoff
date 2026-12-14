import 'package:flutter_test/flutter_test.dart';
import '../support/test_helpers.dart';
void main(){
  testWidgets('Insights and weekly settings work without existing sessions',(tester)async{
    await pumpApp(tester,location:'/execution');
    expect(find.text('Saved focus time'),findsOneWidget);
    await tester.tap(find.byTooltip('Weekly targets'));
    await tester.pumpAndSettle();
    expect(find.text('Monday'),findsOneWidget);
    expect(find.text('Save weekly targets'),findsOneWidget);
  });
  testWidgets('Backup requires confirmation before export',(tester)async{
    await pumpApp(tester,location:'/backup');
    await tester.tap(find.text('Export encrypted backup'));
    await tester.pumpAndSettle();
    expect(find.textContaining('12 characters'),findsOneWidget);
  });
}
