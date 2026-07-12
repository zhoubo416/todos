import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todolist/data/sync/sync_cursor.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('无水位时返回 epoch;不同 key 相互独立', () async {
    final c = SyncCursor();
    final epoch = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    expect(await c.get('tasks'), epoch);
    expect(await c.get('comments'), epoch);

    final ts = DateTime.utc(2026, 7, 11, 12);
    await c.set('tasks', ts);
    expect(await c.get('tasks'), ts);
    expect(await c.get('comments'), epoch);
  });
}
