import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'local/app_database.dart';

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
}
