# Todos

**简洁优雅的任务管理，AI 助你拆解复杂目标。**

> 支持 iPhone、iPad、Mac，离线优先，数据实时同步。用 AI 将大任务一键拆解为可执行的子任务，让每件事都有清晰的下一步。

## 功能

- **四态任务管理** — 未开始、进行中、已完成、已删除。左右滑动或点击切换状态，操作直觉化。
- **今日首页** — 自动归类为「今日要完成」「进行中」「未开始」三个分区，一目了然。
- **子任务 + 评论** — 为每项任务添加子步骤和备注，层层分解。
- **AI 拆解** — 一键将大任务拆解为多个可执行的子任务（DeepSeek）。
- **离线优先** — 无网络也能正常使用，数据在本地 SQLite 中即时响应。
- **双向同步** — 联网后自动同步到 Supabase，多设备数据一致，基于 LWW（Last-Write-Wins）冲突策略。
- **邮箱登录** — 输入邮箱即可自动登录注册，无需密码和验证邮件。

## 技术栈

| 层 | 技术 |
|---|---|
| 框架 | Flutter 3.44 (Dart) |
| 本地数据库 | Drift (SQLite) |
| 云端后端 | Supabase (Postgres + REST/Realtime) |
| AI | DeepSeek Chat API |
| 平台 | iOS / iPadOS / macOS |
| 同步策略 | LWW (Last-Write-Wins) 离线优先 |

## 项目结构

```
lib/
├── main.dart              # App 入口，MaterialApp 配置
├── config/                # Supabase 客户端、常量
├── auth/                  # 邮箱认证（登录/注册/登出）
├── data/                  # Drift 数据库、表定义、DAO、同步队列、AI Service
├── home/                  # 今日首页（三个分区）
├── tasks/                 # 任务列表、详情页、AI 拆解面板
└── ui/                    # 通用 UI 组件（状态图标、主题颜色、滑动操作）
supabase/
└── functions/             # Edge Functions（breakdown-task）
```

## 快速开始

### 环境要求

- Flutter 3.44+
- Xcode 16+ (macOS, 用于 iOS/macOS 构建)
- Supabase 项目 + DeepSeek API Key (用于 AI 拆解)

### 配置

```bash
# 1. 克隆项目
git clone <repo-url> && cd todolist

# 2. 安装依赖
flutter pub get

# 3. 配置环境变量
cp .env.example .env
# 编辑 .env 填入 SUPABASE_URL、SUPABASE_ANON_KEY、DEEPSEEK_API_KEY

# 4. 初始化数据库（Supabase 端）
# 运行 supabase/migrations/ 下的 SQL 迁移

# 5. 运行
flutter run -d macos     # macOS
flutter run -d iphone     # iOS 模拟器或真机
```

### 部署 Supabase Edge Function

```bash
cd supabase/functions/breakdown-task
supabase functions deploy breakdown-task --project-ref <your-ref>
```

## App Store 信息

### 宣传文本 (Promotional Text)

> 简洁优雅的任务管理，AI 助你拆解复杂目标。离线可用，多设备同步，让每件事都有清晰的下一步。

### 描述 (Description)

Todos 是一款简洁高效的任务管理工具，帮你理清工作与生活中的每一件事。

**四态管理，一目了然**
每项任务可在「未开始、进行中、已完成、已删除」四个状态间自由切换。今日首页自动将任务归类，让你一眼看清该做什么。

**AI 智能拆解**
面对复杂目标无从下手？一键让 AI 将大任务拆解为多个可执行的子步骤。基于 DeepSeek，智能分解，层层推进。

**子任务 + 评论**
为每项任务添加子步骤和备注，随时记录想法，让每个任务都有清晰的执行路径。

**离线优先，实时同步**
无网络也能流畅使用，数据存储在本地 SQLite 中即时响应。联网后自动同步至云端，基于 LWW（Last-Write-Wins）策略保证多设备数据一致。

**无需密码，邮箱即登**
输入邮箱即可自动登录注册，无需密码和验证邮件，简单安全。

**支持 iPhone、iPad、Mac**
一份代码，三端适配。无论在哪台设备上，都能获得一致流畅的体验。

### 关键词 (Keywords)

任务管理,待办事项,日程,提醒,G TD,todo,时间管理,效率,计划,目标,清单,备忘录,AI,人工智能,拆解

## 截图

| iPhone | iPad | Mac |
|--------|------|-----|
| ![iPhone](docs/image/iphone_6_1inch.png) | ![iPad](docs/image/ipad.png) | ![Mac](docs/image/mac_full.png) |

## 许可

MIT
