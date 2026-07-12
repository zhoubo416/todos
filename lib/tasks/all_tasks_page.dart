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
        loading: () => const Center(
            child:
                SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))),
        error: (e, _) => Center(
            child: Text('加载失败',
                style: TextStyle(color: Colors.grey.shade400))),
        data: (tasks) {
          if (tasks.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.inbox_rounded,
                      size: 48, color: Colors.grey.shade300),
                  const SizedBox(height: 12),
                  Text('还没有任务',
                      style: TextStyle(
                          color: Colors.grey.shade400, fontSize: 15)),
                  const SizedBox(height: 4),
                  Text('点右下角 + 新建',
                      style: TextStyle(
                          color: Colors.grey.shade300, fontSize: 13)),
                ],
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 80),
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
