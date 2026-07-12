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
