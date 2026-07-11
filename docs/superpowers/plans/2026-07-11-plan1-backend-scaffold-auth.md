# 计划 1:后端 + Flutter 脚手架 + 邮箱认证

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 搭好 Supabase 数据库(表 + RLS)与 Flutter 工程骨架,实现邮箱注册/登录/登出,登录后进入一个占位主页。

**Architecture:** Supabase 用 SQL 迁移脚本建 `tasks` / `task_comments` 两张表及 RLS 策略(手动在 Supabase SQL Editor 执行)。Flutter 侧用 `supabase_flutter` 初始化客户端(仅 anon key,从 `.env` 读),用 `flutter_dotenv` 加载配置。认证界面用一个 `AuthGate` 监听登录态自动切换登录页/主页。

**Tech Stack:** Flutter 3.44 / Dart 3.12,supabase_flutter,flutter_dotenv。

参考设计文档:`docs/superpowers/specs/2026-07-11-todolist-design.md`

---

## Chunk 1: Supabase 数据库(表 + RLS)

这部分是纯 SQL,产出一个迁移脚本,由人在 Supabase 控制台的 SQL Editor 执行。不写自动化测试(无本地 Postgres),改为在控制台手动验证。

### Task 1: 编写数据库迁移 SQL

**Files:**
- Create: `supabase/migrations/0001_init.sql`

- [ ] **Step 1: 创建迁移脚本**

创建 `supabase/migrations/0001_init.sql`,内容如下(严格对应设计文档 §4):

```sql
-- tasks 表
create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  parent_id uuid references public.tasks(id),  -- 不带 on delete cascade,软删除靠应用层级联
  title text not null,
  notes text,
  status text not null default 'todo'
    check (status in ('todo','doing','done','cancelled')),
  due_at timestamptz,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),  -- 客户端写入,服务端不覆盖
  deleted_at timestamptz  -- 软删除墓碑,非空=已删除
);

create index if not exists tasks_user_idx on public.tasks(user_id);
create index if not exists tasks_parent_idx on public.tasks(parent_id);
create index if not exists tasks_updated_idx on public.tasks(updated_at);

-- task_comments 表(纯追加)
create table if not exists public.task_comments (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.tasks(id),  -- 软删除,不用 db cascade
  user_id uuid not null references auth.users(id) on delete cascade,
  content text not null,
  created_at timestamptz not null default now()
);

create index if not exists comments_task_idx on public.task_comments(task_id);
create index if not exists comments_user_idx on public.task_comments(user_id);

-- 开启 RLS
alter table public.tasks enable row level security;
alter table public.task_comments enable row level security;

-- tasks: 4 条策略,均限制 auth.uid() = user_id
create policy "tasks_select_own" on public.tasks
  for select using (auth.uid() = user_id);
create policy "tasks_insert_own" on public.tasks
  for insert with check (auth.uid() = user_id);
create policy "tasks_update_own" on public.tasks
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "tasks_delete_own" on public.tasks
  for delete using (auth.uid() = user_id);

-- task_comments: 仅 select + insert(评论只追加,不改不删)
create policy "comments_select_own" on public.task_comments
  for select using (auth.uid() = user_id);
create policy "comments_insert_own" on public.task_comments
  for insert with check (auth.uid() = user_id);
```

- [ ] **Step 2: 在 Supabase 控制台执行**

打开 https://supabase.com/dashboard → 选中项目 `bjbfxxvgtiatstdytzzn` → SQL Editor → 粘贴上面脚本 → Run。
Expected: 无报错,提示 Success。

- [ ] **Step 3: 手动验证表与 RLS 已建**

在 SQL Editor 执行:

```sql
select tablename, rowsecurity from pg_tables
  where schemaname='public' and tablename in ('tasks','task_comments');
select policyname, tablename from pg_policies where schemaname='public';
```

Expected: 两张表 `rowsecurity = true`;共 6 条策略(tasks 4 条 + task_comments 2 条)。

- [ ] **Step 4: 提交**

```bash
git add supabase/migrations/0001_init.sql
git commit -m "feat(db): 初始化 tasks/task_comments 表与 RLS 策略"
```

---

## Chunk 2: Flutter 工程脚手架 + 配置加载

### Task 2: 初始化 Flutter 工程(iOS + macOS)

**Files:**
- Create: 整个 Flutter 工程结构(由 `flutter create` 生成)

- [ ] **Step 1: 生成 Flutter 工程**

在仓库根目录执行(工程直接生成在当前目录):

```bash
flutter create --org com.bozhou --platforms=ios,macos --project-name todolist .
```

Expected: 生成 `lib/`、`ios/`、`macos/`、`pubspec.yaml` 等。

- [ ] **Step 2: 验证工程能跑**

Run: `flutter run -d macos`
Expected: 弹出默认计数器 App 窗口。确认后关闭。

- [ ] **Step 3: 提交**

```bash
git add -A
git commit -m "chore: flutter create 初始化 iOS+macOS 工程"
```

### Task 3: 添加依赖并加载 .env

**Files:**
- Modify: `pubspec.yaml`
- Create: `lib/config/env.dart`
- Create: `.env.example`

- [ ] **Step 1: 添加依赖**

编辑 `pubspec.yaml`,在 `dependencies:` 下加入(版本用 `flutter pub add` 自动填最新兼容版):

```bash
flutter pub add supabase_flutter flutter_dotenv
```

- [ ] **Step 2: 把 .env 声明为 asset**

编辑 `pubspec.yaml`,在 `flutter:` 段下加入:

```yaml
flutter:
  uses-material-design: true
  assets:
    - .env
```

- [ ] **Step 3: 创建 .env.example(占位,可提交)**

创建 `.env.example`:

```
NEXT_PUBLIC_TODOSSUPABASE_URL="https://your-project.supabase.co"
NEXT_PUBLIC_TODOSSUPABASE_ANON_KEY="your-anon-key"
```

> 注意:真实 `.env` 已在 `.gitignore` 中,不会提交。客户端**只**读 URL + anon key,绝不读 service_role / secret / postgres 密码等服务端密钥。

- [ ] **Step 4: 确认 .env 存在且被 gitignore**

真实 `.env`(含 Supabase URL + anon key)必须存在于仓库根目录,否则 `dotenv.load` 和被声明为 asset 的构建都会失败。本项目根目录**已有** `.env`(用户提供)。执行验证:

```bash
test -f .env && echo ".env 存在" || echo "缺少 .env,请从 .env.example 复制并填入真实 URL+anon key"
git check-ignore .env && echo ".env 已被忽略" || echo "警告:.env 未被 gitignore,需在 .gitignore 追加一行 .env"
```

Expected: 输出 ".env 存在" 且 ".env 已被忽略"。若缺少 `.env`,执行 `cp .env.example .env` 后填入真实值;若未被忽略,在 `.gitignore` 追加 `.env`。

- [ ] **Step 5: 创建 env 读取封装**

创建 `lib/config/env.dart`:

```dart
import 'package:flutter_dotenv/flutter_dotenv.dart';

class Env {
  static String get supabaseUrl =>
      dotenv.env['NEXT_PUBLIC_TODOSSUPABASE_URL']!;
  static String get supabaseAnonKey =>
      dotenv.env['NEXT_PUBLIC_TODOSSUPABASE_ANON_KEY']!;
}
```

- [ ] **Step 6: 验证依赖安装成功**

Run: `flutter pub get`
Expected: 无报错,`Got dependencies!`。

- [ ] **Step 7: 提交**

```bash
git add pubspec.yaml pubspec.lock lib/config/env.dart .env.example
git commit -m "chore: 添加 supabase_flutter/dotenv 依赖与 env 加载"
```

### Task 4: 允许 macOS 联网(entitlements)

macOS 沙盒默认禁止出站网络,不加会导致 Supabase 请求静默失败。

**Files:**
- Modify: `macos/Runner/DebugProfile.entitlements`
- Modify: `macos/Runner/Release.entitlements`

- [ ] **Step 1: 加网络客户端权限**

`flutter create` 生成的这两个文件已含 `app-sandbox` 等键。在**每个文件**已有的 `<dict>...</dict>` 内**追加**下面这对键(不要重复或删除现有键):

```xml
	<key>com.apple.security.network.client</key>
	<true/>
```

- [ ] **Step 2: 提交**

```bash
git add macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements
git commit -m "chore(macos): 开启网络客户端权限"
```

---

## Chunk 3: 初始化 Supabase 客户端 + 认证流程

### Task 5: main.dart 初始化 Supabase

**Files:**
- Modify: `lib/main.dart`

- [ ] **Step 1: 改写 main.dart**

把 `lib/main.dart` 内容替换为:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/env.dart';
import 'auth/auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await dotenv.load(fileName: '.env');
  await Supabase.initialize(
    url: Env.supabaseUrl,
    anonKey: Env.supabaseAnonKey,
  );
  runApp(const MyApp());
}

final supabase = Supabase.instance.client;

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '任务待办',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: const AuthGate(),
    );
  }
}
```

- [ ] **Step 2: 暂不运行**(依赖 auth_gate,下一 Task 创建后再跑)

### Task 6: AuthGate — 按登录态切换页面

**Files:**
- Create: `lib/auth/auth_gate.dart`

- [ ] **Step 1: 创建 AuthGate**

创建 `lib/auth/auth_gate.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'login_page.dart';
import '../home/home_placeholder.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final session = Supabase.instance.client.auth.currentSession;
        if (session != null) {
          return const HomePlaceholder();
        }
        return const LoginPage();
      },
    );
  }
}
```

### Task 7: 登录/注册页

**Files:**
- Create: `lib/auth/login_page.dart`

- [ ] **Step 1: 创建 LoginPage**

创建 `lib/auth/login_page.dart`:

```dart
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
  bool _isSignUp = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      _snack('请输入邮箱和密码');
      return;
    }
    setState(() => _loading = true);
    try {
      final auth = Supabase.instance.client.auth;
      if (_isSignUp) {
        await auth.signUp(email: _email.text.trim(), password: _password.text);
        _snack('注册成功,请查收验证邮件后登录');
        setState(() => _isSignUp = false);
      } else {
        await auth.signInWithPassword(
            email: _email.text.trim(), password: _password.text);
        // 登录成功由 AuthGate 自动跳转
      }
    } on AuthException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('网络错误,请重试');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
                Text(_isSignUp ? '注册' : '登录',
                    style: Theme.of(context).textTheme.headlineSmall),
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
                        : Text(_isSignUp ? '注册' : '登录'),
                  ),
                ),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => setState(() => _isSignUp = !_isSignUp),
                  child: Text(_isSignUp ? '已有账号?去登录' : '没有账号?去注册'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
```

### Task 8: 占位主页(带登出)

**Files:**
- Create: `lib/home/home_placeholder.dart`

- [ ] **Step 1: 创建占位主页**

创建 `lib/home/home_placeholder.dart`:

```dart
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
            onPressed: () => Supabase.instance.client.auth.signOut(),
          ),
        ],
      ),
      body: Center(child: Text('已登录:$email\n(主页功能见计划2)')),
    );
  }
}
```

- [ ] **Step 2: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 3: 提交**

```bash
git add lib/main.dart lib/auth/ lib/home/
git commit -m "feat(auth): 邮箱注册/登录/登出与 AuthGate 路由"
```

---

## Chunk 4: 手动验证认证全流程

### Task 9: 端到端手动验证

无自动化测试(涉及真实邮箱认证与外部服务),用手动验证。

- [ ] **Step 1: 在 macOS 上运行**

Run: `flutter run -d macos`
Expected: 出现登录页。

- [ ] **Step 2: 注册新账号**

输入一个真实邮箱 + 密码(≥6 位)→ 点"注册"。
Expected: 弹出"注册成功,请查收验证邮件后登录";去邮箱点验证链接。

> 若 Supabase 项目关闭了邮箱验证(Authentication → Providers → Email → Confirm email 关闭),则注册后可直接登录。

- [ ] **Step 3: 登录**

切回登录 → 输入同一邮箱密码 → 点"登录"。
Expected: 自动跳到主页,显示"已登录:<邮箱>"。

- [ ] **Step 4: 登出**

点右上角登出图标。
Expected: 自动回到登录页。

- [ ] **Step 5: 错误路径**

用错误密码登录。
Expected: 底部 SnackBar 显示错误信息(如 Invalid login credentials),不崩溃。

- [ ] **Step 6: iOS 模拟器复验**

Run: `flutter run -d iphone`(或先 `open -a Simulator`)
Expected: 同样能登录/登出。

- [ ] **Step 7: RLS 隔离验证(安全关键)**

在 Supabase SQL Editor,用 service_role 身份插入一条属于**其他** user_id 的任务;然后在 App 已登录当前账号时(计划2有任务列表后)确认查不到。本计划阶段先在 SQL Editor 用 `set request.jwt.claim.sub` 模拟不同用户 select,确认拿不到别人数据。
Expected: 跨账号查询返回 0 行。

> 完成本计划后,App 具备:邮箱注册/登录/登出 + 后端表与 RLS 就绪。下一步进入计划2(本地库 + 离线 CRUD + 今日首页)。
