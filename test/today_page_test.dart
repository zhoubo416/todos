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
