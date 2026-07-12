import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todolist/data/local/app_database.dart';
import 'package:todolist/data/task_repository.dart';

TasksCompanion remoteTask({
  required String id,
  required String userId,
  required String title,
  required DateTime updatedAt,
}) {
  return TasksCompanion(
    id: Value(id),
    userId: Value(userId),
    title: Value(title),
    status: const Value('todo'),
    sortOrder: const Value(0),
    createdAt: Value(updatedAt),
    updatedAt: Value(updatedAt),
    syncStatus: const Value('synced'),
  );
}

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

  test('addComment 追加,按 created_at 升序返回', () async {
    final id = await repo.createTask(userId: uid, title: 't');
    await repo.addComment(taskId: id, userId: uid, content: '第一条');
    await Future.delayed(const Duration(milliseconds: 5));
    await repo.addComment(taskId: id, userId: uid, content: '第二条');
    final list = await repo.comments(id).first;
    expect(list.map((c) => c.content).toList(), ['第一条', '第二条']);
  });

  test('todayTasks 返回今日截止且状态 todo/doing 的任务', () async {
    final today = DateTime.now();
    final t1 = await repo.createTask(userId: uid, title: '今天todo', dueAt: today);
    await repo.createTask(userId: uid, title: '无截止');
    final tDone = await repo.createTask(userId: uid, title: '今天done', dueAt: today);
    await repo.updateStatus(tDone, 'done');

    final list = await repo.todayTasks(uid).first;
    final ids = list.map((t) => t.id).toSet();
    expect(ids.contains(t1), isTrue);
    expect(ids.contains(tDone), isFalse);
    expect(list.length, 1);
  });

  test('doingTasks 返回所有进行中', () async {
    final a = await repo.createTask(userId: uid, title: 'a');
    await repo.updateStatus(a, 'doing');
    await repo.createTask(userId: uid, title: 'b');
    final list = await repo.doingTasks(uid).first;
    expect(list.length, 1);
    expect(list.first.id, a);
  });

  test('pendingTasks 返回所有 pending;markSynced 置 synced', () async {
    final id = await repo.createTask(userId: uid, title: 'x'); // pending
    final pending = await repo.pendingTasks();
    expect(pending.any((t) => t.id == id), isTrue);

    await repo.markTaskSynced(id);
    final after = await repo.pendingTasks();
    expect(after.any((t) => t.id == id), isFalse);
  });

  test('pendingComments 与 markCommentSynced', () async {
    final tid = await repo.createTask(userId: uid, title: 't');
    await repo.addComment(taskId: tid, userId: uid, content: 'c'); // pending
    final pc = await repo.pendingComments();
    expect(pc.length, 1);
    await repo.markCommentSynced(pc.first.id);
    expect((await repo.pendingComments()).isEmpty, isTrue);
  });

  test('upsertRemoteTask 按 LWW 决定是否覆盖本地', () async {
    final id = await repo.createTask(userId: uid, title: '本地');
    final local = (await repo.debugAllRows(uid)).firstWhere((t) => t.id == id);

    // 远端更旧 -> 不覆盖
    await repo.upsertRemoteTask(remoteTask(
        id: id, userId: uid, title: '远端旧',
        updatedAt: local.updatedAt.subtract(const Duration(hours: 1))));
    expect((await repo.debugAllRows(uid)).firstWhere((t) => t.id == id).title, '本地');

    // 远端更新 -> 覆盖,且落库为 synced
    await repo.upsertRemoteTask(remoteTask(
        id: id, userId: uid, title: '远端新',
        updatedAt: local.updatedAt.add(const Duration(hours: 1))));
    final merged = (await repo.debugAllRows(uid)).firstWhere((t) => t.id == id);
    expect(merged.title, '远端新');
    expect(merged.syncStatus, 'synced');
  });
}
