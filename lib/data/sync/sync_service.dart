import 'package:supabase_flutter/supabase_flutter.dart';

import '../task_repository.dart';
import 'row_mapper.dart';
import 'sync_cursor.dart';

class SyncService {
  SyncService({
    required this._repo,
    required this._client,
    SyncCursor? cursor,
  }) : _cursor = cursor ?? SyncCursor();

  final TaskRepository _repo;
  final SupabaseClient _client;
  final SyncCursor _cursor;
  bool _running = false;

  static const _overlap = Duration(minutes: 2);

  Future<void> syncNow() async {
    if (_running) return;
    _running = true;
    try {
      await _pushUp();
      await _pullDown();
    } finally {
      _running = false;
    }
  }

  Future<void> _pushUp() async {
    final tasks = await _repo.pendingTasks();
    for (final t in tasks) {
      await _client.rpc('upsert_task_lww', params: {
        'p_id': t.id,
        'p_user_id': t.userId,
        'p_parent_id': t.parentId,
        'p_title': t.title,
        'p_notes': t.notes,
        'p_status': t.status,
        'p_due_at': t.dueAt?.toUtc().toIso8601String(),
        'p_sort_order': t.sortOrder,
        'p_created_at': t.createdAt.toUtc().toIso8601String(),
        'p_updated_at': t.updatedAt.toUtc().toIso8601String(),
        'p_deleted_at': t.deletedAt?.toUtc().toIso8601String(),
      });
      await _repo.markTaskSynced(t.id);
    }
    final comments = await _repo.pendingComments();
    for (final c in comments) {
      try {
        await _client.from('task_comments').insert(commentToJson(c));
      } on PostgrestException catch (e) {
        if (e.code != '23505') rethrow;
      }
      await _repo.markCommentSynced(c.id);
    }
  }

  Future<void> _pullDown() async {
    await _pullTasks();
    await _pullComments();
  }

  Future<void> _pullTasks() async {
    final since = await _cursor.get('tasks');
    final remote = await _client
        .from('tasks')
        .select()
        .gt('updated_at', since.toIso8601String()) as List<dynamic>;
    DateTime maxSeen = since;
    for (final row in remote) {
      final json = row as Map<String, dynamic>;
      await _repo.upsertRemoteTask(taskFromJson(json));
      final u = DateTime.parse(json['updated_at'] as String).toUtc();
      if (u.isAfter(maxSeen)) maxSeen = u;
    }
    if (maxSeen.isAfter(since)) {
      final next = maxSeen.subtract(_overlap);
      if (next.isAfter(since)) await _cursor.set('tasks', next);
    }
  }

  Future<void> _pullComments() async {
    final since = await _cursor.get('comments');
    final remote = await _client
        .from('task_comments')
        .select()
        .gt('created_at', since.toIso8601String()) as List<dynamic>;
    DateTime maxSeen = since;
    for (final row in remote) {
      final json = row as Map<String, dynamic>;
      await _repo.upsertRemoteComment(commentFromJson(json));
      final u = DateTime.parse(json['created_at'] as String).toUtc();
      if (u.isAfter(maxSeen)) maxSeen = u;
    }
    if (maxSeen.isAfter(since)) {
      final next = maxSeen.subtract(_overlap);
      if (next.isAfter(since)) await _cursor.set('comments', next);
    }
  }
}
