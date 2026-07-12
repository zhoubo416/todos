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
                      if (!ctx.mounted) return;
                      final t = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.fromDateTime(due ?? DateTime.now()),
                      );
                      if (!ctx.mounted) return;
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
