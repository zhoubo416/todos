import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todolist/data/local/app_database.dart';
import 'package:todolist/data/task_repository.dart';

void main() {
  late AppDatabase db;
  late TaskRepository repo;
  const uid = 'user-1';

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = TaskRepository(db);
  });

  tearDown(() async => db.close());

  test('createTask 插入一条 pending 顶级任务', () async {
    final id = await repo.createTask(userId: uid, title: '写周报');
    final tasks = await repo.allTopLevel(uid).first;
    expect(tasks.length, 1);
    expect(tasks.first.title, '写周报');
    expect(tasks.first.status, 'todo');
    expect(tasks.first.syncStatus, 'pending');
    expect(tasks.first.parentId, isNull);
    expect(id, isNotEmpty);
  });
}
