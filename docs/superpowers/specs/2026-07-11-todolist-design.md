# 个人任务待办 App 设计文档

- 日期: 2026-07-11
- 状态: 已与用户确认,待评审

## 1. 目标

一个个人任务待办应用,支持:

- 任务:名称、截止时间、状态(未开始/进行中/完成/作废)、初始描述
- 子任务(任务可拆出可执行的小任务)
- 评论/追加信息(随时间累积的信息流)
- AI 拆解:借助 AI 把一个大任务拆成可执行的小任务
- 每日汇总:打开 App 显示今日要完成的任务和进行中的任务
- 离线优先:离线可用,联网时同步数据

## 2. 技术栈

- 前端: Flutter (iOS + macOS)
- 后端: Supabase(邮箱认证 Auth / Postgres / 行级安全 RLS)
- 本地存储: Drift (SQLite),支持离线优先
- AI: DeepSeek(通过 Supabase Edge Function 中转)
- 提醒: App 内每日汇总(不使用系统推送通知)

## 3. 整体架构

```
┌─────────────────────────────────────┐
│   Flutter App (iOS + macOS)          │
│   登录/注册 · 今日首页 · 全部任务     │
│   任务详情(子任务/评论/AI拆解)       │
│              读写 ↕                    │
│   ┌────────────────────────────┐     │
│   │ 本地数据库 (Drift/SQLite)   │     │  ← 永远先读写本地,离线可用
│   │  tasks / task_comments      │     │
│   │  + sync_status 同步字段     │     │
│   └───────────┬────────────────┘     │
│               │ 联网时双向同步         │
└───────────────┼──────────────────────┘
                │  anon key(仅此)
                ▼
        ┌────────────────┐   ┌──────────────────┐
        │ Supabase        │   │ Supabase Edge    │
        │ - Auth(邮箱)    │   │ Function         │
        │ - Postgres+RLS  │   │ (中转 DeepSeek,  │
        │ (云端权威副本)   │   │  藏住 API key)   │
        └────────────────┘   └──────────────────┘
```

### 安全原则(关键)

- Flutter 客户端**只**使用 anon key。
- 服务端密钥(service_role / secret / jwt / postgres 密码 / DeepSeek key)**绝不**打包进客户端——客户端可被反编译。
- 每个账号只能读写自己的数据,由 Supabase RLS 行级安全策略保证。
- DeepSeek 调用通过 Edge Function 中转,DeepSeek API key 存在服务端。
- `.env` 中现有的服务端密钥仅用于服务端/部署,不进 Flutter 构建产物。

## 4. 数据模型

云端(Supabase Postgres)与本地(Drift)表结构一致,本地额外增加同步字段。

### tasks 表

| 字段 | 类型 | 说明 |
|------|------|------|
| `id` | uuid (PK) | 主键,自动生成 |
| `user_id` | uuid (FK→auth.users) | 归属账号,RLS 靠它隔离 |
| `parent_id` | uuid (FK→tasks.id, 可空) | 空=顶级任务,非空=子任务 |
| `title` | text | 任务名称(不能为空) |
| `notes` | text (可空) | 任务初始描述 |
| `status` | text | `todo` / `doing` / `done` / `cancelled` |
| `due_at` | timestamptz (可空) | 截止时间 |
| `sort_order` | int | 同级排序。新建时取同级当前最大值 +1;拖动重排时改本地 `sort_order` 并按 LWW 同步 |
| `created_at` | timestamptz | 默认 now() |
| `updated_at` | timestamptz | 编辑时间。**由客户端写入**,服务端同步 upsert 时不得覆盖(见 §7 LWW) |
| `deleted_at` | timestamptz (可空) | 软删除墓碑。非空=已删除。删除时置为 now(),不物理删行(见 §7 删除同步) |

### task_comments 表

| 字段 | 类型 | 说明 |
|------|------|------|
| `id` | uuid (PK) | 主键 |
| `task_id` | uuid (FK→tasks.id) | 所属任务 |
| `user_id` | uuid (FK→auth.users) | 归属账号,RLS 隔离 |
| `content` | text | 评论/追加信息内容 |
| `created_at` | timestamptz | 追加时间,默认 now()。评论**只追加、不修改、不单独删除**,以此作为下行同步键 |

### 本地库额外字段(仅本地 Drift)

- `sync_status`:`synced` / `pending`(有本地未同步改动,含新增/修改/软删除)
- `tasks` 的 `updated_at` 与 `deleted_at` 云端本地共用同一字段做同步比较;`task_comments` 只有 `created_at`,只追加不改。

### 派生查询与软删除

- 所有查询默认加 `WHERE deleted_at IS NULL`,已删除的行不展示。
- `tasks` 云端与本地均**软删除**(置 `deleted_at`);`task_comments` 只追加不删除,故无软删除。物理清理留待后续(YAGNI,§10)。
- **应用层级联软删除**:软删父任务时,应用同时把它的**所有后代子任务**(递归,因 `parent_id` 允许多层嵌套)的 `deleted_at` **与 `updated_at`** 一并置为同一时间戳,并标记 `sync_status = pending`——这样子任务的删除才能随上行/下行正常同步到其他设备(下行按 `updated_at` 拉取,若不 bump 会漏)。数据库 FK 不带 `ON DELETE CASCADE`(软删除不触发级联)。评论只追加不删,父任务被软删后其评论自然随父任务一起从界面消失,无需单独处理。

### RLS 策略

- `tasks`:4 条策略(select/insert/update/delete),统一条件 `auth.uid() = user_id`。
- `task_comments`:因评论只追加,仅 select + insert 两条策略(不给 update/delete),统一条件 `auth.uid() = user_id`。
- `task_comments` 冗余存 `user_id`,使 RLS 直接生效,无需 join `tasks` 验证归属。

### 派生查询

- **今日要完成**:`due_at` 在今天 且 `status ∈ {todo, doing}`。
- **进行中**:`status = doing`。
- 首页同时展示这两组。

## 5. 界面结构

### 5.1 登录/注册页

- 邮箱 + 密码,Supabase Auth。注册后收验证邮件。
- token 过期自动跳回登录页。

### 5.2 今日首页(登录后默认)

```
┌────────────────────────────┐
│  今天 · 2026-07-11          │
│  ▸ 今日要完成 (due=今天)    │
│    ☐ 写周报        18:00    │
│    ◐ 改bug         今天     │
│  ▸ 进行中 (doing)           │
│    ◐ 学Flutter              │
│  [汇总: 今日3个 进行中2个]  │
└────────────────────────────┘
```

### 5.3 全部任务页

- 顶级任务列表,可按状态筛选。
- 右下角 `+` 新建任务。点击进入详情。

### 5.4 任务详情页

```
┌────────────────────────────┐
│  标题 / 状态切换 / 截止时间  │
│  初始描述 (notes)           │
│  ── 子任务 ──               │
│    ☐ 子任务1  ◐ 子任务2     │
│    [+ 手动加]  [✨ AI拆解]   │
│  ── 评论/追加信息 ──        │
│    · 12:30 联系了客户        │
│    · 14:00 等对方回复        │
│    [输入框: 追加一条...]    │
└────────────────────────────┘
```

- 评论按 `created_at` 升序展示,像日志一样往下追加。

### 5.5 状态切换交互(列表页与详情页共用同一更新逻辑)

- **详情页**:分段控件/下拉,完整四态选择。
- **列表页(通用)**:点状态图标快速循环三态(未开始 → 进行中 → 完成)。
- **iOS(触摸)**:
  - 右滑 = 快速标记完成(最高频)。
  - 左滑 = 露出更多状态按钮(进行中/未开始/作废)。
- **macOS(鼠标/触控板)**:点状态图标切换 + 右键菜单选完整四态。
- 平台判断用 `Platform.isIOS` 或响应式布局适配。

## 6. AI 拆解流程

1. 详情页点 `✨ AI拆解`。
2. Flutter 带 anon key + 用户登录 token 调用 Supabase Edge Function,传任务标题 + 描述。
3. Edge Function 用服务端存的 DeepSeek key 调 DeepSeek,提示词要求把大任务拆成 3–8 个可执行小步骤,返回 JSON 数组。
4. Edge Function 校验返回是合法 JSON 数组,不合法则返回友好错误。
5. Flutter 收到后**预览给用户**,用户可编辑/删减,确认后批量插入为子任务(初始 `status = todo`,`sort_order` 按返回顺序递增;先写本地库,再随同步上行)。

关键点:AI 返回先确认再入库,不直接写。

## 7. 离线优先与同步

### 读写路径

- App 永远先读写本地 Drift 库,离线也能用。
- 联网时后台把本地变更同步到 Supabase,并拉取云端更新。

### 同步逻辑

- **上行**:把本地 `sync_status = pending` 的记录 upsert 到 Supabase(含被软删除、即 `deleted_at` 非空的行)。上行时客户端一并写入自己的 `updated_at` / `deleted_at`,**服务端不得用触发器覆盖这两个时间戳**——否则记录的是同步时间而非编辑时间,会破坏 LWW。
- **下行**:拉取 Supabase 上 `updated_at` 比本地记录新的 `tasks` 行(软删除表现为 `deleted_at` 非空的一次普通更新,会随下行正常传播到其他设备,不会出现"删了但别的设备发现不了"),以及本地没有的新 `task_comments`(按 `created_at`;评论只追加,无删除/修改,故无需下行更新)。
- **触发时机**:App 启动、网络恢复、手动下拉刷新。
- **同步键**:`tasks` 用 `updated_at`(可变,LWW);`task_comments` 只追加不修改,用 `created_at`(不参与 LWW)。

### 冲突处理:最后写入胜出(Last-Write-Wins)

- 同一条 `tasks` 记录两端都改过时,比较 `updated_at`,谁新用谁(删除也是一次带 `updated_at` 的更新,同样参与比较)。
- 适用个人单人多设备场景,实现简单。
- 已知代价:
  - 两台设备同时离线改同一条时,较早的改动会被覆盖丢失。字段级合并对个人工具不划算,故不做。
  - LWW 依赖设备时钟,设备间时钟偏差可能让"较新"判断不准。个人多设备场景可接受,不引入向量时钟等复杂方案。

## 8. 错误处理

- **网络/离线**:因离线优先,读写走本地不受影响;同步失败静默重试,不打断使用。
- **认证失效**:token 过期自动跳回登录页。
- **AI 拆解失败**:Edge Function 超时或 DeepSeek 报错时提示"拆解失败,请重试或手动添加子任务",不阻塞手动添加。
- **AI 返回格式异常**:Edge Function 端校验,脏数据不进 App。
- **输入校验**:任务标题不能为空;截止时间可空。

## 9. 测试策略

- **数据层单元测试**:任务/子任务/评论的增删改查、状态切换、"今日任务"筛选逻辑。
- **同步引擎测试**:上行/下行、pending 标记、LWW 冲突比较、离线→联网切换。
- **Edge Function 测试**:prompt 构造、DeepSeek 返回解析、异常处理。
- **Widget 测试**:今日首页、任务详情页渲染与交互(含 iOS 滑动手势)。
- **RLS 验证**:确认 A 账号无法读写 B 账号数据(安全关键)。
- **手动验证**:iOS 模拟器 + macOS 跑通 登录→建任务→AI拆解→切状态→离线改动→联网同步→看每日汇总 完整流程。

## 10. 明确不做(YAGNI)

- 不做系统推送通知(APNs)/服务端定时任务——提醒改为 App 内每日汇总。
- 不做字段级冲突合并——用 LWW。
- 不做多人协作/共享任务——个人单人使用,多设备靠同步。
- 不做软删除墓碑的物理清理/垃圾回收——首版保留 `tasks` 墓碑行,量大后再议。
- 不做 Android/Web——首版仅 iOS + macOS。
