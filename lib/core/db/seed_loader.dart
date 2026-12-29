import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/password_hasher.dart';
import 'app_database.dart';

/// 首次启动离线种子数据单事务幂等导入器。
abstract final class SeedLoader {
  static const String seedAssetPath = 'assets/data/seed_articles.json';
  static const String seedCompletedPrefKey = 'readflow_seed_v1_completed';

  static const String demoUserId = 'user-demo-readflow';
  static const String demoUserEmail = 'demo@readflow.app';
  static const String demoUserPassword = 'Demo123456';
  static const String demoUserNickname = 'Demo Reader';

  /// 从本地资源加载完整的原始文章 JSON 列表（供按需缓存与 Mock 远端层复用）。
  static Future<List<Map<String, dynamic>>> loadSeedArticlesJson({
    AssetBundle? bundle,
  }) async {
    final assetBundle = bundle ?? rootBundle;
    final raw = await assetBundle.loadString(seedAssetPath);
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((dynamic item) => Map<String, dynamic>.from(item as Map))
        .toList(growable: false);
  }

  /// 确保默认演示账号与 16 篇分级种子文章已导入本地 SQLite。
  ///
  /// 特性：
  /// - 单事务原子提交，全部写入使用 `InsertMode.insertOrIgnore`；
  /// - 重复调用严格幂等，不会产生重复行，也不会覆盖用户已按需缓存的正文或已修改记录；
  /// - 仅对 `pre_cached == true` 的 8 篇精选文章写入完整正文并标记 `is_cached = 1`，
  ///   其余 8 篇仅导入列表元信息（`content = ''`, `is_cached = 0`, `cached_version = 0`）。
  static Future<void> ensureSeeded(
    AppDatabase db, {
    SharedPreferences? prefs,
    AssetBundle? bundle,
    int? nowMs,
  }) async {
    final hasPrefFlag = prefs?.getBool(seedCompletedPrefKey) ?? false;
    if (hasPrefFlag) {
      final countRow = await db
          .customSelect('SELECT COUNT(*) AS cnt FROM articles')
          .getSingle();
      if (countRow.read<int>('cnt') > 0) {
        return;
      }
    }

    final rawArticles = await loadSeedArticlesJson(bundle: bundle);
    final timestamp = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final demoSalt = PasswordHasher.generateSalt();
    final demoHash = PasswordHasher.hashPassword(demoUserPassword, demoSalt);

    await db.transaction(() async {
      await db
          .into(db.users)
          .insert(
            UsersCompanion.insert(
              id: demoUserId,
              email: demoUserEmail,
              passwordHash: demoHash,
              salt: demoSalt,
              nickname: demoUserNickname,
              createdAt: timestamp,
            ),
            mode: InsertMode.insertOrIgnore,
          );

      for (final item in rawArticles) {
        final preCached = item['pre_cached'] as bool? ?? false;
        final remoteVersion = item['remote_version'] as int? ?? 1;
        final publishedAt = item['published_at'] as int? ?? timestamp;
        final fullContent = item['content'] as String? ?? '';

        await db
            .into(db.articles)
            .insert(
              ArticlesCompanion.insert(
                id: item['id'] as String,
                title: item['title'] as String,
                subtitle: item['subtitle'] as String,
                summary: item['summary'] as String,
                content: Value<String>(preCached ? fullContent : ''),
                coverAsset: item['cover_asset'] as String,
                category: item['category'] as String,
                difficulty: item['difficulty'] as String,
                wordCount: item['word_count'] as int,
                estimatedMinutes: item['estimated_minutes'] as int,
                publishedAt: publishedAt,
                remoteVersion: Value<int>(remoteVersion),
                cachedVersion: Value<int>(preCached ? remoteVersion : 0),
                isCached: Value<int>(preCached ? 1 : 0),
                cachedAt: Value<int?>(preCached ? timestamp : null),
                updatedAt: timestamp,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    });

    if (prefs != null) {
      await prefs.setBool(seedCompletedPrefKey, true);
    }
  }
}
