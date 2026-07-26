import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/providers.dart';
import '../data/local/app_database.dart';
import '../data/sync/sync_starter.dart';
import '../data/task_repository.dart';
import '../ui/widgets/task_tile.dart';
import '../tasks/all_tasks_page.dart';
import '../tasks/task_detail_page.dart';
import '../tasks/task_edit_sheet.dart';
import '../auth/settings_page.dart';

class TodayPage extends ConsumerStatefulWidget {
  const TodayPage({super.key});

  @override
  ConsumerState<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends ConsumerState<TodayPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SyncStarter(ref.read(syncServiceProvider)).start();
    });
  }

  @override
  Widget build(BuildContext context) {
    final todo = ref.watch(todoTasksProvider);
    final today = ref.watch(todayTasksProvider);
    final doing = ref.watch(doingTasksProvider);
    final repo = ref.read(repoProvider);
    final now = DateTime.now();
    final dateStr = DateFormat('M月d日 EEEE', 'zh').format(now);
    final weekday = now.weekday;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Text(dateStr),
            if (weekday == 6 || weekday == 7) ...[
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3E0),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text('周末', style: TextStyle(fontSize: 13)),
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.list_alt_rounded),
            tooltip: '全部任务',
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const AllTasksPage())),
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: '设置',
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) =>
                        SettingsPage(database: ref.read(dbProvider)))),
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded),
            tooltip: '登出',
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await Supabase.instance.client.auth.signOut();
              } catch (_) {
                messenger.showSnackBar(
                    const SnackBar(content: Text('登出失败,请重试')));
              }
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(syncServiceProvider).syncNow();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                  content: Text('同步完成'), duration: Duration(seconds: 1)),
            );
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 8, bottom: 32),
          children: [
            _section(context, '今日要完成', today, repo),
            _section(context, '进行中', doing, repo),
            _section(context, '未开始', todo, repo),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () async {
          final uid = ref.read(currentUserIdProvider);
          final r = await showTaskEditSheet(context);
          if (r != null) {
            await repo.createTask(
                userId: uid, title: r.title, notes: r.notes, dueAt: r.dueAt);
          }
        },
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _section(BuildContext context, String title,
      AsyncValue<List<Task>> tasksAsync, TaskRepository repo) {
    return tasksAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(
            child: SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2))),
      ),
      error: (e, _) => Padding(
        padding: const EdgeInsets.all(20),
        child: Text('加载失败', style: TextStyle(color: Colors.grey.shade400)),
      ),
      data: (tasks) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
              child: Row(
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: tasks.isEmpty
                          ? Colors.grey.shade100
                          : const Color(0xFFF0EDE8),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${tasks.length}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: tasks.isEmpty
                            ? Colors.grey.shade400
                            : Colors.grey.shade600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (tasks.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  '暂无',
                  style: TextStyle(
                      fontSize: 13, color: Colors.grey.shade400, height: 1.5),
                ),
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
            const SizedBox(height: 4),
          ],
        );
      },
    );
  }
}
