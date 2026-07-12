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
        onRefresh: () => ref.read(syncServiceProvider).syncNow(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            _section(context, '未开始', todo, repo),
            _section(context, '今日要完成', today, repo),
            _section(context, '进行中', doing, repo),
          ],
        ),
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
