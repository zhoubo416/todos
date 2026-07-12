import 'package:drift/drift.dart';
import '../local/app_database.dart';

String? _iso(DateTime? d) => d?.toUtc().toIso8601String();
DateTime? _parse(String? s) => s == null ? null : DateTime.parse(s).toUtc();

Map<String, dynamic> taskToJson(Task t) => {
      'id': t.id,
      'user_id': t.userId,
      'parent_id': t.parentId,
      'title': t.title,
      'notes': t.notes,
      'status': t.status,
      'due_at': _iso(t.dueAt),
      'sort_order': t.sortOrder,
      'created_at': _iso(t.createdAt),
      'updated_at': _iso(t.updatedAt),
      'deleted_at': _iso(t.deletedAt),
    };

TasksCompanion taskFromJson(Map<String, dynamic> j) => TasksCompanion(
      id: Value(j['id'] as String),
      userId: Value(j['user_id'] as String),
      parentId: Value(j['parent_id'] as String?),
      title: Value(j['title'] as String),
      notes: Value(j['notes'] as String?),
      status: Value(j['status'] as String),
      dueAt: Value(_parse(j['due_at'] as String?)),
      sortOrder: Value((j['sort_order'] as num).toInt()),
      createdAt: Value(_parse(j['created_at'] as String?)!),
      updatedAt: Value(_parse(j['updated_at'] as String?)!),
      deletedAt: Value(_parse(j['deleted_at'] as String?)),
      syncStatus: const Value('synced'),
    );

Map<String, dynamic> commentToJson(TaskComment c) => {
      'id': c.id,
      'task_id': c.taskId,
      'user_id': c.userId,
      'content': c.content,
      'created_at': _iso(c.createdAt),
    };

TaskCommentsCompanion commentFromJson(Map<String, dynamic> j) =>
    TaskCommentsCompanion(
      id: Value(j['id'] as String),
      taskId: Value(j['task_id'] as String),
      userId: Value(j['user_id'] as String),
      content: Value(j['content'] as String),
      createdAt: Value(_parse(j['created_at'] as String?)!),
      syncStatus: const Value('synced'),
    );
