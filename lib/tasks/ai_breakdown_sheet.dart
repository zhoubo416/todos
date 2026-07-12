import 'package:flutter/material.dart';

// 展示 AI 生成的候选子任务,每条可编辑/删除,确认后返回字符串列表。
Future<List<String>?> showAiBreakdownSheet(
  BuildContext context,
  List<String> candidates,
) {
  final items = List<TextEditingController>.generate(
      candidates.length, (i) => TextEditingController(text: candidates[i]));

  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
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
              Text('✨ AI 拆解结果',
                  style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text('可编辑每条内容,或删除不需要的',
                  style: TextStyle(
                      fontSize: 13, color: Colors.grey.shade500)),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Theme.of(ctx)
                                .colorScheme
                                .primary
                                .withAlpha(25),
                          ),
                          child: Text('${i + 1}',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      Theme.of(ctx).colorScheme.primary)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: items[i],
                            decoration: const InputDecoration(
                                isDense: true, border: OutlineInputBorder()),
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.remove_circle_outline_rounded,
                              color: Colors.red.shade300, size: 20),
                          onPressed: () => setState(() => items.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: items.isEmpty
                    ? null
                    : () {
                        final result = items
                            .map((c) => c.text.trim())
                            .where((s) => s.isNotEmpty)
                            .toList();
                        Navigator.pop(ctx, result);
                      },
                child: Text('添加 ${items.length} 个子任务'),
              ),
            ],
          ),
        );
      });
    },
  );
}
