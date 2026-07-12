import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'local/app_database.dart';
import 'sync/sync_merger.dart';

class TaskRepository {
  TaskRepository(this._db);
  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<String> createTask({
    required String userId,
    required String title,
    String? parentId,
    String? notes,
    DateTime? dueAt,
  }) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    final siblingsMax = await (_db.selectOnly(_db.tasks)
          ..addColumns([_db.tasks.sortOrder.max()])
          ..where(_parentEq(parentId) & _db.tasks.userId.equals(userId)))
        .map((r) => r.read(_db.tasks.sortOrder.max()))
        .getSingleOrNull();
    final nextOrder = (siblingsMax ?? -1) + 1;

    await _db.into(_db.tasks).insert(TasksCompanion.insert(
          id: id,
          userId: userId,
          parentId: Value(parentId),
          title: title,
          notes: Value(notes),
          dueAt: Value(dueAt),
          sortOrder: Value(nextOrder),
          createdAt: now,
          updatedAt: now,
        ));
    return id;
  }

  Expression<bool> _parentEq(String? parentId) => parentId == null
      ? _db.tasks.parentId.isNull()
      : _db.tasks.parentId.equals(parentId);

  Stream<List<Task>> allTopLevel(String userId) {
    return (_db.select(_db.tasks)
          ..where((t) =>
              t.userId.equals(userId) &
              t.parentId.isNull() &
              t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .watch();
  }

  Stream<List<Task>> subtasks(String parentId) {
    return (_db.select(_db.tasks)
          ..where((t) => t.parentId.equals(parentId) & t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .watch();
  }

  Future<void> updateStatus(String id, String status) async {
    await (_db.update(_db.tasks)..where((t) => t.id.equals(id))).write(
      TasksCompanion(
        status: Value(status),
        updatedAt: Value(DateTime.now()),
        syncStatus: const Value('pending'),
      ),
    );
  }

  // 全字段覆盖式更新(非部分补丁):title 传 null 时保持不变(标题必填,不可清空);
  // notes / dueAt 按传入值写入,传 null 即清空。调用方应提供表单当前的完整字段。
  Future<void> updateTask(
    String id, {
    String? title,
    String? notes,
    DateTime? dueAt,
  }) async {
    await (_db.update(_db.tasks)..where((t) => t.id.equals(id))).write(
      TasksCompanion(
        title: title == null ? const Value.absent() : Value(title),
        notes: Value(notes),
        dueAt: Value(dueAt),
        updatedAt: Value(DateTime.now()),
        syncStatus: const Value('pending'),
      ),
    );
  }

  Future<void> softDeleteTask(String id) async {
    final ts = DateTime.now();
    await _db.transaction(() async {
      final toDelete = <String>[];
      final visited = <String>{};  // 防御性:即便 parent_id 出现环也不会死循环
      final queue = <String>[id];
      while (queue.isNotEmpty) {
        final current = queue.removeLast();
        if (!visited.add(current)) continue;
        toDelete.add(current);
        final children = await (_db.select(_db.tasks)
              ..where((t) => t.parentId.equals(current) & t.deletedAt.isNull()))
            .get();
        queue.addAll(children.map((c) => c.id));
      }
      for (final tid in toDelete) {
        await (_db.update(_db.tasks)..where((t) => t.id.equals(tid))).write(
          TasksCompanion(
            deletedAt: Value(ts),
            updatedAt: Value(ts),
            syncStatus: const Value('pending'),
          ),
        );
      }
    });
  }

  Future<List<Task>> debugAllRows(String userId) {
    return (_db.select(_db.tasks)..where((t) => t.userId.equals(userId))).get();
  }

  Future<void> addComment({
    required String taskId,
    required String userId,
    required String content,
  }) async {
    await _db.into(_db.taskComments).insert(TaskCommentsCompanion.insert(
          id: _uuid.v4(),
          taskId: taskId,
          userId: userId,
          content: content,
          createdAt: DateTime.now(),
        ));
  }

  Stream<List<TaskComment>> comments(String taskId) {
    return (_db.select(_db.taskComments)
          ..where((c) => c.taskId.equals(taskId))
          ..orderBy([(c) => OrderingTerm.asc(c.createdAt)]))
        .watch();
  }

  Stream<List<Task>> todayTasks(String userId) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));
    return (_db.select(_db.tasks)
          ..where((t) =>
              t.userId.equals(userId) &
              t.deletedAt.isNull() &
              t.status.isIn(['todo', 'doing']) &
              t.dueAt.isBiggerOrEqualValue(start) &
              t.dueAt.isSmallerThanValue(end))
          ..orderBy([(t) => OrderingTerm.asc(t.dueAt)]))
        .watch();
  }

  Stream<List<Task>> doingTasks(String userId) {
    return (_db.select(_db.tasks)
          ..where((t) =>
              t.userId.equals(userId) &
              t.deletedAt.isNull() &
              t.status.equals('doing'))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .watch();
  }

  Stream<List<Task>> todoTasks(String userId) {
    return (_db.select(_db.tasks)
          ..where((t) =>
              t.userId.equals(userId) &
              t.deletedAt.isNull() &
              t.status.equals('todo'))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }

  Stream<Task?> watchTask(String id) {
    return (_db.select(_db.tasks)..where((t) => t.id.equals(id)))
        .watchSingleOrNull();
  }

  Future<List<Task>> pendingTasks() {
    return (_db.select(_db.tasks)
          ..where((t) => t.syncStatus.equals('pending')))
        .get();
  }

  Future<List<TaskComment>> pendingComments() {
    return (_db.select(_db.taskComments)
          ..where((c) => c.syncStatus.equals('pending')))
        .get();
  }

  Future<void> markTaskSynced(String id) async {
    await (_db.update(_db.tasks)..where((t) => t.id.equals(id)))
        .write(const TasksCompanion(syncStatus: Value('synced')));
  }

  Future<void> markCommentSynced(String id) async {
    await (_db.update(_db.taskComments)..where((c) => c.id.equals(id)))
        .write(const TaskCommentsCompanion(syncStatus: Value('synced')));
  }

  Future<void> upsertRemoteTask(TasksCompanion remote) async {
    final id = remote.id.value;
    final existing = await (_db.select(_db.tasks)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    final accept = shouldAcceptRemote(
      localUpdatedAt: existing?.updatedAt,
      remoteUpdatedAt: remote.updatedAt.value,
    );
    if (!accept) return;
    await _db.into(_db.tasks).insertOnConflictUpdate(remote);
  }

  Future<void> upsertRemoteComment(TaskCommentsCompanion remote) async {
    final id = remote.id.value;
    final existing = await (_db.select(_db.taskComments)
          ..where((c) => c.id.equals(id)))
        .getSingleOrNull();
    if (existing != null) return;
    await _db.into(_db.taskComments).insert(remote);
  }
}
