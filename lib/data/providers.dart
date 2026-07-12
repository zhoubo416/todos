import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local/app_database.dart';
import 'sync/sync_service.dart';
import 'task_repository.dart';

final dbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final repoProvider = Provider<TaskRepository>((ref) {
  return TaskRepository(ref.watch(dbProvider));
});

// 当前登录用户 id(离线也从本地 session 拿)
final currentUserIdProvider = Provider<String>((ref) {
  return Supabase.instance.client.auth.currentUser!.id;
});

final todayTasksProvider = StreamProvider.autoDispose((ref) {
  final uid = ref.watch(currentUserIdProvider);
  return ref.watch(repoProvider).todayTasks(uid);
});

final doingTasksProvider = StreamProvider.autoDispose((ref) {
  final uid = ref.watch(currentUserIdProvider);
  return ref.watch(repoProvider).doingTasks(uid);
});

final todoTasksProvider = StreamProvider.autoDispose((ref) {
  final uid = ref.watch(currentUserIdProvider);
  return ref.watch(repoProvider).todoTasks(uid);
});

final topLevelTasksProvider = StreamProvider.autoDispose((ref) {
  final uid = ref.watch(currentUserIdProvider);
  return ref.watch(repoProvider).allTopLevel(uid);
});

final taskProvider =
    StreamProvider.autoDispose.family<Task?, String>((ref, id) {
  return ref.watch(repoProvider).watchTask(id);
});

final subtasksProvider =
    StreamProvider.autoDispose.family<List<Task>, String>((ref, parentId) {
  return ref.watch(repoProvider).subtasks(parentId);
});

final commentsProvider =
    StreamProvider.autoDispose.family<List<TaskComment>, String>((ref, taskId) {
  return ref.watch(repoProvider).comments(taskId);
});

final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    repo: ref.watch(repoProvider),
    client: Supabase.instance.client,
  );
});
