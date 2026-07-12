import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/providers.dart';
import '../data/ai/ai_service.dart';
import '../ui/widgets/status_chip.dart';
import '../ui/widgets/task_tile.dart';
import 'ai_breakdown_sheet.dart';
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
              final messenger = ScaffoldMessenger.of(context);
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
                try {
                  await repo.softDeleteTask(widget.taskId);
                  if (context.mounted) Navigator.pop(context);
                } catch (e) {
                  messenger.showSnackBar(
                      SnackBar(content: Text('删除失败: $e')));
                }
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
              Row(
                children: [
                  const Text('状态:'),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: StatusDot(status: task.status, size: 10),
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
              Row(
                children: [
                  Text('子任务',
                      style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  TextButton.icon(
                    icon: const Icon(Icons.auto_awesome, size: 18),
                    label: const Text('AI 拆解'),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      showDialog(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => const Center(
                            child: CircularProgressIndicator()),
                      );
                      try {
                        final ai = AiService();
                        final candidates = await ai.breakdown(
                            title: task.title, notes: task.notes);
                        if (context.mounted) Navigator.pop(context);
                        if (!context.mounted) return;
                        final chosen =
                            await showAiBreakdownSheet(context, candidates);
                        if (chosen != null) {
                          for (final t in chosen) {
                            await repo.createTask(
                                userId: uid,
                                title: t,
                                parentId: task.id);
                          }
                        }
                      } on AiException catch (e) {
                        if (context.mounted) Navigator.pop(context);
                        messenger.showSnackBar(
                            SnackBar(content: Text(e.message)));
                      } catch (_) {
                        if (context.mounted) Navigator.pop(context);
                        messenger.showSnackBar(const SnackBar(
                            content: Text('拆解失败,请重试或手动添加')));
                      }
                    },
                  ),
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
