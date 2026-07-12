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
