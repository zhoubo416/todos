import 'package:flutter/material.dart';

const statusLabels = {
  'todo': '未开始',
  'doing': '进行中',
  'done': '完成',
  'cancelled': '作废',
};

// 每个状态的色调
const statusColors = {
  'todo': Color(0xFFB0B0B0),
  'doing': Color(0xFFF5A623),
  'done': Color(0xFF5EB896),
  'cancelled': Color(0xFFD9D9D9),
};

// 精致的小圆点组件(根据状态着色)
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.status, this.size = 10});
  final String status;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: statusColors[status],
        shape: BoxShape.circle,
      ),
    );
  }
}

// 点击圆点快速循环: todo -> doing -> done -> todo
String nextCyclicStatus(String current) {
  switch (current) {
    case 'todo':
      return 'doing';
    case 'doing':
      return 'done';
    case 'done':
      return 'todo';
    default:
      return 'todo';
  }
}

// 底部弹出四态选择器
Future<String?> showStatusPicker(BuildContext context, String current) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: statusLabels.entries.map((e) {
            final selected = e.key == current;
            return ListTile(
              leading: StatusDot(status: e.key, size: 14),
              title: Text(
                e.value,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              trailing: selected
                  ? Icon(Icons.check, size: 20,
                      color: Theme.of(ctx).colorScheme.primary)
                  : null,
              onTap: () => Navigator.pop(ctx, e.key),
            );
          }).toList(),
        ),
      ),
    ),
  );
}
