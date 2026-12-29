-- ReadFlow SQLite Schema (schemaVersion = 2)
-- 与 lib/core/db/app_database.dart 中的 Drift 表定义和索引完全对齐。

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

-- 3. 阅读进度表（按 user_id + article_id 唯一，多账号隔离与幂等写入）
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

-- 4. 生词本表（软删除 + 唯一索引保证幂等复活）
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

-- 5. 埋点事件队列表（event_id 主键去重幂等）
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
