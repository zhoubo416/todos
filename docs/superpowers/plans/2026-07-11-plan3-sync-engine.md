# 计划 3:同步引擎(双向同步 / LWW / 软删除传播)

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让本地 Drift 库与 Supabase 云端双向同步:上行推送本地 `pending` 变更,下行拉取云端更新;`tasks` 用 `updated_at` 做最后写入胜出(LWW),软删除(`deleted_at`)作为普通更新随同步传播;`task_comments` 纯追加,按 `created_at` 只拉新。同步在 App 启动、网络恢复、手动下拉刷新时触发。

**Architecture:** 新增 `SyncService`,依赖 `AppDatabase` 与 Supabase 客户端。上行:查本地 `sync_status='pending'` 的行,upsert 到云端(客户端写入的 `updated_at`/`deleted_at` 原样带上,服务端不覆盖——RLS 与表定义已保证无触发器),成功后本地置 `synced`。下行:记录上次同步水位(`last_pulled_at`,存 SharedPreferences),拉取云端 `updated_at > 水位` 的 tasks 与 `created_at > 水位` 的 comments,按 LWW 合并进本地。用 `connectivity_plus` 监听网络恢复。同步冲突与合并逻辑集中在 `SyncMerger`(纯函数,便于单测)。

**Tech Stack:** 计划1/2 基础上新增 supabase_flutter(已装)、connectivity_plus、shared_preferences。

参考设计文档:`docs/superpowers/specs/2026-07-11-todolist-design.md`(§7 离线优先与同步)

前置:计划1、计划2 已完成(认证 + 本地库 + 写操作已置 `pending`)。

---

## Chunk 1: 依赖与序列化

### Task 1: 添加依赖

**Files:**
- Modify: `pubspec.yaml`

- [ ] **Step 1: 添加**

```bash
flutter pub add connectivity_plus shared_preferences
```

- [ ] **Step 2: 验证**

Run: `flutter pub get`
Expected: `Got dependencies!`

- [ ] **Step 3: 提交**

```bash
git add pubspec.yaml pubspec.lock
git commit -m "chore: 添加 connectivity_plus/shared_preferences"
```

### Task 2: 行 ↔ JSON 映射(与云端列名对齐)

云端列名是 snake_case(`user_id`、`parent_id`、`due_at`、`sort_order`、`created_at`、`updated_at`、`deleted_at`),Drift 生成的 Dart 字段是 camelCase。需要显式映射,TDD。

**Files:**
- Create: `lib/data/sync/row_mapper.dart`
- Test: `test/row_mapper_test.dart`

- [ ] **Step 1: 写失败测试**

创建 `test/row_mapper_test.dart`:

```dart
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:todolist/data/local/app_database.dart';
import 'package:todolist/data/sync/row_mapper.dart';

void main() {
  test('task -> json 用 snake_case 键,时间用 ISO8601 UTC', () {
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
    expect(j.containsKey('sync_status'), isFalse); // 同步字段不上传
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
    expect(c.syncStatus.value, 'synced'); // 下行落库即 synced
  });
}
```

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/row_mapper_test.dart`
Expected: 编译失败(row_mapper 不存在)。

- [ ] **Step 3: 实现映射**

创建 `lib/data/sync/row_mapper.dart`:

```dart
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
      // 不含 sync_status(本地字段,云端无此列)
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
```

- [ ] **Step 4: 运行确认通过**

Run: `flutter test test/row_mapper_test.dart`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add lib/data/sync/row_mapper.dart test/row_mapper_test.dart
git commit -m "feat(sync): 行与云端 JSON 双向映射"
```

---

## Chunk 2: LWW 合并逻辑(纯函数 + 单测)

### Task 3: SyncMerger.mergeTask — LWW 决策

把"云端来的 task 是否应覆盖本地"抽成纯函数,便于单测,不碰数据库。

**Files:**
- Create: `lib/data/sync/sync_merger.dart`
- Test: `test/sync_merger_test.dart`

- [ ] **Step 1: 写失败测试**

创建 `test/sync_merger_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:todolist/data/sync/sync_merger.dart';

void main() {
  final t0 = DateTime.utc(2026, 7, 11, 8);
  final t1 = DateTime.utc(2026, 7, 11, 9);

  test('本地不存在该行时,应接受远端', () {
    expect(shouldAcceptRemote(localUpdatedAt: null, remoteUpdatedAt: t0), isTrue);
  });

  test('远端更新时间更新时,接受远端(LWW)', () {
    expect(shouldAcceptRemote(localUpdatedAt: t0, remoteUpdatedAt: t1), isTrue);
  });

  test('本地更新时间更新或相等时,拒绝远端', () {
    expect(shouldAcceptRemote(localUpdatedAt: t1, remoteUpdatedAt: t0), isFalse);
    expect(shouldAcceptRemote(localUpdatedAt: t0, remoteUpdatedAt: t0), isFalse);
  });
}
```

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/sync_merger_test.dart`
Expected: 编译失败。

- [ ] **Step 3: 实现**

创建 `lib/data/sync/sync_merger.dart`:

```dart
// LWW: 仅当远端 updated_at 严格晚于本地时才接受远端覆盖。
// 相等时保留本地(避免无意义写入,也让本地未推送的同刻改动优先)。
bool shouldAcceptRemote({
  required DateTime? localUpdatedAt,
  required DateTime remoteUpdatedAt,
}) {
  if (localUpdatedAt == null) return true;
  return remoteUpdatedAt.isAfter(localUpdatedAt);
}
```

- [ ] **Step 4: 运行确认通过**

Run: `flutter test test/sync_merger_test.dart`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add lib/data/sync/sync_merger.dart test/sync_merger_test.dart
git commit -m "feat(sync): LWW 合并决策纯函数"
```

---

## Chunk 3: SyncService — 上行/下行/水位

### Task 4: 同步水位存取

**Files:**
- Create: `lib/data/sync/sync_cursor.dart`
- Test: `test/sync_cursor_test.dart`

- [ ] **Step 1: 写失败测试**

创建 `test/sync_cursor_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:todolist/data/sync/sync_cursor.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('无水位时返回 epoch;写入后可读回', () async {
    final c = SyncCursor();
    final initial = await c.lastPulledAt();
    expect(initial, DateTime.fromMillisecondsSinceEpoch(0, isUtc: true));

    final ts = DateTime.utc(2026, 7, 11, 12);
    await c.setLastPulledAt(ts);
    expect(await c.lastPulledAt(), ts);
  });
}
```

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/sync_cursor_test.dart`
Expected: 编译失败。

- [ ] **Step 3: 实现**

创建 `lib/data/sync/sync_cursor.dart`:

```dart
import 'package:shared_preferences/shared_preferences.dart';

class SyncCursor {
  static const _key = 'last_pulled_at';

  Future<DateTime> lastPulledAt() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_key);
    if (ms == null) {
      return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    }
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  Future<void> setLastPulledAt(DateTime ts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key, ts.toUtc().millisecondsSinceEpoch);
  }
}
```

- [ ] **Step 4: 运行确认通过**

Run: `flutter test test/sync_cursor_test.dart`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add lib/data/sync/sync_cursor.dart test/sync_cursor_test.dart
git commit -m "feat(sync): 同步水位持久化"
```

### Task 5: 本地待推送查询与状态标记(Repository 扩展)

**Files:**
- Modify: `lib/data/task_repository.dart`
- Test: `test/task_repository_test.dart`(追加)

- [ ] **Step 1: 追加失败测试**

在 `test/task_repository_test.dart` 追加:

```dart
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
    final id = await repo.createTask(userId: uid, title: '本地'); // updated_at≈now, pending
    final local = (await repo.debugAllRows(uid)).firstWhere((t) => t.id == id);

    // 远端更旧 -> 不覆盖
    await repo.upsertRemoteTask(TasksCompanionForTest.of(
        id: id, userId: uid, title: '远端旧',
        updatedAt: local.updatedAt.subtract(const Duration(hours: 1))));
    expect((await repo.debugAllRows(uid)).firstWhere((t) => t.id == id).title, '本地');

    // 远端更新 -> 覆盖,且落库为 synced
    await repo.upsertRemoteTask(TasksCompanionForTest.of(
        id: id, userId: uid, title: '远端新',
        updatedAt: local.updatedAt.add(const Duration(hours: 1))));
    final merged = (await repo.debugAllRows(uid)).firstWhere((t) => t.id == id);
    expect(merged.title, '远端新');
    expect(merged.syncStatus, 'synced');
  });
```

> 说明:`TasksCompanionForTest.of(...)` 是测试辅助构造器,在实现步骤里一并给出(放在 row_mapper 或测试内联)。若嫌复杂,可直接在测试里构造 `TasksCompanion`。下方实现步骤给出 `upsertRemoteTask(TasksCompanion)` 签名,测试改为直接传 `TasksCompanion(...)` 亦可。

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/task_repository_test.dart`
Expected: FAIL。

- [ ] **Step 3: 实现 Repository 扩展**

在 `TaskRepository` 追加(注意:测试中的 `TasksCompanionForTest.of` 简化为直接使用 `TasksCompanion`;实现只需下列方法):

```dart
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

  // 下行:按 LWW 合并远端 task(companion 需含 id、updatedAt)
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

  // 下行:评论只追加,存在即跳过
  Future<void> upsertRemoteComment(TaskCommentsCompanion remote) async {
    final id = remote.id.value;
    final existing = await (_db.select(_db.taskComments)
          ..where((c) => c.id.equals(id)))
        .getSingleOrNull();
    if (existing != null) return;
    await _db.into(_db.taskComments).insert(remote);
  }
```

并在文件顶部 `import 'sync/sync_merger.dart';`。

> 关于测试里的 `TasksCompanionForTest.of`:实际实现无需该类。请把测试中的调用改写为直接构造 `TasksCompanion(id: Value(id), userId: Value(uid), title: Value('远端旧'), status: const Value('todo'), sortOrder: const Value(0), createdAt: Value(...), updatedAt: Value(...), syncStatus: const Value('synced'))`。为保持测试可读,可在测试文件顶部写一个本地 helper 函数 `TasksCompanion remoteTask({...})` 生成它。

- [ ] **Step 4: 修订测试为直接构造 companion**

把 Step 1 中 `TasksCompanionForTest.of(...)` 替换为测试文件内的 helper:

```dart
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
```

并把两处调用改为 `repo.upsertRemoteTask(remoteTask(id: id, userId: uid, title: '远端旧', updatedAt: ...))`。测试顶部需 `import 'package:drift/drift.dart' show Value;` 与 `import 'package:todolist/data/local/app_database.dart';`。

- [ ] **Step 5: 运行确认通过**

Run: `flutter test test/task_repository_test.dart`
Expected: PASS(全部)。

- [ ] **Step 6: 提交**

```bash
git add lib/data/task_repository.dart test/task_repository_test.dart
git commit -m "feat(repo): 待推送查询、同步标记与 LWW 下行合并"
```

### Task 6: SyncService 编排上行 + 下行

**Files:**
- Create: `lib/data/sync/sync_service.dart`

- [ ] **Step 1: 实现 SyncService**

创建 `lib/data/sync/sync_service.dart`。上行 upsert 到云端;下行拉 `updated_at > 水位` 的 tasks 与 `created_at > 水位` 的 comments;更新水位为本次拉到的最大时间戳。

```dart
import 'package:supabase_flutter/supabase_flutter.dart';

import '../task_repository.dart';
import 'row_mapper.dart';
import 'sync_cursor.dart';

class SyncService {
  SyncService({
    required TaskRepository repo,
    required SupabaseClient client,
    SyncCursor? cursor,
  })  : _repo = repo,
        _client = client,
        _cursor = cursor ?? SyncCursor();

  final TaskRepository _repo;
  final SupabaseClient _client;
  final SyncCursor _cursor;
  bool _running = false;

  // 完整一轮:先上行再下行。并发保护,避免多个触发点叠加。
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
      await _client.from('tasks').upsert(taskToJson(t));
      await _repo.markTaskSynced(t.id);
    }
    final comments = await _repo.pendingComments();
    for (final c in comments) {
      await _client.from('task_comments').upsert(commentToJson(c));
      await _repo.markCommentSynced(c.id);
    }
  }

  Future<void> _pullDown() async {
    final since = await _cursor.lastPulledAt();
    final sinceIso = since.toIso8601String();
    DateTime maxSeen = since;

    final remoteTasks = await _client
        .from('tasks')
        .select()
        .gt('updated_at', sinceIso) as List<dynamic>;
    for (final row in remoteTasks) {
      final json = row as Map<String, dynamic>;
      await _repo.upsertRemoteTask(taskFromJson(json));
      final u = DateTime.parse(json['updated_at'] as String).toUtc();
      if (u.isAfter(maxSeen)) maxSeen = u;
    }

    final remoteComments = await _client
        .from('task_comments')
        .select()
        .gt('created_at', sinceIso) as List<dynamic>;
    for (final row in remoteComments) {
      final json = row as Map<String, dynamic>;
      await _repo.upsertRemoteComment(commentFromJson(json));
      final u = DateTime.parse(json['created_at'] as String).toUtc();
      if (u.isAfter(maxSeen)) maxSeen = u;
    }

    if (maxSeen.isAfter(since)) {
      await _cursor.setLastPulledAt(maxSeen);
    }
  }
}
```

> 设计说明:RLS 保证 `select()` 只返回当前用户的行,无需在查询里再加 `user_id` 过滤。上行 upsert 也受 RLS 约束(只能写自己的行)。`updated_at`/`deleted_at` 由客户端 JSON 显式带入,云端表无触发器覆盖(计划1 已确认),LWW 成立。

- [ ] **Step 2: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 3: 提交**

```bash
git add lib/data/sync/sync_service.dart
git commit -m "feat(sync): SyncService 上行/下行编排"
```

---

## Chunk 4: 触发时机接线 + 手动验证

### Task 7: providers 接入 SyncService 与触发

**Files:**
- Modify: `lib/data/providers.dart`
- Modify: `lib/home/today_page.dart`(下拉刷新 + 启动触发 + 同步指示)

- [ ] **Step 1: 加 sync provider**

在 `lib/data/providers.dart` 追加:

```dart
import 'package:supabase_flutter/supabase_flutter.dart';
import 'sync/sync_service.dart';

final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    repo: ref.watch(repoProvider),
    client: Supabase.instance.client,
  );
});
```

(若文件已 import supabase_flutter,勿重复。)

- [ ] **Step 2: 启动即同步 + 网络恢复同步**

创建 `lib/data/sync/sync_starter.dart`,封装启动与网络监听:

```dart
import 'package:connectivity_plus/connectivity_plus.dart';
import 'sync_service.dart';

class SyncStarter {
  SyncStarter(this._sync);
  final SyncService _sync;

  void start() {
    // 启动即尝试一次
    _sync.syncNow();
    // 网络恢复时再同步
    Connectivity().onConnectivityChanged.listen((results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online) _sync.syncNow();
    });
  }
}
```

- [ ] **Step 3: 在今日首页启动同步 + 下拉刷新**

修改 `lib/home/today_page.dart`:
1. 顶部 import providers 已有;增加 `import '../data/sync/sync_starter.dart';`。
2. 把 `TodayPage` 改为 `ConsumerStatefulWidget`,在 `initState` 里:
```dart
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SyncStarter(ref.read(syncServiceProvider)).start();
    });
  }
```
3. 把 body 的 `ListView(...)` 包一层 `RefreshIndicator`:
```dart
      body: RefreshIndicator(
        onRefresh: () => ref.read(syncServiceProvider).syncNow(),
        child: ListView( ... 原内容 ... ),
      ),
```

> 注意:`ListView` 需保证可滚动以触发下拉(内容少时加 `physics: const AlwaysScrollableScrollPhysics()`)。

- [ ] **Step 4: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 5: 提交**

```bash
git add lib/data/providers.dart lib/data/sync/sync_starter.dart lib/home/today_page.dart
git commit -m "feat(sync): 启动/网络恢复/下拉刷新触发同步"
```

### Task 8: 全量测试 + 端到端手动验证

- [ ] **Step 1: 跑全部单元测试**

Run: `flutter test`
Expected: 全部 PASS。

- [ ] **Step 2: 单设备上行验证**

`flutter run -d macos` → 登录 → 建几个任务、改状态、加评论 → 下拉刷新。
在 Supabase 控制台 SQL Editor:
```sql
select id, title, status, updated_at, deleted_at from public.tasks order by updated_at desc limit 10;
select id, content, created_at from public.task_comments order by created_at desc limit 10;
```
Expected: 本地建的任务/评论已出现在云端,`updated_at` 与本地一致(客户端写入未被覆盖)。

- [ ] **Step 3: 下行验证(第二端)**

在 iOS 模拟器 `flutter run -d iphone` 用**同一账号**登录 → 下拉刷新。
Expected: macOS 建的任务出现在 iOS。

- [ ] **Step 4: 软删除传播验证**

在 macOS 删除一个任务(连带子任务)→ 下拉刷新 → 切到 iOS 下拉刷新。
Expected: 该任务及子任务在 iOS 也消失(`deleted_at` 随下行传播,查询过滤掉)。

- [ ] **Step 5: LWW 验证**

两端都下拉到同一任务。iOS 改标题为 A(不同步),macOS 改标题为 B 并下拉刷新上行;之后 iOS 下拉刷新。
Expected: 最终以 `updated_at` 更晚的一次为准,两端一致(演示 LWW,较早改动被覆盖)。

- [ ] **Step 6: 离线可用验证**

断网(关 Wi‑Fi)→ 建任务、改状态(应正常,走本地)→ 恢复网络 → 观察自动同步(网络恢复触发)。
Expected: 离线操作无阻塞;联网后本地 `pending` 变更自动上行到云端。

> 完成本计划后,App 具备离线优先 + 多设备双向同步能力。下一步进入计划4(AI 拆解)。
