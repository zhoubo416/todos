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

  static final _dateFmt = DateFormat('M/d  HH:mm');

  bool get _isDoneOrCancelled =>
      task.status == 'done' || task.status == 'cancelled';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final card = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Row(
              children: [
                GestureDetector(
                  onTap: () => onSetStatus(nextCyclicStatus(task.status)),
                  child: StatusDot(status: task.status, size: 12),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: cs.onSurface,
                          decoration: _isDoneOrCancelled
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      if (task.dueAt != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          _dateFmt.format(task.dueAt!),
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.outlineVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () async {
                    final s = await showStatusPicker(context, task.status);
                    if (s != null) onSetStatus(s);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      statusLabels[task.status]!,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: statusColors[task.status],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (Platform.isIOS) {
      return Dismissible(
        key: ValueKey('swipe-${task.id}'),
        background: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          decoration: BoxDecoration(
            color: statusColors['done']!,
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.only(left: 24),
          child:
              const Icon(Icons.check_rounded, color: Colors.white, size: 24),
        ),
        secondaryBackground: Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
          decoration: BoxDecoration(
            color: statusColors['doing']!,
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 24),
          child:
              const Icon(Icons.tune_rounded, color: Colors.white, size: 24),
        ),
        confirmDismiss: (direction) async {
          if (direction == DismissDirection.startToEnd) {
            onSetStatus('done');
          } else {
            final s = await showStatusPicker(context, task.status);
            if (s != null) onSetStatus(s);
          }
          return false;
        },
        child: card,
      );
    }
    return card;
  }
}
