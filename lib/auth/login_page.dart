import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  // 单一入口:先登录,登录失败(凭证无效)就注册。邮箱验证已关,注册即登录。
  Future<void> _submit() async {
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      _snack('请输入邮箱和密码');
      return;
    }
    setState(() => _loading = true);
    final auth = Supabase.instance.client.auth;
    try {
      await auth.signInWithPassword(email: email, password: password);
      // 登录成功,AuthGate 自动跳转
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('invalid login credentials')) {
        await _trySignUp(email, password);
      } else {
        _snack(_friendly(e));
      }
    } catch (_) {
      _snack('网络错误,请重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // 登录失败(凭证无效)后尝试注册。注册成功即带 session 登录;
  // 若邮箱已存在,说明刚才是密码错。
  Future<void> _trySignUp(String email, String password) async {
    final auth = Supabase.instance.client.auth;
    try {
      await auth.signUp(email: email, password: password);
    } on AuthException catch (e) {
      final msg = e.message.toLowerCase();
      _snack(msg.contains('already') || msg.contains('registered')
          ? '密码错误,请重试'
          : _friendly(e));
    }
  }

  String _friendly(AuthException e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('rate limit')) return '操作过于频繁,请稍后再试';
    return e.message;
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('登录 / 注册',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text('输入邮箱和密码。新账号将自动注册并登录。',
                    style: Theme.of(context).textTheme.bodySmall,
                    textAlign: TextAlign.center),
                const SizedBox(height: 24),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      labelText: '邮箱', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  onSubmitted: (_) => _loading ? null : _submit(),
                  decoration: const InputDecoration(
                      labelText: '密码', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('登录 / 注册'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
