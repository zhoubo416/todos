import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../config/env.dart';

class AiException implements Exception {
  AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

// 从 DeepSeek 返回体解析子任务(纯函数,便于单测)
List<String> parseSubtasks(Map<String, dynamic> data) {
  final arr = data['subtasks'];
  if (arr is! List) throw AiException('AI 返回格式异常,请重试或手动添加');
  final result =
      arr.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
  if (result.isEmpty) throw AiException('AI 未返回可用子任务,请重试');
  return result;
}

class AiService {
  static const _endpoint = 'https://api.deepseek.com/chat/completions';

  Future<List<String>> breakdown({required String title, String? notes}) async {
    final prompt =
        '你是任务拆解助手。把下面这个任务拆成 3 到 8 个具体、可执行的小步骤。'
        '只返回 JSON,格式为 {"subtasks": ["步骤1", "步骤2", ...]},不要有多余文字。\n'
        '任务标题:$title\n任务描述:${notes ?? "(无)"}';

    final resp = await http
        .post(Uri.parse(_endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${Env.deepseekApiKey}',
            },
            body: jsonEncode({
              'model': 'deepseek-chat',
              'messages': [
                {'role': 'user', 'content': prompt}
              ],
              'temperature': 0.3,
            }))
        .timeout(const Duration(seconds: 30));

    if (resp.statusCode != 200) {
      throw AiException('AI 服务返回错误,请重试或手动添加');
    }

    final data = jsonDecode(resp.body);
    final content = data['choices']?[0]?['message']?['content'] ?? '';
    try {
      return parseSubtasks(jsonDecode(content));
    } catch (_) {
      throw AiException('AI 返回格式异常,请重试或手动添加');
    }
  }
}
