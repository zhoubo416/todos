import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/local/app_database.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.database});

  final AppDatabase database;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _deleting = false;

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => _DeleteAccountDialog(),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      final session = Supabase.instance.client.auth.currentSession;
      if (session == null) return;

      final resp = await Supabase.instance.client.functions.invoke(
        'delete-account',
        method: HttpMethod.post,
      );

      if (!mounted) return;

      // The function may return an error string in the body even if response is not ok
      if (resp.status == 200) {
        await _clearLocalAndSignOut();
        if (!mounted) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
      } else {
        final msg =
            resp.data is Map ? (resp.data['error'] ?? '删除失败,请重试') : '删除失败,请重试';
        _snack(msg.toString());
      }
    } catch (e) {
      debugPrint('delete-account error: ${e.runtimeType} $e');
      if (mounted) _snack('删除失败: $e');
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _clearLocalAndSignOut() async {
    // Clear all local data
    await widget.database.delete(widget.database.tasks).go();
    await widget.database.delete(widget.database.taskComments).go();
    await Supabase.instance.client.auth.signOut();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final user = Supabase.instance.client.auth.currentUser;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          // Account section
          _sectionHeader('账号信息'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: cs.primaryContainer,
                    child: Icon(Icons.person, color: cs.onPrimaryContainer),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('当前账号',
                            style: TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 2),
                        Text(user?.email ?? '--',
                            style: TextStyle(
                                fontSize: 13, color: cs.onSurface.withAlpha(160))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          // Danger zone
          _sectionHeader('危险操作'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.delete_forever, color: cs.error),
                  title: Text('注销账号', style: TextStyle(color: cs.error)),
                  subtitle: const Text('永久删除账号及所有数据,无法恢复'),
                  onTap: _deleting ? null : _deleteAccount,
                  trailing: _deleting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.chevron_right, color: cs.onSurface.withAlpha(100)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Text(text,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface.withAlpha(120),
              letterSpacing: 0.5)),
    );
  }
}

class _DeleteAccountDialog extends StatefulWidget {
  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _verifying = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final password = _password.text;
    if (password.isEmpty) {
      setState(() => _error = '请输入密码');
      return;
    }
    setState(() {
      _verifying = true;
      _error = null;
    });

    // Re-authenticate to confirm user identity before deletion
    try {
      final email = Supabase.instance.client.auth.currentUser?.email;
      if (email == null) {
        setState(() => _error = '无法获取账号信息');
        _verifying = false;
        return;
      }
      await Supabase.instance.client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      if (mounted) Navigator.of(context).pop(true);
    } on AuthException {
      setState(() => _error = '密码错误');
    } catch (_) {
      setState(() => _error = '网络错误,请重试');
    } finally {
      if (mounted) setState(() => _verifying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('确认注销账号'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '此操作不可撤销。您的账号、所有任务和数据将被永久删除。',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            decoration: InputDecoration(
              labelText: '请输入密码以确认',
              border: const OutlineInputBorder(),
              errorText: _error,
            ),
            onSubmitted: (_) => _verifying ? null : _confirm(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _verifying ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _verifying ? null : _confirm,
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
          child: _verifying
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: Colors.white),
                )
              : const Text('确认注销'),
        ),
      ],
    );
  }
}
