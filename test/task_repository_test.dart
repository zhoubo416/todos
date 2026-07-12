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

  test('子任务归属父任务,可查询', () async {
    final pid = await repo.createTask(userId: uid, title: '大任务');
    await repo.createTask(userId: uid, title: '子1', parentId: pid);
    await repo.createTask(userId: uid, title: '子2', parentId: pid);
    final subs = await repo.subtasks(pid).first;
    expect(subs.length, 2);
    final top = await repo.allTopLevel(uid).first;
    expect(top.length, 1);
  });

  test('updateStatus 改状态并 bump updated_at + 置 pending', () async {
    final id = await repo.createTask(userId: uid, title: 'x');
    final before = (await repo.allTopLevel(uid).first).first;
    await Future.delayed(const Duration(milliseconds: 5));
    await repo.updateStatus(id, 'doing');
    final after = (await repo.allTopLevel(uid).first).first;
    expect(after.status, 'doing');
    expect(after.syncStatus, 'pending');
    expect(after.updatedAt.isAfter(before.updatedAt), isTrue);
  });

  test('updateTask 改标题/备注/截止', () async {
    final id = await repo.createTask(userId: uid, title: 'old');
    await repo.updateTask(id, title: 'new', notes: '备注', dueAt: DateTime(2026, 7, 12));
    final t = (await repo.allTopLevel(uid).first).first;
    expect(t.title, 'new');
    expect(t.notes, '备注');
    expect(t.dueAt, DateTime(2026, 7, 12));
  });

  test('softDelete 递归软删所有后代并 bump updated_at', () async {
    final pid = await repo.createTask(userId: uid, title: '父');
    final cid = await repo.createTask(userId: uid, title: '子', parentId: pid);
    await repo.createTask(userId: uid, title: '孙', parentId: cid);

    await repo.softDeleteTask(pid);

    expect((await repo.allTopLevel(uid).first), isEmpty);
    expect((await repo.subtasks(pid).first), isEmpty);
    final all = await repo.debugAllRows(uid);
    expect(all.length, 3);
    for (final t in all) {
      expect(t.deletedAt, isNotNull);
      expect(t.syncStatus, 'pending');
    }
  });
}
