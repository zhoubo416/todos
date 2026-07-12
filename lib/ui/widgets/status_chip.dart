import 'package:flutter/material.dart';

const statusLabels = {
  'todo': '未开始',
  'doing': '进行中',
  'done': '完成',
  'cancelled': '作废',
};

const statusColors = {
  'todo': Color(0xFFCCCCCC),
  'doing': Color(0xFFF5A623),
  'done': Color(0xFF5EB896),
  'cancelled': Color(0xFFD9D9D9),
};

// 列表中的状态圆圈——中空大圆环,明确可点
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.status, this.size = 24});
  final String status;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = statusColors[status]!;
    switch (status) {
      case 'todo':
        return _ring(color, size, null);
      case 'doing':
        return _ring(color, size, Icons.remove_rounded);
      case 'done':
        return _filled(color, size, Icons.check_rounded);
      case 'cancelled':
        return _ring(color, size, Icons.close_rounded);
      default:
        return _ring(color, size, null);
    }
  }

  Widget _ring(Color color, double size, IconData? icon) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: icon != null
          ? Icon(icon, size: size * 0.55, color: color)
          : null,
    );
  }

  Widget _filled(Color color, double size, IconData icon) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Icon(icon, size: size * 0.55, color: Colors.white),
    );
  }
}

// 点击圆圈快速循环: todo -> doing -> done -> todo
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
              leading: StatusDot(status: e.key, size: 28),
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
