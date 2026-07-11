# 计划 2:本地 Drift 库 + 离线 CRUD + 今日首页

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 用本地 Drift(SQLite)库实现一个**纯离线**可用的待办 App:任务/子任务/评论的增删改查、四态状态切换(含平台差异化手势)、今日汇总首页、全部任务页、任务详情页。本计划不接同步(计划3)、不接 AI(计划4)。

**Architecture:** 本地表结构对齐设计文档 §4,`tasks` 额外带 `sync_status` 字段(本计划全部置 `pending`,为计划3铺路)。数据访问集中在一个 `TaskRepository`,对 UI 暴露 Stream(响应式刷新)与命令方法。UI 用 Riverpod 管理状态。UUID 由客户端生成(`uuid` 包)。软删除靠应用层级联(软删父任务同时递归软删子任务并 bump `updated_at`)。

**Tech Stack:** Flutter 3.44 / Dart 3.12,drift + drift_flutter + sqlite3_flutter_libs,build_runner + drift_dev(代码生成),path_provider,uuid,flutter_riverpod,intl(日期格式化)。

参考设计文档:`docs/superpowers/specs/2026-07-11-todolist-design.md`(§4 数据模型、§5 界面、§10 YAGNI)

前置:计划1 已完成(工程、认证、`main.dart` 已初始化 Supabase)。

---

## Chunk 1: 依赖与 Drift 数据库定义

### Task 1: 添加依赖

**Files:**
- Modify: `pubspec.yaml`

- [ ] **Step 1: 添加运行时与开发依赖**

```bash
flutter pub add drift drift_flutter sqlite3_flutter_libs path_provider uuid flutter_riverpod intl
flutter pub add --dev drift_dev build_runner
```

- [ ] **Step 2: 验证**

Run: `flutter pub get`
Expected: `Got dependencies!`,无版本冲突。

- [ ] **Step 3: 提交**

```bash
git add pubspec.yaml pubspec.lock
git commit -m "chore: 添加 drift/riverpod/uuid 等依赖"
```

### Task 2: 定义本地表与数据库类

**Files:**
- Create: `lib/data/local/tables.dart`
- Create: `lib/data/local/app_database.dart`

- [ ] **Step 1: 定义表**

创建 `lib/data/local/tables.dart`。UUID 主键存为 text,时间存为 DateTime,状态与 sync_status 存为 text。

```dart
import 'package:drift/drift.dart';

// 状态枚举字符串: todo / doing / done / cancelled
// 同步状态字符串: synced / pending
class Tasks extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get parentId => text().nullable()();
  TextColumn get title => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get status => text().withDefault(const Constant('todo'))();
  DateTimeColumn get dueAt => dateTime().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();

  @override
  Set<Column> get primaryKey => {id};
}

class TaskComments extends Table {
  TextColumn get id => text()();
  TextColumn get taskId => text()();
  TextColumn get userId => text()();
  TextColumn get content => text()();
  DateTimeColumn get createdAt => dateTime()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('pending'))();

  @override
  Set<Column> get primaryKey => {id};
}
```

- [ ] **Step 2: 定义数据库类**

创建 `lib/data/local/app_database.dart`:

```dart
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [Tasks, TaskComments])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openConnection());

  @override
  int get schemaVersion => 1;

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'todolist',
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
      ),
    );
  }
}
```

- [ ] **Step 3: 生成代码**

Run: `dart run build_runner build --delete-conflicting-outputs`
Expected: 生成 `lib/data/local/app_database.g.dart`,无报错。

- [ ] **Step 4: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 5: 提交**

```bash
git add lib/data/local/tables.dart lib/data/local/app_database.dart lib/data/local/app_database.g.dart
git commit -m "feat(db): 定义本地 Drift 表与数据库类"
```

---

## Chunk 2: TaskRepository — CRUD、查询与级联软删除(含单元测试)

本 Chunk 全程 TDD。Drift 可用内存数据库 `NativeDatabase.memory()` 做快速单元测试。

### Task 3: Repository 骨架与"创建任务"

**Files:**
- Create: `lib/data/task_repository.dart`
- Test: `test/task_repository_test.dart`

- [ ] **Step 1: 写失败测试**

创建 `test/task_repository_test.dart`:

```dart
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
```

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/task_repository_test.dart`
Expected: 编译失败(TaskRepository 不存在)。

- [ ] **Step 3: 最小实现**

创建 `lib/data/task_repository.dart`:

```dart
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
    // sort_order = 同级当前最大值 + 1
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

  // 顶级任务(未删除),按 sort_order 升序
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
```

- [ ] **Step 4: 运行确认通过**

Run: `flutter test test/task_repository_test.dart`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add lib/data/task_repository.dart test/task_repository_test.dart
git commit -m "feat(repo): createTask 与顶级任务查询"
```

### Task 4: 子任务查询、状态更新、编辑

**Files:**
- Modify: `lib/data/task_repository.dart`
- Test: `test/task_repository_test.dart`

- [ ] **Step 1: 追加失败测试**

在 `test/task_repository_test.dart` 的 `main()` 内追加:

```dart
  test('子任务归属父任务,可查询', () async {
    final pid = await repo.createTask(userId: uid, title: '大任务');
    await repo.createTask(userId: uid, title: '子1', parentId: pid);
    await repo.createTask(userId: uid, title: '子2', parentId: pid);
    final subs = await repo.subtasks(pid).first;
    expect(subs.length, 2);
    // 顶级列表不含子任务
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
```

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/task_repository_test.dart`
Expected: FAIL(subtasks/updateStatus/updateTask 未定义)。

- [ ] **Step 3: 实现**

在 `TaskRepository` 内追加:

```dart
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
```

- [ ] **Step 4: 运行确认通过**

Run: `flutter test test/task_repository_test.dart`
Expected: PASS(全部用例)。

- [ ] **Step 5: 提交**

```bash
git add lib/data/task_repository.dart test/task_repository_test.dart
git commit -m "feat(repo): 子任务查询、状态与字段更新"
```

### Task 5: 级联软删除

**Files:**
- Modify: `lib/data/task_repository.dart`
- Test: `test/task_repository_test.dart`

- [ ] **Step 1: 追加失败测试**

```dart
  test('softDelete 递归软删所有后代并 bump updated_at', () async {
    final pid = await repo.createTask(userId: uid, title: '父');
    final cid = await repo.createTask(userId: uid, title: '子', parentId: pid);
    await repo.createTask(userId: uid, title: '孙', parentId: cid);

    await repo.softDeleteTask(pid);

    // 顶级列表为空
    expect((await repo.allTopLevel(uid).first), isEmpty);
    // 子任务列表也为空(已软删)
    expect((await repo.subtasks(pid).first), isEmpty);
    // 直接查底层,确认三条都被标记 deleted 且 pending
    final all = await repo.debugAllRows(uid);
    expect(all.length, 3);
    for (final t in all) {
      expect(t.deletedAt, isNotNull);
      expect(t.syncStatus, 'pending');
    }
  });
```

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/task_repository_test.dart`
Expected: FAIL(softDeleteTask/debugAllRows 未定义)。

- [ ] **Step 3: 实现递归软删除**

在 `TaskRepository` 内追加:

```dart
  // 递归软删除:父 + 所有后代,统一 deleted_at/updated_at 时间戳
  Future<void> softDeleteTask(String id) async {
    final ts = DateTime.now();
    await _db.transaction(() async {
      final toDelete = <String>[];
      final queue = <String>[id];
      while (queue.isNotEmpty) {
        final current = queue.removeLast();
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

  // 仅供测试:返回该用户所有行(含已软删)
  Future<List<Task>> debugAllRows(String userId) {
    return (_db.select(_db.tasks)..where((t) => t.userId.equals(userId))).get();
  }
```

- [ ] **Step 4: 运行确认通过**

Run: `flutter test test/task_repository_test.dart`
Expected: PASS。

- [ ] **Step 5: 提交**

```bash
git add lib/data/task_repository.dart test/task_repository_test.dart
git commit -m "feat(repo): 递归级联软删除"
```

### Task 6: 评论(追加 + 查询)与今日/进行中查询

**Files:**
- Modify: `lib/data/task_repository.dart`
- Test: `test/task_repository_test.dart`

- [ ] **Step 1: 追加失败测试**

```dart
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
    expect(ids.contains(tDone), isFalse); // done 不算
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
```

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/task_repository_test.dart`
Expected: FAIL。

- [ ] **Step 3: 实现**

在 `TaskRepository` 内追加(注意"今天"用日期区间 `[今天00:00, 明天00:00)`):

```dart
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

  // 单条任务(供详情页)
  Stream<Task?> watchTask(String id) {
    return (_db.select(_db.tasks)..where((t) => t.id.equals(id)))
        .watchSingleOrNull();
  }
```

- [ ] **Step 4: 运行确认通过**

Run: `flutter test test/task_repository_test.dart`
Expected: PASS(全部)。

- [ ] **Step 5: 提交**

```bash
git add lib/data/task_repository.dart test/task_repository_test.dart
git commit -m "feat(repo): 评论追加/查询与今日、进行中查询"
```

---

## Chunk 3: Riverpod 装配 + 今日首页 + 全部任务页

### Task 7: Riverpod providers 与当前用户

**Files:**
- Create: `lib/data/providers.dart`
- Modify: `lib/main.dart`

- [ ] **Step 1: 定义 providers**

创建 `lib/data/providers.dart`:

```dart
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'local/app_database.dart';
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

final topLevelTasksProvider = StreamProvider.autoDispose((ref) {
  final uid = ref.watch(currentUserIdProvider);
  return ref.watch(repoProvider).allTopLevel(uid);
});
```

- [ ] **Step 2: 用 ProviderScope 包裹 App**

修改 `lib/main.dart`,把 `runApp(const MyApp());` 改为:

```dart
  runApp(const ProviderScope(child: MyApp()));
```

并在文件顶部加 `import 'package:flutter_riverpod/flutter_riverpod.dart';`。

- [ ] **Step 3: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 4: 提交**

```bash
git add lib/data/providers.dart lib/main.dart
git commit -m "feat: Riverpod providers 装配"
```

### Task 8: 共享 UI 组件——状态徽标与状态选择器

**Files:**
- Create: `lib/ui/widgets/status_chip.dart`

- [ ] **Step 1: 定义状态展示与四态选择**

创建 `lib/ui/widgets/status_chip.dart`:

```dart
import 'package:flutter/material.dart';

const statusLabels = {
  'todo': '未开始',
  'doing': '进行中',
  'done': '完成',
  'cancelled': '作废',
};

const statusIcons = {
  'todo': Icons.circle_outlined,
  'doing': Icons.timelapse,
  'done': Icons.check_circle,
  'cancelled': Icons.cancel,
};

// 点图标快速循环: todo -> doing -> done -> todo
String nextCyclicStatus(String current) {
  switch (current) {
    case 'todo':
      return 'doing';
    case 'doing':
      return 'done';
    case 'done':
      return 'todo';
    default:
      return 'todo'; // cancelled 循环回 todo
  }
}

// 弹出四态完整选择,返回所选状态(取消返回 null)
Future<String?> showStatusPicker(BuildContext context, String current) {
  return showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: statusLabels.entries.map((e) {
          return ListTile(
            leading: Icon(statusIcons[e.key]),
            title: Text(e.value),
            trailing: e.key == current ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, e.key),
          );
        }).toList(),
      ),
    ),
  );
}
```

- [ ] **Step 2: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 3: 提交**

```bash
git add lib/ui/widgets/status_chip.dart
git commit -m "feat(ui): 状态徽标、循环切换与四态选择器"
```

### Task 9: 任务行组件(平台差异化手势)

**Files:**
- Create: `lib/ui/widgets/task_tile.dart`

- [ ] **Step 1: 实现 TaskTile**

创建 `lib/ui/widgets/task_tile.dart`。iOS 用 `Dismissible` 支持左右滑;macOS 用点击图标 + 长按/右键弹选择器。

```dart
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/local/app_database.dart';
import 'status_chip.dart';

class TaskTile extends StatelessWidget {
  const TaskTile({
    super.key,
    required this.task,
    required this.onTap,
    required this.onSetStatus,
  });

  final Task task;
  final VoidCallback onTap;
  final void Function(String status) onSetStatus;

  String? _dueLabel() {
    if (task.dueAt == null) return null;
    return DateFormat('MM-dd HH:mm').format(task.dueAt!);
  }

  @override
  Widget build(BuildContext context) {
    final due = _dueLabel();
    final tile = ListTile(
      leading: IconButton(
        icon: Icon(statusIcons[task.status]),
        tooltip: statusLabels[task.status],
        onPressed: () => onSetStatus(nextCyclicStatus(task.status)),
      ),
      title: Text(
        task.title,
        style: task.status == 'done' || task.status == 'cancelled'
            ? const TextStyle(decoration: TextDecoration.lineThrough)
            : null,
      ),
      subtitle: due == null ? null : Text('截止 $due'),
      trailing: IconButton(
        icon: const Icon(Icons.more_horiz),
        onPressed: () async {
          final s = await showStatusPicker(context, task.status);
          if (s != null) onSetStatus(s);
        },
      ),
      onTap: onTap,
    );

    // iOS: 滑动手势。右滑=完成,左滑=打开四态选择
    if (Platform.isIOS) {
      return Dismissible(
        key: ValueKey('swipe-${task.id}'),
        background: Container(
          color: Colors.green,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.only(left: 20),
          child: const Icon(Icons.check, color: Colors.white),
        ),
        secondaryBackground: Container(
          color: Colors.blueGrey,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 20),
          child: const Icon(Icons.tune, color: Colors.white),
        ),
        confirmDismiss: (direction) async {
          if (direction == DismissDirection.startToEnd) {
            onSetStatus('done');
          } else {
            final s = await showStatusPicker(context, task.status);
            if (s != null) onSetStatus(s);
          }
          return false; // 不真正移除,只触发状态变更
        },
        child: tile,
      );
    }
    return tile;
  }
}
```

- [ ] **Step 2: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 3: 提交**

```bash
git add lib/ui/widgets/task_tile.dart
git commit -m "feat(ui): TaskTile 平台差异化状态切换手势"
```

### Task 10: 今日首页

**Files:**
- Create: `lib/home/today_page.dart`
- Modify: `lib/auth/auth_gate.dart`(把 HomePlaceholder 换成 TodayPage)

- [ ] **Step 1: 实现今日首页**

创建 `lib/home/today_page.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/providers.dart';
import '../data/local/app_database.dart';
import '../data/task_repository.dart';
import '../ui/widgets/task_tile.dart';
import '../tasks/all_tasks_page.dart';
import '../tasks/task_detail_page.dart';

class TodayPage extends ConsumerWidget {
  const TodayPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayTasksProvider);
    final doing = ref.watch(doingTasksProvider);
    final repo = ref.read(repoProvider);
    final dateStr = DateFormat('yyyy-MM-dd EEEE', 'zh').format(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        title: Text('今天 · $dateStr'),
        actions: [
          IconButton(
            icon: const Icon(Icons.list_alt),
            tooltip: '全部任务',
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const AllTasksPage())),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: '登出',
            onPressed: () => Supabase.instance.client.auth.signOut(),
          ),
        ],
      ),
      body: ListView(
        children: [
          _section(context, '今日要完成', today, repo),
          _section(context, '进行中', doing, repo),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title,
      AsyncValue<List<Task>> tasksAsync, TaskRepository repo) {
    return tasksAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text('加载失败:$e'),
      ),
      data: (tasks) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('$title (${tasks.length})',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            if (tasks.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text('暂无', style: TextStyle(color: Colors.grey)),
              )
            else
              ...tasks.map((t) => TaskTile(
                    task: t,
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => TaskDetailPage(taskId: t.id))),
                    onSetStatus: (s) => repo.updateStatus(t.id, s),
                  )),
          ],
        );
      },
    );
  }
}
```

- [ ] **Step 2: AuthGate 指向 TodayPage**

修改 `lib/auth/auth_gate.dart`:把 `import '../home/home_placeholder.dart';` 换成 `import '../home/today_page.dart';`,并把 `return const HomePlaceholder();` 换成 `return const TodayPage();`。删除 `lib/home/home_placeholder.dart`。

- [ ] **Step 3: 初始化中文日期格式**

修改 `lib/main.dart`,在 `Supabase.initialize` 后加入初始化 intl 中文:

```dart
  import 'package:intl/date_symbol_data_local.dart'; // 顶部
  // main() 内,runApp 之前:
  await initializeDateFormatting('zh');
```

- [ ] **Step 4: 暂缓静态分析**

不在此运行 `flutter analyze`。`today_page.dart` 导入了 `../tasks/all_tasks_page.dart`(Task 11 创建)与 `../tasks/task_detail_page.dart`(Task 12 创建),此刻两者都不存在,analyze 必然报未解析导入错误。全量 analyze 统一放到 Task 12 Step 3(全部页面就绪后)执行。

- [ ] **Step 5: 提交**

```bash
git add lib/home/today_page.dart lib/auth/auth_gate.dart lib/main.dart
git rm lib/home/home_placeholder.dart
git commit -m "feat(ui): 今日首页(今日要完成 + 进行中)"
```

### Task 11: 全部任务页 + 新建任务

**Files:**
- Create: `lib/tasks/all_tasks_page.dart`
- Create: `lib/tasks/task_edit_sheet.dart`

- [ ] **Step 1: 新建/编辑任务表单(底部弹层)**

创建 `lib/tasks/task_edit_sheet.dart`:

```dart
import 'package:flutter/material.dart';

class TaskEditResult {
  TaskEditResult(this.title, this.notes, this.dueAt);
  final String title;
  final String? notes;
  final DateTime? dueAt;
}

// 返回填写结果;标题为空时不允许提交
Future<TaskEditResult?> showTaskEditSheet(
  BuildContext context, {
  String? initialTitle,
  String? initialNotes,
  DateTime? initialDue,
}) {
  final titleC = TextEditingController(text: initialTitle ?? '');
  final notesC = TextEditingController(text: initialNotes ?? '');
  DateTime? due = initialDue;

  return showModalBottomSheet<TaskEditResult>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setState) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: titleC,
                autofocus: true,
                decoration: const InputDecoration(
                    labelText: '任务名称', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notesC,
                maxLines: 3,
                decoration: const InputDecoration(
                    labelText: '描述(可选)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(due == null
                        ? '无截止时间'
                        : '截止:${due.toString().substring(0, 16)}'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: due ?? DateTime.now(),
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                      );
                      if (d == null) return;
                      final t = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.fromDateTime(due ?? DateTime.now()),
                      );
                      setState(() {
                        due = DateTime(d.year, d.month, d.day,
                            t?.hour ?? 0, t?.minute ?? 0);
                      });
                    },
                    child: const Text('选择截止'),
                  ),
                  if (due != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => due = null),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () {
                  final title = titleC.text.trim();
                  if (title.isEmpty) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(content: Text('任务名称不能为空')));
                    return;
                  }
                  Navigator.pop(
                      ctx,
                      TaskEditResult(
                          title, notesC.text.trim().isEmpty ? null : notesC.text.trim(), due));
                },
                child: const Text('保存'),
              ),
            ],
          ),
        );
      });
    },
  );
}
```

- [ ] **Step 2: 全部任务页**

创建 `lib/tasks/all_tasks_page.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../ui/widgets/task_tile.dart';
import 'task_detail_page.dart';
import 'task_edit_sheet.dart';

class AllTasksPage extends ConsumerWidget {
  const AllTasksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasksAsync = ref.watch(topLevelTasksProvider);
    final repo = ref.read(repoProvider);
    final uid = ref.watch(currentUserIdProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('全部任务')),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final r = await showTaskEditSheet(context);
          if (r != null) {
            await repo.createTask(
                userId: uid, title: r.title, notes: r.notes, dueAt: r.dueAt);
          }
        },
        child: const Icon(Icons.add),
      ),
      body: tasksAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败:$e')),
        data: (tasks) {
          if (tasks.isEmpty) {
            return const Center(child: Text('还没有任务,点右下角 + 新建'));
          }
          return ListView(
            children: tasks
                .map((t) => TaskTile(
                      task: t,
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => TaskDetailPage(taskId: t.id))),
                      onSetStatus: (s) => repo.updateStatus(t.id, s),
                    ))
                .toList(),
          );
        },
      ),
    );
  }
}
```

- [ ] **Step 3: 暂缓静态分析**

同样不在此运行 analyze:`all_tasks_page.dart` 导入了 `task_detail_page.dart`(Task 12 创建)。全量 analyze 在 Task 12 Step 3 统一执行。

- [ ] **Step 4: 提交**

```bash
git add lib/tasks/all_tasks_page.dart lib/tasks/task_edit_sheet.dart
git commit -m "feat(ui): 全部任务页与新建任务表单"
```

---

## Chunk 4: 任务详情页(子任务 + 评论)

### Task 12: 任务详情页

**Files:**
- Create: `lib/tasks/task_detail_page.dart`
- Modify: `lib/data/providers.dart`(加 family provider)

- [ ] **Step 1: 加详情所需 providers**

在 `lib/data/providers.dart` 追加:

```dart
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
```

并在文件顶部确保 `import 'local/app_database.dart';` 已存在(Task/TaskComment 类型)。

- [ ] **Step 2: 实现详情页**

创建 `lib/tasks/task_detail_page.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/providers.dart';
import '../ui/widgets/status_chip.dart';
import '../ui/widgets/task_tile.dart';
import 'task_edit_sheet.dart';

class TaskDetailPage extends ConsumerStatefulWidget {
  const TaskDetailPage({super.key, required this.taskId});
  final String taskId;

  @override
  ConsumerState<TaskDetailPage> createState() => _TaskDetailPageState();
}

class _TaskDetailPageState extends ConsumerState<TaskDetailPage> {
  final _commentC = TextEditingController();

  @override
  void dispose() {
    _commentC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final taskAsync = ref.watch(taskProvider(widget.taskId));
    final subsAsync = ref.watch(subtasksProvider(widget.taskId));
    final commentsAsync = ref.watch(commentsProvider(widget.taskId));
    final repo = ref.read(repoProvider);
    final uid = ref.watch(currentUserIdProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('任务详情'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: '删除',
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('删除任务?'),
                  content: const Text('将同时删除其所有子任务,不可恢复。'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('删除')),
                  ],
                ),
              );
              if (ok == true) {
                await repo.softDeleteTask(widget.taskId);
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: taskAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败:$e')),
        data: (task) {
          if (task == null) {
            return const Center(child: Text('任务不存在'));
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // 标题 + 编辑
              Row(
                children: [
                  Expanded(
                    child: Text(task.title,
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit),
                    onPressed: () async {
                      final r = await showTaskEditSheet(context,
                          initialTitle: task.title,
                          initialNotes: task.notes,
                          initialDue: task.dueAt);
                      if (r != null) {
                        await repo.updateTask(task.id,
                            title: r.title, notes: r.notes, dueAt: r.dueAt);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // 状态切换
              Row(
                children: [
                  const Text('状态:'),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: Icon(statusIcons[task.status], size: 18),
                    label: Text(statusLabels[task.status]!),
                    onPressed: () async {
                      final s = await showStatusPicker(context, task.status);
                      if (s != null) await repo.updateStatus(task.id, s);
                    },
                  ),
                  const Spacer(),
                  if (task.dueAt != null)
                    Text('截止 ${DateFormat('MM-dd HH:mm').format(task.dueAt!)}'),
                ],
              ),
              if (task.notes != null && task.notes!.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(task.notes!),
              ],
              const Divider(height: 32),
              // 子任务
              Row(
                children: [
                  Text('子任务',
                      style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  TextButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('手动加'),
                    onPressed: () async {
                      final r = await showTaskEditSheet(context);
                      if (r != null) {
                        await repo.createTask(
                            userId: uid,
                            title: r.title,
                            notes: r.notes,
                            dueAt: r.dueAt,
                            parentId: task.id);
                      }
                    },
                  ),
                ],
              ),
              subsAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (e, _) => Text('子任务加载失败:$e'),
                data: (subs) => subs.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text('暂无子任务',
                            style: TextStyle(color: Colors.grey)),
                      )
                    : Column(
                        children: subs
                            .map((s) => TaskTile(
                                  task: s,
                                  onTap: () {},
                                  onSetStatus: (st) =>
                                      repo.updateStatus(s.id, st),
                                ))
                            .toList(),
                      ),
              ),
              const Divider(height: 32),
              // 评论/追加信息
              Text('评论 / 追加信息',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              commentsAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (e, _) => Text('评论加载失败:$e'),
                data: (list) => Column(
                  children: list
                      .map((c) => ListTile(
                            dense: true,
                            leading: const Icon(Icons.chat_bubble_outline,
                                size: 16),
                            title: Text(c.content),
                            subtitle: Text(DateFormat('MM-dd HH:mm')
                                .format(c.createdAt)),
                          ))
                      .toList(),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentC,
                      decoration: const InputDecoration(
                          hintText: '追加一条...',
                          border: OutlineInputBorder()),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send),
                    onPressed: () async {
                      final text = _commentC.text.trim();
                      if (text.isEmpty) return;
                      await repo.addComment(
                          taskId: task.id, userId: uid, content: text);
                      _commentC.clear();
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
```

- [ ] **Step 3: 全量静态分析(此时全部页面齐了)**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 4: 提交**

```bash
git add lib/tasks/task_detail_page.dart lib/data/providers.dart
git commit -m "feat(ui): 任务详情页(子任务、评论、状态、删除)"
```

---

## Chunk 5: Widget 测试与手动验证

### Task 13: 今日首页 Widget 测试

**Files:**
- Test: `test/today_page_test.dart`

- [ ] **Step 1: 写 Widget 测试**

用内存数据库 + 覆盖 provider,验证今日首页分区渲染。创建 `test/today_page_test.dart`:

```dart
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:todolist/data/local/app_database.dart';
import 'package:todolist/data/providers.dart';
import 'package:todolist/data/task_repository.dart';

void main() {
  setUpAll(() async => initializeDateFormatting('zh'));

  testWidgets('今日首页显示今日任务标题分区', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final repo = TaskRepository(db);
    const uid = 'u1';
    await repo.createTask(userId: uid, title: '今天做', dueAt: DateTime.now());

    // 用一个极简宿主 widget 直接渲染分区,绕过 Supabase 依赖
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repoProvider.overrideWithValue(repo),
        currentUserIdProvider.overrideWithValue(uid),
      ],
      child: const MaterialApp(home: _TodayProbe()),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('今日要完成'), findsOneWidget);
    expect(find.text('今天做'), findsOneWidget);
    await db.close();
  });
}

// 探针:只渲染今日任务列表,避免 AppBar 里的 Supabase 登出按钮
class _TodayProbe extends ConsumerWidget {
  const _TodayProbe();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayTasksProvider);
    return Scaffold(
      body: today.when(
        loading: () => const CircularProgressIndicator(),
        error: (e, _) => Text('$e'),
        data: (tasks) => Column(
          children: [
            Text('今日要完成 (${tasks.length})'),
            ...tasks.map((t) => Text(t.title)),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: 运行**

Run: `flutter test test/today_page_test.dart`
Expected: PASS。

> 说明:`TodayPage` 本体的 AppBar 直接引用 `Supabase.instance`,单测无法初始化真实 Supabase,故用 `_TodayProbe` 只测数据分区逻辑(provider→repo→查询)。完整页面在手动验证覆盖。

- [ ] **Step 3: 提交**

```bash
git add test/today_page_test.dart
git commit -m "test(ui): 今日首页数据分区 widget 测试"
```

### Task 14: 全量测试 + 手动验证

- [ ] **Step 1: 跑全部测试**

Run: `flutter test`
Expected: 所有测试 PASS。

- [ ] **Step 2: macOS 手动跑通主流程**

Run: `flutter run -d macos`
逐项验证:
- 登录后进入今日首页(显示日期、今日要完成、进行中两个分区)。
- 进"全部任务" → 点 + 新建任务(填名称、描述、截止=今天)→ 保存 → 出现在列表。
- 回今日首页,该任务出现在"今日要完成"。
- 点任务行左侧状态图标 → 状态在 未开始→进行中→完成 循环;设为"进行中"后出现在"进行中"分区。
- 点右侧 more 图标 → 弹四态选择器 → 选"作废" → 标题出现删除线。
- 进任务详情 → 加子任务 → 加评论(追加两条,按时间升序显示)→ 编辑标题/截止。
- 详情页点删除 → 确认 → 任务及子任务从列表消失。

Expected: 全部符合预期,无崩溃。

- [ ] **Step 3: iOS 手势验证**

Run: `flutter run -d iphone`(先 `open -a Simulator`)
- 任务行**右滑** → 标记完成。
- 任务行**左滑** → 弹出四态选择器。

Expected: 滑动手势生效,状态正确更新。

- [ ] **Step 4: 重启持久化验证**

关闭 App 再 `flutter run -d macos`。
Expected: 之前建的任务仍在(本地 SQLite 已持久化)。

> 完成本计划后,App 是一个完整可用的**离线**待办工具。所有写操作已把 `sync_status` 置 `pending`,为计划3(同步)铺好路。下一步进入计划3。
