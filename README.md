# ReadFlow — 离线优先跨平台英语精读学习 App

> **现代杂志精读风（零渐变） · Android / iOS / Web H5 单工程同源 · 本地 SQLite 离线优先 · 60fps 原生合成层动效 · 完整数据埋点与本地 SQL 分析看板**

ReadFlow 是一款基于 **Flutter 3.50.4 / Dart 3.14.4** 构建的跨平台英语精读学习应用，围绕「**流畅的阅读手感**」「**离线优先数据可靠性**」「**可扩展同步架构**」与「**严谨可验证的数据埋点体系**」四大核心工程能力打造，零后端依赖即可在真机、模拟器与浏览器上完整跑通全业务闭环。

---

## 目录

1. [项目概览与默认体验账号](#1-项目概览与默认体验账号)
2. [技术选型与理由](#2-技术选型与理由)
3. [本地启动与运行步骤](#3-本地启动与运行步骤)
4. [系统架构说明](#4-系统架构说明)
5. [本地数据库表结构、索引与迁移策略](#5-本地数据库表结构索引与迁移策略)
6. [动效清单、关键参数与不丢帧验证](#6-动效清单关键参数与不丢帧验证)
7. [数据埋点与分析方案](#7-数据埋点与分析方案)
8. [工程化、CI 与打包 / 签名 / 上架方案](#8-工程化ci-与打包--签名--上架方案)
9. [演示素材清单与录屏脚本](#9-演示素材清单与录屏脚本)
10. [已知缺陷与后续优化思路](#10-已知缺陷与后续优化思路)

---

## 1. 项目概览与默认体验账号

### 核心能力一览
- **本地鉴权与会话恢复**：登录 / 注册、随机盐 SHA-256 哈希、类 JWT（HS256）Token 持久化与冷启动离线恢复、401 自动登出。
- **发现阅读与全文检索**：4 分类（科技 / 商业 / 文化 / 日常）× 4 难度（A2 / B1 / B2 / C1）筛选、每页 6 条分页加载（带页码/总数指示与触底紧凑骨架屏）、虚拟滚动与封面按需解码、下拉刷新、柔和微光 Shimmer 骨架屏、本地 SQLite 全文搜索（标题 / 摘要 / 已缓存正文内联高亮 + 最近 10 条持久化搜索历史）。
- **杂志精读阅读器**：全宽通栏封面与滚动联动吸顶导航栏、4 档字号（15/17/19/21 sp）× 3 档行距（1.5/1.75/2.0）× 3 套主题（日间 / 护眼 / 夜间）实时持久化、段落锚点精准恢复、四重防丢进度落库、99% 完读边界、文末完读庆祝与上下篇切换。
- **长按取词与生词本闭环**：英文分词与原句上下文提取、1,648 词离线英汉词典（含英语词形还原与未命中兜底）、收藏弹跳微交互、生词本搜索高亮与软删除复活幂等、一键「跳回原文」定位并 1.5s 脉冲高亮目标词（兼容变形词匹配）。
- **四大核心动效**：封面/标题共享元素转场、全屏手势跟手右滑缩放与物理弹簧取消回弹、列表首屏 Stagger + 正文协同入场、三段式自绘完读礼花与一笔画勾、收藏弹跳粒子与滑动分类 Tab 指示器。
- **离线同步与数据埋点**：`sync_outbox` 出队 + 领域语义/LWW 冲突合并；10 类埋点全链路挂载、SQLite 离线队列 + 指数退避重试、内置「埋点调试与分析」面板及 3 条真实 SQLite 分析查询可视化。

### 默认演示账号与本地 Mock 鉴权校验说明

| 项 | 值 |
| :--- | :--- |
| **默认演示邮箱** | `demo@readflow.app` |
| **默认演示密码** | `Demo123456` |
| **默认昵称** | `Demo Reader` |
| **自助注册** | 支持在注册页创建任意本地新账号（多账号阅读进度、生词本与同步出队数据在 SQLite 内按 `user_id` 严格隔离） |

**统一远端契约与本地 Mock 鉴权链路（`RemoteDataSource` + `MockRemoteDataSource` + `PasswordHasher` + `MockTokenService`）**：
1. **前后端边界解耦**：登录（`login`）、注册（`register`）、会话校验（`fetchCurrentUser`）、分页列表（`fetchArticlePage`）、关键词搜索（`searchArticles`）、正文拉取（`fetchArticleDetail`）与同步（`syncReadingProgress` / `syncVocabulary`）全部收口于 `RemoteDataSource` 抽象接口；业务 `AuthRepository` / `ArticleRepository` / `ReaderRepository` 仅负责「在线调用远端并写回本地 SQLite 缓存、离线无缝降级读本地」。未来接入真实服务器只需新增 `HttpRemoteDataSource implements RemoteDataSource` 并在 `remoteDataSourceProvider` 处替换一行实现。
2. **密码加盐哈希与 HS256 Token 签发**：在 `MockRemoteDataSource` 内部使用 `Random.secure()` 生成 16 字节随机盐计算 `SHA-256(password + salt)`（常量时间校验），签发 3 段标准无填充 Base64URL JWT（`sub/email/iat/exp/jti` + HMAC-SHA256 签名），客户端将 Token 持久化至 `SharedPreferences` 并缓存用户公开资料到 SQLite。
3. **冷启动在线校验 + 离线恢复**：重启 App 先完成单事务幂等种子导入并校验本地 JWT 格式与 `exp` 有效期；在线时调用 `remote.fetchCurrentUser(token)` 验签并刷新用户资料，处于飞行模式时直接凭本地缓存用户与有效 JWT 恢复登录态。
4. **远端 401 拦截**：`MockRemoteDataSource` 的所有受保护端点统一校验 `Authorization: Bearer <token>`，签名篡改或过期抛出 `UnauthorizedException(401)` 并回调 `AuthController.handleUnauthorized()` 自动清理失效凭证退回登录页。

---

## 2. 技术选型与理由

| 维度 | 选型方案 | 选型理由与权衡 |
| :--- | :--- | :--- |
| **跨端框架** | **Flutter 3.50.4 / Dart 3.14.4** | 自绘 Skia/Impeller 渲染管线在 Android、iOS、Web 三端像素级一致；共享元素 `Hero`、物理弹簧 `SpringSimulation` 与自绘 `CustomPainter` 无需桥接原生线程即可稳定 60fps；单代码库天然覆盖移动双端 + H5。 |
| **状态管理** | **flutter_riverpod (^3.5.0)** | 编译期类型安全、无 `BuildContext` 侵入、细粒度 `StreamProvider` / `NotifierProvider` 订阅天然契合 Drift 响应式 SQLite 查询流，且支持在测试中通过 `ProviderScope.overrides` 无缝注入内存数据库与 Mock 远端层。 |
| **本地存储** | **Drift (^2.36.0) + drift_flutter (^0.3.1) + SharedPreferences (^2.5.6)** | Drift 提供类型安全 SQLite 建表、版本迁移、`customSelect` 复杂分析 SQL（含 `json_extract` / CTE）与响应式 `.watch()` 流；业务代码零 `dart:io` 依赖，原生端使用 SQLite，Web 端通过 `web/sqlite3.wasm`（3.9.4）+ `web/drift_worker.js`（2.36.0）持久化至 IndexedDB（不依赖 COOP/COEP 响应头）；轻量偏好（主题、字号、Token、搜索历史、设备 ID）存放于 `SharedPreferences`。 |
| **动效引擎** | **Flutter 原生合成层 + `PageRoute` + `SpringSimulation` + `CustomPainter`** | 零外部 Lottie/Rive 资源体积与运行时解析开销，100% 离线可用；手势直接驱动 `PageRoute.controller` 可与 `HeroController` 原生无缝接力；动画帧仅变更合成层属性（`Transform` / `Opacity` / `ClipRRect` / `CustomPaint` / `ShaderMask`）并配合 `RepaintBoundary` 隔离重绘。 |
| **网络监听** | **connectivity_plus (^7.3.2)** | 原生支持 Android / iOS / Web 三端真实系统网络状态监测（自动感知手机系统飞行模式、Wi-Fi/移动数据断开与浏览器断网），并与「埋点调试与数据分析」页的手动模拟断网开关组合判定（`systemOffline \|\| simulatedOffline`），恢复联网后自动触发离线埋点补报。 |

---

## 3. 本地启动与运行步骤

### 3.1 环境要求
- Flutter SDK `3.50.4`（Dart SDK `^3.14.4`）
- Android 运行/打包：JDK 17 + Android SDK（Android Studio / 命令行工具）
- iOS 运行/打包：macOS + Xcode 15+ + CocoaPods
- Web H5 运行：Chrome 浏览器

### 3.2 安装依赖与代码生成
```bash
# 1. 拉取依赖
flutter pub get

# 2. （如修改过 Drift 表结构）重新生成 app_database.g.dart
dart run build_runner build --delete-conflicting-outputs
```

### 3.3 多端启动与构建命令
```bash
# Android 真机 / 模拟器运行
flutter run -d android

# iOS 真机 / 模拟器运行（需 macOS）
flutter run -d ios

# Web H5 运行（内置 web/sqlite3.wasm + web/drift_worker.js，IndexedDB 持久化）
flutter run -d chrome

# Profile 模式真机帧率采样
flutter run --profile -d android

# 发布构建
flutter build web --release
flutter build apk --release
```

### 3.4 内置离线种子数据说明
首次启动由 `SeedLoader.ensureSeeded` 在**单个数据库事务**中通过 `insertOrIgnore` 幂等导入：
- **16 篇英文精读文章**（`assets/data/seed_articles.json`）：完整覆盖 **4 分类 × 4 难度**（`tech` / `business` / `culture` / `daily` × `A2` / `B1` / `B2` / `C1`），每篇 5~8 个自然段。
  - **8 篇预缓存（`pre_cached: true`，4 分类各 2 篇）**：首次启动即写入正文并标 `is_cached = 1`，卡片展示绿色「已缓存」标签，安装后直接断网即可阅读；
  - **8 篇未预缓存（`pre_cached: false`）**：首次启动仅写入元信息（`is_cached = 0`），联网打开时按需拉取正文落库。
- **1,648 条离线英汉词典**（`assets/data/dictionary.json`）：含 IPA 音标、词性、中英释义、例句，支持常见英语词形还原（复数、三单、过去式、分词、比较级、副词及不规则动词）+ 未命中兜底释义。
- **16 张本地封面图**（`assets/images/cover_01.png` ~ `cover_16.png`）：800×450 现代杂志扁平零渐变插画 PNG，零外链依赖。

### 3.5 飞行模式离线全链路验收步骤
> App 已通过 `connectivity_plus` 接入系统真实网络监听（`NetworkStatusState.isOffline = systemOffline || simulatedOffline`）：真机直接下拉系统控制中心开启/关闭飞行模式即可自动切换离线态并在恢复联网后自动补报埋点；「模拟断网 / 离线模式」调试开关统一收口于「**我的 → 埋点调试与数据分析**」，方便 H5 与模拟器快速验证。

1. 启动 App，使用演示账号 `demo@readflow.app` / `Demo123456` 登录进入首页。
2. **进入离线态**：真机直接下拉系统控制中心开启**系统飞行模式**（或在 H5 / 模拟器进入「我的 → 埋点调试与数据分析」开启「**模拟断网 / 离线模式**」开关，顶部状态胶囊会准确区分显示 `系统离线` 或 `模拟离线`）。
3. 回到「阅读」Tab：观察预缓存文章显示「已缓存」标签；点击未缓存文章（如第 4 篇）验证展示友好离线提示不白屏；再点击预缓存文章 `How Quiet Cities Redesign Urban Soundscapes` 进入阅读页。
4. 体验正文排版（点击顶栏 `Aa` 切换字号/行距/护眼或夜间主题）、长按英文单词查词并点击收藏、向下滚动至文末点击「**阅读完成**」触发三段式自绘庆祝弹窗。
5. 切至「生词本」Tab 查看已收藏词并点击「**跳回原文 →**」验证自动滚动定位与 1.5s 脉冲高亮。
6. 切至「我的」Tab 观察「已精读 / 累计时长 / 生词收藏」与「待同步条数」实时更新；进入「**埋点调试与数据分析**」查看离线 `pending` 事件队列与 3 项实时 SQL 看板；关闭系统飞行模式（或关闭调试模拟开关）验证顶部状态切回 `在线` 并自动补报离线埋点，再回到「我的」点击「同步」验证出队清空。

---

## 4. 系统架构说明

### 4.1 Offline-First 分层架构图

```mermaid
flowchart TB
    subgraph UI["UI 表现层（Material UI + ReadFlow 三套零渐变主题）"]
        AuthUI["LoginPage / RegisterPage"]
        HomeUI["ArticleListPage / ArticleSearchPage"]
        ReaderUI["ArticleReaderPage + WordLookupSheet + Celebration"]
        VocabUI["VocabularyListPage / VocabularyDetailPage"]
        ProfileUI["ProfilePage / AnalyticsDebugPage (3 SQL Charts)"]
    end

    subgraph State["状态与动效路由层（Riverpod + InteractiveArticleRoute）"]
        AuthState["AuthController"]
        ListState["ArticleListController / ReaderSettingsController"]
        AnimRoute["InteractiveArticleRoute + Hero + Stagger + ReadingTimer + ImpressionTracker"]
    end

    subgraph Domain["仓库、同步与埋点 SDK 层"]
        Repos["AuthRepository / ArticleRepository / ReaderRepository / VocabularyRepository"]
        Sync["SyncEngine (reading_progress 语义合并 / vocabulary LWW 墓碑)"]
        Analytics["AnalyticsService + SessionManager (30s) + AnalyticsQueries (3 SQL)"]
    end

    subgraph Storage["单一本地数据源（Offline-First）"]
        SQLite[("Drift SQLite (v2, 6 Tables)\nNative SQLite / Web WASM IndexedDB")]
        KV[("SharedPreferences\nToken / 排版偏好 / 搜索历史 / DeviceID")]
        Assets["Offline Seed JSON + 1,648 Dict + 16 Covers"]
    end

    subgraph Remote["可替换远端抽象层（RemoteDataSource）"]
        MockAPI["MockRemoteDataSource (Auth / 分页 / 搜索 / 正文 / 同步 / 401)"]
        MockLog["MockAnalyticsEndpoint (event_id 幂等去重 / 失败模拟)"]
    end

    UI --> State --> Domain
    Domain --> SQLite
    Domain --> KV
    Assets --> SQLite
    Repos -. "在线优先拉取并写回缓存 / 离线降级本地" .-> MockAPI
    Sync -. "出队同步 / 冲突收敛" .-> MockAPI
    Analytics -. "批量 20 条 / 指数退避" .-> MockLog
```

### 4.2 代码目录结构
```text
lib/
├── main.dart                         # 应用入口（ProviderScope）
├── app/
│   ├── app.dart                      # 根组件、冷启动鉴权恢复、前后台会话埋点与恢复在线自动补报
│   ├── main_shell_page.dart          # IndexedStack + 底部 3 Tab 导航壳 + 底层视差容器
│   ├── router.dart                   # 统一路由入口（pushArticleReader / replaceArticleReader）
│   └── theme.dart                    # 日间 / 护眼 / 夜间三套零渐变 Design Tokens
├── core/
│   ├── analytics/                    # 埋点 SDK（models / session_manager / reading_timer / impression_tracker / analytics_service / analytics_queries / providers）
│   ├── animations/                   # 动效模块（anim_constants / interactive_route / stagger_item / celebration_overlay / bounce_button / shimmer_box）
│   ├── db/                           # Drift 数据库（app_database / schema.sql / seed_loader / offline_dictionary / database_providers）
│   ├── mock/                         # Mock 远端与同步（mock_token_service / connectivity_service / mock_remote_client / sync_engine）
│   └── utils/                        # 工具类（password_hasher / word_tokenizer）
└── features/
    ├── auth/                         # 登录、注册、Token 鉴权与冷启动恢复
    ├── articles/                     # 首页文章列表、滑动分类 Tab、进度环、全文搜索
    ├── reader/                       # 精读阅读器、排版设置、长按取词、完读庆祝
    ├── vocabulary/                   # 生词本列表、生词详情与跳回原文定位
    └── profile_debug/                # 「我的」页面与埋点调试 / SQL 分析看板
```

### 4.3 数据流向、防丢进度与冲突合并策略
1. **四重防丢进度落库（进程被杀不丢进度）**：
   - 滚动停止 `300ms` 防抖异步 `UPSERT`（记录 `progress_ratio`、`scroll_offset`、`anchor_paragraph_idx`）；
   - 有效阅读每 `5s` 心跳原子累加 `total_read_seconds` 并落库；
   - `AppLifecycleListener` 在 `onInactive` / `onPause` 立即触发高优先级异步写库；
   - 退出页面 `dispose` 或切换上下篇前触发最终异步落库。
   - **完读边界**：未点击「阅读完成」前 `progress_ratio` 上限锁定 `0.99`；点击后才置 `1.0`、`is_completed = 1` 并首次写入 `completed_at`（重复点击不覆盖）。
2. **按需缓存与版本号失效拉新**：
   - 命中条件：本地 `is_cached == 1 && cached_version >= remote_version`（或离线且已缓存）时零网络直接读取 SQLite；
   - 在线检测到 `is_cached == 0` 或 `remote_version > cached_version` 时，拉取最新正文并覆盖更新 `content` / `cached_version`，**完整保留用户已有阅读进度与生词记录**。
3. **离线同步出队（`sync_outbox`）与冲突合并（`SyncEngine`）**：
   - 离线修改阅读进度或生词时，按 `(user_id, entity_type, entity_key)` 幂等合并写入 `sync_outbox`（保留首次离线基线 `base_version`）。
   - **`reading_progress`（领域语义合并 + LWW）**：当远端 `version > local.base_version` 时：
     - `total_read_seconds = max(local, remote)`（单调不回退）；
     - `is_completed = (local == 1 || remote == 1) ? 1 : 0`（完读不丢失）；
     - `completed_at = min_non_null(local, remote)`（保留最早完读时间）；
     - `scroll_offset` / `anchor_paragraph_idx` 与未完读 `progress_ratio` 按 `last_read_at` 较新者胜出（已完读则 `progress_ratio = 1.0`）；
     - `version = max(local.version, remote.version) + 1`，回写本地并更新云端收敛。
   - **`vocabulary`（时间戳 LWW + 软删除墓碑）**：同一 `(user_id, normalized_word)` 按 `updated_at` 较新者胜出；软删除保留 `deleted_at` 墓碑时间戳防止旧端离线数据复活已删除词，而更新时间更晚的再收藏则清除 `deleted_at` 恢复生效。

---

## 5. 本地数据库表结构、索引与迁移策略

### 5.1 完整建表 SQL 与索引（`schemaVersion = 2`，对齐 `lib/core/db/schema.sql`）

```sql
-- 1. 本地用户表（Mock 鉴权）
CREATE TABLE IF NOT EXISTS users (
  id TEXT NOT NULL PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  salt TEXT NOT NULL,
  nickname TEXT NOT NULL,
  created_at INTEGER NOT NULL
);

-- 2. 文章表（列表元信息与正文按需缓存分离 + 版本号失效更新）
CREATE TABLE IF NOT EXISTS articles (
  id TEXT NOT NULL PRIMARY KEY,
  title TEXT NOT NULL,
  subtitle TEXT NOT NULL,
  summary TEXT NOT NULL,
  content TEXT NOT NULL DEFAULT '',
  cover_asset TEXT NOT NULL,
  category TEXT NOT NULL,
  difficulty TEXT NOT NULL,
  word_count INTEGER NOT NULL,
  estimated_minutes INTEGER NOT NULL,
  published_at INTEGER NOT NULL,
  remote_version INTEGER NOT NULL DEFAULT 1,
  cached_version INTEGER NOT NULL DEFAULT 0,
  is_cached INTEGER NOT NULL DEFAULT 0,
  cached_at INTEGER,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_articles_filter
  ON articles(category, difficulty, published_at DESC);

-- 3. 阅读进度表（按 user_id + article_id 联合主键，多账号隔离与幂等写入）
CREATE TABLE IF NOT EXISTS reading_progress (
  user_id TEXT NOT NULL,
  article_id TEXT NOT NULL,
  progress_ratio REAL NOT NULL DEFAULT 0.0,
  scroll_offset REAL NOT NULL DEFAULT 0.0,
  anchor_paragraph_idx INTEGER NOT NULL DEFAULT 0,
  is_completed INTEGER NOT NULL DEFAULT 0,
  completed_at INTEGER,
  total_read_seconds INTEGER NOT NULL DEFAULT 0,
  last_read_at INTEGER NOT NULL,
  version INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'dirty',
  PRIMARY KEY (user_id, article_id)
);
CREATE INDEX IF NOT EXISTS idx_progress_user_recent
  ON reading_progress(user_id, last_read_at DESC);

-- 4. 生词本表（软删除墓碑 + 唯一索引保证再收藏复活幂等）
CREATE TABLE IF NOT EXISTS vocabulary (
  id TEXT NOT NULL PRIMARY KEY,
  user_id TEXT NOT NULL,
  word TEXT NOT NULL,
  normalized_word TEXT NOT NULL,
  phonetic TEXT NOT NULL DEFAULT '',
  meaning TEXT NOT NULL,
  article_id TEXT NOT NULL,
  paragraph_idx INTEGER NOT NULL DEFAULT 0,
  sentence_context TEXT NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER,
  version INTEGER NOT NULL DEFAULT 1,
  sync_status TEXT NOT NULL DEFAULT 'dirty'
);
CREATE UNIQUE INDEX IF NOT EXISTS uniq_vocab_user_word
  ON vocabulary(user_id, normalized_word);
CREATE INDEX IF NOT EXISTS idx_vocab_user_active
  ON vocabulary(user_id, deleted_at, created_at DESC);

-- 5. 埋点事件队列表（event_id 主键保证去重幂等）
CREATE TABLE IF NOT EXISTS analytics_events (
  event_id TEXT NOT NULL PRIMARY KEY,
  event_name TEXT NOT NULL,
  session_id TEXT NOT NULL,
  user_id TEXT NOT NULL,
  device_id TEXT NOT NULL,
  app_version TEXT NOT NULL,
  platform TEXT NOT NULL,
  ts INTEGER NOT NULL,
  is_offline INTEGER NOT NULL DEFAULT 0,
  payload_json TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',
  retry_count INTEGER NOT NULL DEFAULT 0,
  next_retry_at INTEGER NOT NULL DEFAULT 0,
  last_error TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_events_dispatch
  ON analytics_events(status, next_retry_at, ts);
CREATE INDEX IF NOT EXISTS idx_events_analysis
  ON analytics_events(event_name, ts);

-- 6. 离线变更同步出队表（v2 增量迁移新增）
CREATE TABLE IF NOT EXISTS sync_outbox (
  id TEXT NOT NULL PRIMARY KEY,
  user_id TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_key TEXT NOT NULL,
  operation TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  base_version INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending',
  retry_count INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_outbox_pending
  ON sync_outbox(status, created_at);
```

### 5.2 索引设计说明
| 索引名 | 所属表与列 | 查询优化目标 |
| :--- | :--- | :--- |
| `idx_articles_filter` | `articles(category, difficulty, published_at DESC)` | 加速首页分类 + 难度筛选及按发布时间分页 |
| `idx_progress_user_recent` | `reading_progress(user_id, last_read_at DESC)` | 加速多账号阅读进度列表关联与最近阅读排序 |
| `uniq_vocab_user_word` | `UNIQUE vocabulary(user_id, normalized_word)` | 保证同用户同词唯一并支撑 `ON CONFLICT DO UPDATE` 软删复活幂等 |
| `idx_vocab_user_active` | `vocabulary(user_id, deleted_at, created_at DESC)` | 加速有效生词本列表查询（`deleted_at IS NULL`） |
| `idx_events_dispatch` | `analytics_events(status, next_retry_at, ts)` | 加速埋点上报队列扫描待发送与到达退避时间的批次 |
| `idx_events_analysis` | `analytics_events(event_name, ts)` | 加速近 7 日分布、漏斗与分难度分析 SQL 过滤 |
| `idx_outbox_pending` | `sync_outbox(status, created_at)` | 加速按入队顺序扫描待同步出队任务 |

### 5.3 版本迁移策略（`v1 → v2`）
- 通过 Drift `MigrationStrategy` 统一管理 `onCreate` 与 `onUpgrade(m, from, to)`：
  - **`v1`**：初始 5 张业务与埋点表；
  - **`v2`**：检查 `sqlite_master` 与 `PRAGMA table_info(reading_progress)`，无损创建 `sync_outbox` 表及 `idx_outbox_pending`，并为 `reading_progress` 无损增量添加 `anchor_paragraph_idx`（`DEFAULT 0`）与 `completed_at`（可空）列，随后补齐全部 7 条 `IF NOT EXISTS` 索引。
- 单元测试 `test/db_migration_and_idempotency_test.dart` 已通过手工构造 `PRAGMA user_version = 1` 旧库写入历史数据后打开 `AppDatabase.forTesting` 完成全自动升级无损回归校验。

---

## 6. 动效清单、关键参数与不丢帧验证

### 6.1 动效清单与参数规格（统一收口于 `lib/core/animations/anim_constants.dart`）

| # | 动效项 | 所属页面 | 实现方案 | 关键参数与选型理由 |
| :-: | :--- | :--- | :--- | :--- |
| **1** | **封面 & 标题共享元素转场** | 列表卡片 → 阅读详情 | `ArticleCoverHero`（`hero-cover-{id}`，`ClipRRect` 圆角 `16px ↔ 0px` 插值）+ `ArticleTitleHero`（`hero-title-{id}`，`Material(transparency)` + `TextStyleTween` `17px ↔ 24px`） | 正向 `320ms` / 反向 `280ms`，曲线 `Cubic(0.22, 1.0, 0.36, 1.0)`；彻底消除圆角跳变与飞行期黄色双下划线闪烁 |
| **2** | **手势跟手右滑返回 + 弹簧回弹取消** | 阅读详情 → 底层列表 | `InteractiveArticleRoute`（`opaque: false`）水平右滑直接驱动 `PageRoute.controller.value`（`1.0 → 0.0`）+ `SecondaryRouteParallax` | 位移 `0.65 * screenWidth`、缩放 `1.0 → 0.88`、圆角 `0 → 24px`、遮罩 `0.42 → 0.0`、底层视差 `0.96 → 1.0`；释放阈值 `p > 0.30 \|\| vx > 800px/s` 保持 `userGestureInProgress` 从当前松手位连续滑出淡出（遵循 Cupertino 规范避免半程 Hero 抢占导致列表封面闪烁跳动）；未达阈值以 `SpringSimulation(mass: 1, stiffness: 320, damping: 28)` 无过冲回弹；不干扰正文垂直滚动 |
| **3** | **列表 Stagger 渐入** | 首页文章列表 | `StaggerItem`（`Opacity` + `Transform.translate`）+ `batchId` 与已播集合防复用闪屏 | 步进延迟 `45ms`、单卡时长 `280ms`、`translateY: +18px → 0`，每批次仅首屏前 `6` 项播放，翻页及滚动复用静态渲染零闪屏 |
| **4** | **正文首屏协同入场** | 文章详情页 | 绑定 `ModalRoute.of(context)?.animation`（`AnimatedBuilder.child` 复用正文子树） | `Interval(0.35, 1.0, curve: Curves.easeOutCubic)`，前 35% 留给封面/标题飞行，后 65% 正文从 `+20px` 上移淡入 |
| **5** | **进度环与吸顶进度条** | 首页卡片 & 阅读页顶栏 | `ReadingProgressRing`（`CustomPainter` + `TweenAnimationBuilder`）+ 阅读页 `ValueNotifier` 驱动 `2.5px` `Transform.scale(scaleX)` | 进度插值 `240ms easeOutCubic`；未完读暖琥珀橘 `#E8833A`，完读切换松石绿 `#2E9E76` 满环与居中 `100%`，绝不触发正文 `setState` |
| **6** | **三段式自绘完读庆祝** | 阅读页完读弹窗 | `CelebrationDialogMotion` 单 `AnimationController` + `CelebrationCheckmarkPainter`（`PathMetric.extractPath`）+ `ConfettiPainter` | 总时长 `1200ms` + `HapticFeedback.mediumImpact()`：`0.0~0.35` 卡片 `easeOutBack` 缩放 `0.84 → 1.0`、`0.15~0.65` 圆环闭合与一笔画勾、`0.25~1.0` 28 颗纯色几何礼花重力抛洒 |
| **7** | **收藏形变弹跳微交互** | 长按取词底卡 | `BounceBookmarkButton`（`TweenSequence` + `_BookmarkBurstPainter`） | `340ms` 五段关键帧 `1.0 → 0.78 → 1.24 → 0.96 → 1.0` + `HapticFeedback.lightImpact()` + 8 颗 `#E8833A` 微粒与细圆环波纹扩散 |
| **8** | **分类 Tab 指示器滑动** | 首页顶部筛选 | `SlidingCategoryTabs`（`GlobalKey` 实测 `left`/`width` + `AnimatedPositioned`/`AnimatedContainer`） | `260ms`，`Cubic(0.2, 0.9, 0.2, 1.0)`，`2.5px` 深墨靛蓝指示条宽度自适应丝滑滑动 |
| **9** | **骨架屏 Shimmer** | 列表/分页 Footer/正文加载态 | `ShimmerScope`（`InheritedWidget` 共享单控制器）+ `ShimmerBox`（低对比度水平微光扫过）+ `AnimatedSwitcher` 220ms 淡入衔接 | 周期 `1400ms` 循环，首屏/切筛选展示 `480ms`、触底分页展示 `360ms` 紧凑骨架卡；卡片底板保持净白、仅占位块柔和扫光且无 `ShaderMask` 离屏 saveLayer 开销，外层 `RepaintBoundary` 隔离重绘 |

### 6.2 60fps 性能保障与帧率验证方法
1. **纯合成层动画约束**：所有高频动画帧仅更新 `Transform`、`Opacity`、`ClipRRect`、`CustomPaint`、`ShaderMask`，杜绝触发布局重排。
2. **重绘与状态隔离**：滚动吸顶栏与进度条经 `ValueNotifier` 局部刷新；粒子画布、进度条、骨架屏、路由页面均包裹 `RepaintBoundary`；`InteractiveArticleRoute` 在标准转场与拖拽态保持同一固定 Widget 树拓扑，防止起手拖拽时卸载重建阅读器状态。
3. **真机帧率采证步骤**：
   ```bash
   # 在真机或模拟器使用 Profile 模式运行
   flutter run --profile -d android
   # 打开 Flutter DevTools -> Performance -> Frame Chart
   # 依次操作：点击卡片共享元素进入 -> 长列表快速滑动 -> 跟手右滑拖拽取消与释放返回 -> 点击「阅读完成」礼花庆祝
   # 观察 UI 线程与 Raster 线程单帧耗时均稳定 < 16.6ms（60fps 目标线以下，无红色 jank 柱）
   ```

---

## 7. 数据埋点与分析方案

### 7.1 公共参数与 10 类事件模型

**公共参数（每条事件由 `AnalyticsService` 自动注入）**：
`event_id`（UUID v4 幂等去重键）、`device_id`（本地持久化随机设备 ID）、`user_id`、`session_id`、`app_version`（`0.1.0+1`）、`platform`（通过 `kIsWeb + defaultTargetPlatform` 解析为 `android`/`ios`/`web` 等，零 `dart:io`）、`ts`（毫秒时间戳）、`is_offline`（`0`/`1`）。

| 事件名 | 触发时机与代码位置 | 必填业务参数 | 选填业务参数 |
| :--- | :--- | :--- | :--- |
| `app_open` | 冷启动初始化完成（`cold`）或后台超 30s 切回（`warm`）（`app.dart`） | `launch_type` | `is_logged_in` |
| `article_list_expose` | 首页卡片满足曝光口径（`article_list_page.dart`） | `article_id`, `position`, `category` | `difficulty`, `tab` |
| `category_switch` | 切换分类 Tab 或难度筛选 Chip（`article_list_page.dart`） | `from_category`, `to_category` | `difficulty` |
| `article_open` | 进入文章详情且正文就绪（`article_reader_page.dart`） | `article_id`, `category`, `difficulty` | `source` (`list`/`search`/`vocab_jump`/`next_prev`) |
| `read_duration` | 退出阅读 / 切后台 / 切上下篇结算（`article_reader_page.dart`） | `article_id`, `duration_sec`, `scroll_depth` | `is_completed`, `theme` |
| `word_lookup` | 长按英文词弹出释义底卡（`article_reader_page.dart`） | `article_id`, `word`, `hit_dict` | `paragraph_idx` |
| `word_collect` | 阅读器收藏/取消或生词本删除（`article_reader_page.dart` / `vocabulary_*.dart`） | `article_id`, `word`, `action` (`add`/`remove`) | `paragraph_idx` |
| `article_finish` | 首次点击「阅读完成」打卡（重复点击不重报）（`article_reader_page.dart`） | `article_id`, `total_read_sec` | `difficulty`, `word_count` |
| `article_share` | 点击顶栏分享复制摘要（`article_reader_page.dart`） | `article_id`, `channel` (`clipboard`) | `is_offline` |
| `offline_hit` | 离线冷启动恢复 / 离线列表刷新 / 离线缓存阅读 / 离线浏览生词本 | `scene` (`auth`/`list`/`detail`/`vocab`) | `article_id` |

### 7.2 离线队列上报链路

```mermaid
flowchart LR
    Track["业务调用 analytics.track()"] --> Validate["必填参数校验 + 注入公共参数"]
    Validate --> Insert["异步幂等写入 SQLite analytics_events (pending)"]
    Insert --> Trigger{"上报触发条件\n满10条 / 15s定时 / 切后台\n冷启动 / 切回在线 / 手动触发"}
    Trigger -->|"离线"| Keep["保留 pending 暂存本地"]
    Trigger -->|"在线"| Batch["取最多 20 条到期记录 -> sending"]
    Batch --> Endpoint["MockAnalyticsEndpoint\n(按 event_id 服务端幂等去重)"]
    Endpoint -->|"成功"| Sent["更新 status = sent\n保留用于本地 SQL 分析 + 更新回执"]
    Endpoint -->|"失败"| Retry["retry_count + 1\nnext_retry_at = now + min(300s, 5s * 2^(n-1))\n达 5 次标记 failed + 记录 last_error"]
```

### 7.3 严谨统计口径
1. **30s 会话切分（`SessionManager`）**：冷启动生成新 `session_id`；进入后台持久化 `background_at`；切回前台若 `now - background_at > 30s` 则切分新 `session_id` 并补报 `app_open(warm)`，`<= 30s` 延续原会话。
2. **阅读时长与防挂机（`ReadingTimer`）**：仅当「App 前台 + 阅读页活跃 + 距上次触摸/滚动 `<= 60s`」时累计有效阅读秒数；结算时若有效停留 `< 2s` 判定为误触丢弃，不产生 `read_duration`；同步记录本次最大 `scroll_depth`（`0.0 ~ 1.0`）。
3. **曝光判定与去重（`ImpressionTracker` + `ImpressionVisibilityDetector`）**：实时计算卡片与视口相交比例，仅当可见面积 `>= 50%` 且连续停留 `>= 500ms` 触发一次 `article_list_expose`，同一 `session_id + filterKey(category:difficulty)` 下对同一 `article_id` 严格去重。

### 7.4 本地调试验证方式与 3 条真实分析 SQL 及示例输出
进入 App 底部 **「我的 → 埋点调试与数据分析」** 即可实时查看队列计数（待上报 / 已上报 / 失败）、当前 `session_id`、最近一次批量上报回执、最近 30 条事件流明细，支持切换「模拟断网」「模拟上报失败」、点击「立即批量上报」与一键刷新以下 3 条真实 SQLite 查询（`lib/core/analytics/analytics_queries.dart`）：

#### SQL 1：近 7 日阅读时长与活跃篇数分布
```sql
SELECT
  strftime('%Y-%m-%d', ts / 1000, 'unixepoch', 'localtime') AS day_key,
  COALESCE(SUM(CAST(json_extract(payload_json, '$.duration_sec') AS INTEGER)), 0) AS total_seconds,
  COUNT(*) AS read_count,
  COUNT(DISTINCT json_extract(payload_json, '$.article_id')) AS distinct_articles
FROM analytics_events
WHERE event_name = 'read_duration'
  AND ts >= ?
GROUP BY day_key
ORDER BY day_key ASC;
```
**示例查询输出（来自 `test/analytics_pipeline_test.dart` 实测场景整理）**：
| `day_key` | `total_seconds` | `read_count` | `distinct_articles` |
| :--- | :---: | :---: | :---: |
| `2026-12-27` | `90` | `1` | `1` |
| `2026-12-28` | `0` | `0` | `0` |
| `2026-12-29` | `180` | `2` | `2` |

#### SQL 2：阅读转化漏斗（曝光 → 打开 → 阅读过半 → 完读）
```sql
SELECT
  COUNT(DISTINCT CASE WHEN event_name = 'article_list_expose'
    THEN json_extract(payload_json, '$.article_id') END) AS exposed_cnt,
  COUNT(DISTINCT CASE WHEN event_name = 'article_open'
    THEN json_extract(payload_json, '$.article_id') END) AS opened_cnt,
  COUNT(DISTINCT CASE WHEN event_name = 'read_duration'
    AND CAST(json_extract(payload_json, '$.scroll_depth') AS REAL) >= 0.5
    THEN json_extract(payload_json, '$.article_id') END) AS half_read_cnt,
  COUNT(DISTINCT CASE WHEN event_name = 'article_finish'
    THEN json_extract(payload_json, '$.article_id') END) AS finished_cnt
FROM analytics_events
WHERE event_name IN ('article_list_expose', 'article_open', 'read_duration', 'article_finish');
```
**示例查询输出**：
| 转化阶段 | 去重文章数 | 相对曝光转化率 |
| :--- | :---: | :---: |
| 列表曝光 (`article_list_expose`) | `4` | `100%` |
| 文章打开 (`article_open`) | `3` | `75%` |
| 阅读过半 (`scroll_depth >= 0.5`) | `2` | `50%` |
| 完成精读 (`article_finish`) | `1` | `25%` |

#### SQL 3：分难度完读率与生词收藏密度
```sql
WITH opened AS (
  SELECT DISTINCT a.difficulty AS difficulty, a.id AS article_id
  FROM analytics_events e
  INNER JOIN articles a ON a.id = json_extract(e.payload_json, '$.article_id')
  WHERE e.event_name IN ('article_open', 'read_duration', 'article_finish')
),
duration_agg AS (
  SELECT a.difficulty, AVG(CAST(json_extract(e.payload_json, '$.duration_sec') AS REAL)) AS avg_read_sec
  FROM analytics_events e
  INNER JOIN articles a ON a.id = json_extract(e.payload_json, '$.article_id')
  WHERE e.event_name = 'read_duration'
  GROUP BY a.difficulty
),
finish_agg AS (
  SELECT a.difficulty, COUNT(DISTINCT a.id) AS finished_articles
  FROM analytics_events e
  INNER JOIN articles a ON a.id = json_extract(e.payload_json, '$.article_id')
  WHERE e.event_name = 'article_finish'
  GROUP BY a.difficulty
),
vocab_agg AS (
  SELECT a.difficulty, COUNT(*) AS collect_count
  FROM analytics_events e
  INNER JOIN articles a ON a.id = json_extract(e.payload_json, '$.article_id')
  WHERE e.event_name = 'word_collect' AND json_extract(e.payload_json, '$.action') = 'add'
  GROUP BY a.difficulty
)
SELECT
  d.difficulty,
  COALESCE(o.opened_articles, 0) AS opened_articles,
  COALESCE(f.finished_articles, 0) AS finished_articles,
  COALESCE(du.avg_read_sec, 0.0) AS avg_read_sec,
  COALESCE(v.collect_count, 0) AS collect_count
FROM (
  SELECT 'A2' AS difficulty, 1 AS ord
  UNION ALL SELECT 'B1', 2
  UNION ALL SELECT 'B2', 3
  UNION ALL SELECT 'C1', 4
) d
LEFT JOIN (SELECT difficulty, COUNT(*) AS opened_articles FROM opened GROUP BY difficulty) o ON o.difficulty = d.difficulty
LEFT JOIN finish_agg f ON f.difficulty = d.difficulty
LEFT JOIN duration_agg du ON du.difficulty = d.difficulty
LEFT JOIN vocab_agg v ON v.difficulty = d.difficulty
ORDER BY d.ord ASC;
```
**示例查询输出**：
| 难度 | 打开篇数 | 完读篇数 | 篇均阅读时长 | 完读率 | 篇均生词收藏密度 |
| :---: | :---: | :---: | :---: | :---: | :---: |
| `A2` | `1` | `0` | `90s` | `0%` | `0.0 词/篇` |
| `B1` | `1` | `1` | `120s` | `100%` | `2.0 词/篇` |
| `B2` | `1` | `0` | `60s` | `0%` | `0.0 词/篇` |
| `C1` | `0` | `0` | `0s` | `0%` | `0.0 词/篇` |

---

## 8. 工程化、CI 与打包 / 签名 / 上架方案

### 8.1 自动化测试矩阵（9 个测试文件 · 46 项测试全部通过）
| 测试文件 | 核心覆盖范围 |
| :--- | :--- |
| `test/app_bootstrap_test.dart` | 三套主题 9 项色彩 Token、排版/圆角/动效常量及启动渲染冒烟 |
| `test/db_migration_and_idempotency_test.dart` | 6 表 7 索引建表、真实 `v1 → v2` 迁移无损、单事务幂等种子导入、阅读进度/生词复活/埋点去重幂等、1,648 词词典与词形还原 |
| `test/mock_auth_token_test.dart` | 加盐 SHA-256 哈希、HS256 Token 签发/验签/篡改与过期拦截、冷启动恢复、401 登出、注册容错与全流程注册冒烟 |
| `test/articles_and_search_test.dart` | 登录/注册禁用文案红线校验、分类/难度筛选、每页 6 条分页、预缓存标签、全文搜索与关键词高亮、10 条搜索历史 CRUD |
| `test/reader_and_vocabulary_test.dart` | `WordTokenizer` 无损分词、排版持久化、按需缓存/离线降级/版本更新保留进度、99% 边界与连续打卡天数、生词本检索/详情无空按钮/复活/跳回原文 |
| `test/animations_and_gestures_test.dart` | `InteractiveArticleRoute` `<30%` 弹簧取消 / 垂直滚动不冲突 / `>30%` 右滑返回、`StaggerItem` 防复用、`CompletionCelebrationDialog` 0/600/1200ms 自绘、`BounceBookmarkButton` 关键帧、变形词下划线兼容 |
| `test/sync_conflict_lww_test.dart` | `reading_progress` 领域语义合并、`vocabulary` LWW + 墓碑防复活、离线入队联网收敛与 401 拦截 |
| `test/analytics_pipeline_test.dart` | 30s 会话切分、阅读时长 `<2s` 过滤与 60s 防挂机、曝光面积与停留去重、指数退避与 5 次失败、3 条真实 SQL 查询及调试看板冒烟 |
| `test/widget_smoke_test.dart` | 系统网络监听（`systemOffline \|\| simulatedOffline` 4 种组合与异常兜底）及端到端全链路冒烟（登录校验 → 系统飞行模式离线降级与缓存阅读 → 完读庆祝 → `系统离线`/`在线`/`模拟离线` 切换与恢复联网自动补报 → 3 项 SQL 看板） |

### 8.2 GitHub Actions CI（`.github/workflows/ci.yml`）
- 触发条件：`main` / `master` 分支 `push` 与 `pull_request`，启用 `concurrency` 自动取消同分支旧流水线；
- **`lint-and-test` Job**：`flutter pub get` → `dart format --output=none --set-exit-if-changed .` → `flutter analyze --fatal-infos` → `flutter test`；
- **`build` Job**（依赖 `lint-and-test`）：Java 17 + `flutter build web --release` + `flutter build apk --release`，上传 APK Artifact（保留 7 天）。

### 8.3 Android 打包、签名与上架流程
1. **生成发布密钥与隔离敏感配置**（`*.jks` / `android/key.properties` 已加入 `.gitignore`，严禁入库）：
   ```bash
   keytool -genkey -v -keystore readflow-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
   在 `android/key.properties` 中配置 `storePassword`、`keyPassword`、`keyAlias`、`storeFile`，并在 `android/app/build.gradle.kts` 中加载 `signingConfigs.create("release")`，将 `applicationId` 改为正式包名（如 `app.readflow.reader`）。
2. **开启代码混淆与符号表保留**：在 `release` 构建类型启用 `isMinifyEnabled = true`、`isShrinkResources = true`，通过 `--obfuscate --split-debug-info=build/symbols` 生成压缩包并保留符号表用于崩溃还原：
   ```bash
   flutter build appbundle --release --obfuscate --split-debug-info=build/symbols
   flutter build apk --release --split-per-abi
   ```
3. **商店上架**：
   - **Google Play**：上传 `.aab`（Android App Bundle），启用 Play App Signing，填写隐私政策、数据安全声明（说明本地 SQLite 与埋点数据用途）及多尺寸截图提交审核；
   - **国内主流安卓商店（华为 / 小米 / OPPO / vivo / 应用宝）**：上传加固/签名后的 APK，准备软著或 ICP 备案与隐私合规弹窗（首次启动明示隐私协议后再初始化埋点与存储）。

### 8.4 iOS 打包、签名与上架流程
1. **Apple Developer 配置**：在 Apple Developer 后台注册正式 `Bundle Identifier`（如 `app.readflow.reader`），创建 Distribution 证书与 App Store Provisioning Profile（或使用 Xcode Automatic Signing / Fastlane Match）。
2. **版本与构建归档**：在 `ios/Runner/Info.plist` 完善应用显示名 `ReadFlow`、`CFBundleShortVersionString` 与隐私权限描述（本项目零敏感权限，精简过审）；执行：
   ```bash
   flutter build ipa --release --obfuscate --split-debug-info=build/symbols
   ```
   或在 Xcode 打开 `ios/Runner.xcworkspace` 执行 `Product → Archive`。
3. **TestFlight 与 App Store Connect 上架**：通过 Xcode Organizer / Transporter 上传 IPA → 在 App Store Connect 配置 TestFlight 内测验证真机离线与动效帧率 → 补充隐私声明（App Privacy）、演示测试账号（`demo@readflow.app` / `Demo123456`）与 6.7"/6.5" 真机截图提交审核。

---

## 9. 演示素材清单与录屏脚本

提交评审时建议配合以下真机 / 模拟器素材（放置于独立演示目录或随提交附带）：
- **建议截图清单（5 张）**：
  1. 登录与注册页（品牌 Logo 与零渐变极简杂志风格）；
  2. 首页文章列表（滑动分类 Tab、难度 Chip、圆形进度环与「已缓存」标签）；
  3. 文章精读页（全宽封面 / 滚动吸顶进度条 / 长按取词底卡 / 护眼或夜间排版面板）；
  4. 飞行模式离线阅读闭环（未缓存友好提示 + 预缓存文章离线阅读 + 生词本跳回原文）；
  5. 「我的」与「埋点调试与分析」页面（队列状态、上报回执与 3 项真实 SQL 可视化图表）。
- **15~30s 动效录屏分镜建议**：
  - `0~5s`：首页切换分类 Tab（指示器丝滑滑动 + 列表 Stagger 渐入）→ 点击卡片进入阅读页（封面圆角插值 + 标题共享元素飞行 + 正文协同入场）；
  - `5~12s`：阅读页向右拖动 `<30%` 后松手演示**物理弹簧取消回弹**，再向右拖动 `>30%` 松手演示**连续滑出淡出返回列表**（以及常规返回键的共享元素飞回）；
  - `12~20s`：再次进入文章，长按单词弹出取词底卡点击收藏（340ms 弹跳 + 暖琥珀橘粒子波纹），切生词本点击「跳回原文」演示精准滚动与 1.5s 脉冲高亮；
  - `20~28s`：滑至文末点击「阅读完成」演示 1200ms 三段式自绘圆环一笔画勾与 28 颗礼花抛洒庆祝。

---

## 10. 已知缺陷与后续优化思路

### 当前已知边界
1. **纯本地 Mock 数据层**：当前云端同步（`MockRemoteDataSource`）与埋点接收端（`MockAnalyticsEndpoint`）为内存态模拟，刷新或重启进程后云端模拟副本重置（本地 SQLite 数据完整持久化不受影响）。
2. **发音与富媒体能力**：离线词典提供 IPA 音标与中英双语释义，暂未内置离线 TTS 朗读音频；封面图为预置本地插画，尚未接入远程 CDN 渐进式缓存。
3. **Android Release 签名**：仓库内 `android/app/build.gradle.kts` 默认使用 debug key 以便开发者开箱运行，正式发版需按第 8.3 节注入正式 Keystore。

### 后续演进与优化方向
- **真实后端与增量同步协议**：基于现有 `RemoteDataSource` 抽象与 `sync_outbox` 表，平滑替换为 REST/gRPC 增量拉取（`since_version` / cursor）与服务端幂等冲突裁决，并在后台接入 `WorkManager` / `BGAppRefreshTask` 定时静默同步。
- **AI 精读增强**：结合 LLM 为生词生成当前文章语境释义、难句语法拆解、读后 3 道理解测验与个性化难度分级推荐。
- **音频与提醒体验**：接入端侧/云端 TTS 单词与跟读发音、结合本地通知提供每日固定时段阅读打卡提醒。
- **性能与可观测性进阶**：引入长文章分块惰性渲染（Sliver 段落级构建）降低超长文首次布局开销、增加冷启动各阶段耗时埋点（`seed_ms` / `first_frame_ms`）与 Crash/ANR 监控。
