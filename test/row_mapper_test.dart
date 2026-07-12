import 'package:flutter_test/flutter_test.dart';
import 'package:todolist/data/local/app_database.dart';
import 'package:todolist/data/sync/row_mapper.dart';

void main() {
  test('task -> json 用 snake_case 键,时间用ISO8601 UTC', () {
    final t = Task(
      id: 'id1',
      userId: 'u1',
      parentId: 'p1',
      title: '标题',
      notes: '备注',
      status: 'doing',
      dueAt: DateTime.utc(2026, 7, 12, 10),
      sortOrder: 3,
      createdAt: DateTime.utc(2026, 7, 11, 8),
      updatedAt: DateTime.utc(2026, 7, 11, 9),
      deletedAt: null,
      syncStatus: 'pending',
    );
    final j = taskToJson(t);
    expect(j['id'], 'id1');
    expect(j['user_id'], 'u1');
    expect(j['parent_id'], 'p1');
    expect(j['due_at'], '2026-07-12T10:00:00.000Z');
    expect(j['sort_order'], 3);
    expect(j.containsKey('sync_status'), isFalse);
    expect(j['deleted_at'], isNull);
  });

  test('json -> TasksCompanion 解析 snake_case 与时间', () {
    final json = {
      'id': 'id2',
      'user_id': 'u1',
      'parent_id': null,
      'title': 't',
      'notes': null,
      'status': 'todo',
      'due_at': null,
      'sort_order': 0,
      'created_at': '2026-07-11T08:00:00.000Z',
      'updated_at': '2026-07-11T09:30:00.000Z',
      'deleted_at': '2026-07-11T10:00:00.000Z',
    };
    final c = taskFromJson(json);
    expect(c.id.value, 'id2');
    expect(c.status.value, 'todo');
    expect(c.updatedAt.value, DateTime.utc(2026, 7, 11, 9, 30));
    expect(c.deletedAt.value, DateTime.utc(2026, 7, 11, 10));
    expect(c.syncStatus.value, 'synced');
  });
}
