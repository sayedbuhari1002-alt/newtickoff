import 'package:flutter_test/flutter_test.dart';
import 'package:tickoff_replacement/core/utils/date_utils.dart';
import 'package:tickoff_replacement/domain/models/models.dart';
import '../support/test_helpers.dart';
import '../support/in_memory_repository.dart';

void main() {
  testWidgets('Dashboard hides completed work, preserves counts and runs cleanup on launch', (tester) async {
    final repo = InMemoryAppRepository();
    final start = addDays(kToday, -100);
    for (final days in [0, 5, 60]) {
      final id = 'Completed $days days ago';
      repo.tasks[id] = Task(id:id, title:id, createdAt:start, updatedAt:start,
        scheduledDate:kToday, isCompleted:true, completedAt:addDays(kToday,-days));
    }
    await pumpApp(tester,repo:repo);
    expect(find.text('Completed 0 days ago'),findsNothing);
    expect(find.text('Completed 5 days ago'),findsNothing);
    expect(find.text('1 of 1'),findsOneWidget);
    expect(repo.tasks.keys,unorderedEquals(['Completed 0 days ago','Completed 5 days ago']));
    expect(repo.taskActivities.values.where((e)=>e.eventType=='task_completed'),hasLength(1));
  });
}
