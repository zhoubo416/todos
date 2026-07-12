import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class HomePlaceholder extends StatelessWidget {
  const HomePlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final email = Supabase.instance.client.auth.currentUser?.email ?? '';
    return Scaffold(
      appBar: AppBar(
        title: const Text('任务待办'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: '登出',
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                await Supabase.instance.client.auth.signOut();
                // 登出成功由 AuthGate 自动跳回登录页
              } catch (_) {
                messenger.showSnackBar(
                    const SnackBar(content: Text('登出失败,请重试')));
              }
            },
          ),
        ],
      ),
      body: Center(child: Text('已登录:$email\n(主页功能见计划2)')),
    );
  }
}
