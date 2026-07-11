# 计划 4:AI 拆解(Edge Function + DeepSeek + 预览 UI)

> **For agentic workers:** REQUIRED: Use superpowers:subagent-driven-development (if subagents available) or superpowers:executing-plans to implement this plan. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 在任务详情页点"✨ AI拆解",把大任务标题+描述发给 Supabase Edge Function,由其用服务端 DeepSeek key 调用 DeepSeek 把任务拆成 3–8 个可执行小步骤,返回 JSON 数组;客户端预览、可编辑/删减,确认后批量插入为子任务(先写本地、随同步上行)。

**Architecture:** Edge Function `breakdown-task`(Deno/TypeScript)接收 `{title, notes}`,校验用户 JWT(Supabase 自动注入),用环境变量 `DEEPSEEK_API_KEY` 调 DeepSeek Chat Completions,强制 JSON 输出,服务端校验为字符串数组后返回 `{subtasks: string[]}`;非法则返回 4xx/5xx + 友好 message。客户端 `AiService` 调用该函数,得到候选子任务列表,弹预览对话框供编辑,确认后逐条 `repo.createTask(parentId:...)`。DeepSeek key 只存在 Edge Function 环境(`supabase secrets`),绝不进客户端。

**Tech Stack:** Supabase Edge Functions(Deno)、DeepSeek Chat API(OpenAI 兼容);客户端复用 supabase_flutter 的 `functions.invoke`。需本地安装 Supabase CLI + Deno 用于部署。

参考设计文档:`docs/superpowers/specs/2026-07-11-todolist-design.md`(§6 AI 拆解流程)

前置:计划1/2/3 已完成(认证 + 本地库 + 同步;任务详情页已存在)。

---

## Chunk 1: Edge Function(DeepSeek 中转)

### Task 1: 安装 Supabase CLI 并初始化

**Files:**
- Create: `supabase/config.toml`(由 `supabase init` 生成)

- [ ] **Step 1: 安装 CLI**

```bash
brew install supabase/tap/supabase
supabase --version
```
Expected: 打印版本号。

> 若无 Homebrew,参考 https://supabase.com/docs/guides/cli 其他安装方式。Deno 会由 Supabase CLI 内置管理,通常无需单独装。

- [ ] **Step 2: 初始化 supabase 项目结构**

在仓库根目录:
```bash
supabase init
```
Expected: 生成 `supabase/config.toml`。已存在的 `supabase/migrations/`(计划1 手写的 `0001_init.sql`、计划3 的 `0002_upsert_task_lww.sql`)会被保留。

> 幂等说明:若之前已初始化过(`config.toml` 已存在),`supabase init` 会提示已初始化或询问是否覆盖——此时**不要覆盖**,保留现有 `config.toml` 即可,视为正常结果。

- [ ] **Step 3: 关联云端项目**

```bash
supabase link --project-ref bjbfxxvgtiatstdytzzn
```
Expected: 提示输入数据库密码(用 `.env` 的 `POSTGRES_PASSWORD`),关联成功。

- [ ] **Step 4: 提交**

```bash
git add supabase/config.toml
git commit -m "chore(supabase): 初始化 CLI 并关联项目"
```

### Task 2: 编写 breakdown-task Edge Function

**Files:**
- Create: `supabase/functions/breakdown-task/index.ts`

- [ ] **Step 1: 编写函数**

创建 `supabase/functions/breakdown-task/index.ts`:

```ts
// Edge Function: 把大任务拆为可执行子任务(经 DeepSeek)
// 部署后由客户端 functions.invoke('breakdown-task') 调用。
// DeepSeek key 来自环境变量 DEEPSEEK_API_KEY(supabase secrets),绝不下发客户端。

import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const DEEPSEEK_URL = "https://api.deepseek.com/chat/completions";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  const apiKey = Deno.env.get("DEEPSEEK_API_KEY");
  if (!apiKey) {
    return json({ error: "服务端未配置 DEEPSEEK_API_KEY" }, 500);
  }

  let title = "";
  let notes = "";
  try {
    const body = await req.json();
    title = (body.title ?? "").toString().trim();
    notes = (body.notes ?? "").toString().trim();
  } catch (_) {
    return json({ error: "请求体必须是 JSON" }, 400);
  }
  if (!title) {
    return json({ error: "缺少任务标题" }, 400);
  }

  const prompt =
    `你是任务拆解助手。把下面这个任务拆成 3 到 8 个具体、可执行的小步骤。` +
    `只返回 JSON,格式为 {"subtasks": ["步骤1", "步骤2", ...]},不要有多余文字。\n` +
    `任务标题:${title}\n任务描述:${notes || "(无)"}`;

  let aiResp: Response;
  try {
    aiResp = await fetch(DEEPSEEK_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify({
        model: "deepseek-chat",
        messages: [{ role: "user", content: prompt }],
        response_format: { type: "json_object" },
        temperature: 0.3,
      }),
    });
  } catch (_) {
    return json({ error: "调用 AI 服务失败,请重试" }, 502);
  }

  if (!aiResp.ok) {
    return json({ error: `AI 服务返回错误 ${aiResp.status}` }, 502);
  }

  let subtasks: string[];
  try {
    const data = await aiResp.json();
    const content = data.choices?.[0]?.message?.content ?? "";
    const parsed = JSON.parse(content);
    const arr = parsed.subtasks;
    if (!Array.isArray(arr)) throw new Error("no subtasks array");
    subtasks = arr
      .map((s: unknown) => String(s).trim())
      .filter((s: string) => s.length > 0)
      .slice(0, 8);
    if (subtasks.length === 0) throw new Error("empty");
  } catch (_) {
    return json({ error: "AI 返回格式异常,请重试或手动添加" }, 502);
  }

  return json({ subtasks });
});
```

- [ ] **Step 2: 本地语法检查(可选)**

若已装 Deno:`deno check supabase/functions/breakdown-task/index.ts`
Expected: 无类型错误。(无 Deno 可跳过,部署时 CLI 会校验。)

- [ ] **Step 3: 提交**

```bash
git add supabase/functions/breakdown-task/index.ts
git commit -m "feat(edge): breakdown-task 拆解函数(DeepSeek 中转)"
```

### Task 3: 配置密钥并部署

**Files:**
- 无新增文件(操作云端)

- [ ] **Step 1: 设置 DeepSeek 密钥**

先在 DeepSeek 平台(https://platform.deepseek.com)申请一个 API key。然后:
```bash
supabase secrets set DEEPSEEK_API_KEY=sk-你的deepseek密钥
```
Expected: 提示设置成功。

> 该密钥只存于 Edge Function 运行环境,不写入仓库、不进客户端。

- [ ] **Step 2: 部署函数**

```bash
supabase functions deploy breakdown-task
```
Expected: 部署成功,输出函数 URL。

- [ ] **Step 3: 冒烟测试(命令行)**

用当前登录用户的 access token 调用(从 App 或 SQL 获取一个有效 anon+jwt 亦可)。最简用 anon key 测试连通(会因缺 JWT 被拒也说明函数在跑):
```bash
curl -i -X POST \
  "https://bjbfxxvgtiatstdytzzn.supabase.co/functions/v1/breakdown-task" \
  -H "Authorization: Bearer <一个有效用户access_token>" \
  -H "Content-Type: application/json" \
  -d '{"title":"筹备一次团队分享会","notes":"下个月做一次技术分享"}'
```
Expected: 返回 `{"subtasks":[ ... 3~8 条 ... ]}`。

> 获取 access token 的简便方式:在 App 里临时打印 `Supabase.instance.client.auth.currentSession?.accessToken`,或在下一步用客户端直接联调。

---

## Chunk 2: 客户端 AiService 与预览 UI

### Task 4: AiService 封装 functions.invoke

**Files:**
- Create: `lib/data/ai/ai_service.dart`
- Test: `test/ai_service_test.dart`

- [ ] **Step 1: 定义结果类型与失败测试**

创建 `test/ai_service_test.dart`(测试解析逻辑,不打真实网络):

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:todolist/data/ai/ai_service.dart';

void main() {
  test('parseSubtasks 从 map 提取字符串数组', () {
    final r = parseSubtasks({'subtasks': ['a', 'b', 'c']});
    expect(r, ['a', 'b', 'c']);
  });

  test('parseSubtasks 过滤空白并去除首尾空格', () {
    final r = parseSubtasks({'subtasks': [' a ', '', '  ', 'b']});
    expect(r, ['a', 'b']);
  });

  test('parseSubtasks 非数组时抛 AiException', () {
    expect(() => parseSubtasks({'error': 'x'}), throwsA(isA<AiException>()));
  });
}
```

- [ ] **Step 2: 运行确认失败**

Run: `flutter test test/ai_service_test.dart`
Expected: 编译失败。

- [ ] **Step 3: 实现 AiService**

创建 `lib/data/ai/ai_service.dart`:

```dart
import 'package:supabase_flutter/supabase_flutter.dart';

class AiException implements Exception {
  AiException(this.message);
  final String message;
  @override
  String toString() => message;
}

// 从 Edge Function 返回体解析子任务数组(纯函数,便于单测)
List<String> parseSubtasks(Map<String, dynamic> data) {
  final arr = data['subtasks'];
  if (arr is! List) {
    throw AiException('AI 返回格式异常,请重试或手动添加');
  }
  final result = arr
      .map((e) => e.toString().trim())
      .where((s) => s.isNotEmpty)
      .toList();
  if (result.isEmpty) {
    throw AiException('AI 未返回可用子任务,请重试');
  }
  return result;
}

class AiService {
  AiService(this._client);
  final SupabaseClient _client;

  Future<List<String>> breakdown({
    required String title,
    String? notes,
  }) async {
    try {
      final res = await _client.functions.invoke(
        'breakdown-task',
        body: {'title': title, 'notes': notes ?? ''},
      );
      // 2xx:res.data 是已解码的 Map,含 subtasks
      final data = res.data;
      if (data is Map<String, dynamic>) {
        return parseSubtasks(data);
      }
      throw AiException('AI 返回格式异常,请重试或手动添加');
    } on FunctionException catch (e) {
      // supabase_flutter v2:非 2xx 会抛 FunctionException。
      // e.details 是解码后的响应体,Edge Function 在此放了友好 error。
      final details = e.details;
      if (details is Map && details['error'] != null) {
        throw AiException(details['error'].toString());
      }
      throw AiException('拆解失败,请重试或手动添加子任务');
    } on AiException {
      rethrow;
    } catch (_) {
      throw AiException('拆解失败,请重试或手动添加子任务');
    }
  }
}
```

> 关键:`functions.invoke` 在服务端返回非 2xx 时**抛 `FunctionException`**(不是返回带 error 的 data)。Edge Function 的友好错误消息在 `FunctionException.details`(已解码的响应体)里,需从这里取出 `error` 字段展示给用户;否则用户只会看到通用兜底文案。`FunctionException` 由 `supabase_flutter` 导出。

- [ ] **Step 4: 运行确认通过**

Run: `flutter test test/ai_service_test.dart`
Expected: PASS。

- [ ] **Step 5: 加 provider**

在 `lib/data/providers.dart` 追加:

```dart
import 'ai/ai_service.dart';

final aiServiceProvider = Provider<AiService>((ref) {
  return AiService(Supabase.instance.client);
});
```

(supabase_flutter 若未 import 则补上。)

- [ ] **Step 6: 提交**

```bash
git add lib/data/ai/ai_service.dart lib/data/providers.dart test/ai_service_test.dart
git commit -m "feat(ai): AiService 调用 Edge Function 并解析子任务"
```

### Task 5: AI 拆解预览对话框

**Files:**
- Create: `lib/tasks/ai_breakdown_sheet.dart`

- [ ] **Step 1: 实现预览编辑对话框**

创建 `lib/tasks/ai_breakdown_sheet.dart`。展示候选子任务,每条可编辑文本、可删除,底部"全部添加"。返回用户最终确认的字符串列表(取消返回 null)。

```dart
import 'package:flutter/material.dart';

// 传入 AI 返回的候选,返回用户确认后的子任务标题列表(取消返回 null)
Future<List<String>?> showAiBreakdownSheet(
  BuildContext context,
  List<String> candidates,
) {
  final items = List<TextEditingController>.from(
      candidates.map((c) => TextEditingController(text: c)));

  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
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
              Text('AI 拆解结果(可编辑/删除)',
                  style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (ctx, i) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: items[i],
                            decoration: const InputDecoration(
                                isDense: true, border: OutlineInputBorder()),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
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
                child: Text('全部添加为子任务 (${items.length})'),
              ),
            ],
          ),
        );
      });
    },
  );
}
```

- [ ] **Step 2: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 3: 提交**

```bash
git add lib/tasks/ai_breakdown_sheet.dart
git commit -m "feat(ai): 拆解结果预览编辑对话框"
```

### Task 6: 详情页接入"✨ AI拆解"按钮

**Files:**
- Modify: `lib/tasks/task_detail_page.dart`

- [ ] **Step 1: 在子任务区加 AI 拆解按钮**

修改 `lib/tasks/task_detail_page.dart`:
1. 顶部增加 import:
```dart
import '../data/ai/ai_service.dart';
import 'ai_breakdown_sheet.dart';
```
2. 在子任务标题那一行("手动加" TextButton 旁)增加一个 AI 拆解按钮。找到 Task 12 中"手动加"的 `TextButton.icon`,在其后追加:
```dart
                  TextButton.icon(
                    icon: const Icon(Icons.auto_awesome),
                    label: const Text('AI拆解'),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      showDialog(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => const Center(
                            child: CircularProgressIndicator()),
                      );
                      try {
                        final ai = ref.read(aiServiceProvider);
                        final candidates = await ai.breakdown(
                            title: task.title, notes: task.notes);
                        if (context.mounted) Navigator.pop(context); // 关 loading
                        if (!context.mounted) return;
                        final chosen =
                            await showAiBreakdownSheet(context, candidates);
                        if (chosen != null) {
                          for (final title in chosen) {
                            await repo.createTask(
                                userId: uid,
                                title: title,
                                parentId: task.id);
                          }
                        }
                      } on AiException catch (e) {
                        if (context.mounted) Navigator.pop(context);
                        messenger.showSnackBar(
                            SnackBar(content: Text(e.message)));
                      } catch (_) {
                        if (context.mounted) Navigator.pop(context);
                        messenger.showSnackBar(const SnackBar(
                            content: Text('拆解失败,请重试或手动添加')));
                      }
                    },
                  ),
```

> 注意:`onPressed` 内多次 `await` 后使用 `context`,均已用 `context.mounted` 守卫;`messenger` 在异步前先取好,避免跨 async gap 用 context 取 messenger。

- [ ] **Step 2: 静态分析**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 3: 提交**

```bash
git add lib/tasks/task_detail_page.dart
git commit -m "feat(ai): 详情页接入 AI 拆解按钮与预览-确认流程"
```

---

## Chunk 3: 端到端验证

### Task 7: 全量测试 + 手动验证

- [ ] **Step 1: 跑全部单测**

Run: `flutter test`
Expected: 全部 PASS。

- [ ] **Step 2: AI 拆解正常路径(macOS)**

`flutter run -d macos` → 登录 → 新建一个大任务(如"筹备团队分享会")→ 进详情 → 点"AI拆解"。
Expected: 出现 loading → 弹出预览对话框,含 3–8 条候选子任务;可编辑其中一条、删除一条 → 点"全部添加" → 子任务出现在详情页子任务列表。

- [ ] **Step 3: 拆解结果随同步上行**

下拉刷新今日首页(触发同步)→ Supabase SQL Editor 查 `select title, parent_id from tasks where parent_id is not null;`。
Expected: AI 生成的子任务已同步到云端,`parent_id` 指向大任务。

- [ ] **Step 4: 失败路径**

临时把 Edge Function 的密钥设错(`supabase secrets set DEEPSEEK_API_KEY=bad` 再 deploy),或断网,再点 AI 拆解。
Expected: 关闭 loading 后底部 SnackBar 显示友好错误(如"拆解失败,请重试或手动添加"),App 不崩溃,仍可手动添加子任务。验证完把密钥改回正确值并重新部署。

- [ ] **Step 5: iOS 复验**

`flutter run -d iphone` → 同账号 → 对某任务执行 AI 拆解。
Expected: 流程一致,子任务生成成功。

> 完成本计划后,四个计划全部落地:App 具备任务/子任务/评论管理、四态状态切换(平台差异化手势)、今日汇总首页、离线优先 + 多设备同步、AI 拆解。项目 MVP 完成。
