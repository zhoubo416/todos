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
}
