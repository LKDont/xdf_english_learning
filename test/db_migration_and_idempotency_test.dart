import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xdf_english_learning/core/db/app_database.dart';
import 'package:xdf_english_learning/core/db/offline_dictionary.dart';
import 'package:xdf_english_learning/core/db/seed_loader.dart';
import 'package:xdf_english_learning/core/utils/password_hasher.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppDatabase schema, v1->v2 migration, and idempotency', () {
    test('creates all 6 tables and 7 indexes on fresh database', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final tableRows = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
          .get();
      final tableNames = tableRows
          .map((row) => row.read<String>('name'))
          .toSet();

      expect(
        tableNames,
        containsAll(<String>[
          'users',
          'articles',
          'reading_progress',
          'vocabulary',
          'analytics_events',
          'sync_outbox',
        ]),
      );

      final indexRows = await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
          .get();
      final indexNames = indexRows
          .map((row) => row.read<String>('name'))
          .toSet();

      expect(
        indexNames,
        containsAll(<String>[
          'idx_articles_filter',
          'idx_progress_user_recent',
          'uniq_vocab_user_word',
          'idx_vocab_user_active',
          'idx_events_dispatch',
          'idx_events_analysis',
          'idx_outbox_pending',
        ]),
      );

      final versionRow = await db
          .customSelect('PRAGMA user_version')
          .getSingle();
      expect(versionRow.read<int>('user_version'), 2);
    });

    test(
      'migrates v1 database to v2 without losing existing progress',
      () async {
        final executor = NativeDatabase.memory(
          setup: (rawDb) {
            rawDb.execute('''
            CREATE TABLE users (
              id TEXT NOT NULL PRIMARY KEY,
              email TEXT NOT NULL UNIQUE,
              password_hash TEXT NOT NULL,
              salt TEXT NOT NULL,
              nickname TEXT NOT NULL,
              created_at INTEGER NOT NULL
            )
          ''');
            rawDb.execute('''
            CREATE TABLE articles (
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
            )
          ''');
            // v1 版本的 reading_progress（无 anchor_paragraph_idx 与 completed_at）
            rawDb.execute('''
            CREATE TABLE reading_progress (
              user_id TEXT NOT NULL,
              article_id TEXT NOT NULL,
              progress_ratio REAL NOT NULL DEFAULT 0.0,
              scroll_offset REAL NOT NULL DEFAULT 0.0,
              is_completed INTEGER NOT NULL DEFAULT 0,
              total_read_seconds INTEGER NOT NULL DEFAULT 0,
              last_read_at INTEGER NOT NULL,
              version INTEGER NOT NULL DEFAULT 1,
              sync_status TEXT NOT NULL DEFAULT 'dirty',
              PRIMARY KEY (user_id, article_id)
            )
          ''');
            rawDb.execute('''
            CREATE TABLE vocabulary (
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
            )
          ''');
            rawDb.execute('''
            CREATE TABLE analytics_events (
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
            )
          ''');
            rawDb.execute('''
            INSERT INTO reading_progress (
              user_id, article_id, progress_ratio, scroll_offset,
              is_completed, total_read_seconds, last_read_at, version, sync_status
            ) VALUES ('u-legacy', 'art-01', 0.65, 420.5, 0, 185, 1766966400000, 3, 'synced')
          ''');
            rawDb.execute('PRAGMA user_version = 1');
          },
        );

        final db = AppDatabase.forTesting(executor);
        addTearDown(db.close);

        final rows = await db.select(db.readingProgress).get();
        expect(rows, hasLength(1));
        final migrated = rows.single;
        expect(migrated.userId, 'u-legacy');
        expect(migrated.articleId, 'art-01');
        expect(migrated.progressRatio, 0.65);
        expect(migrated.scrollOffset, 420.5);
        expect(migrated.totalReadSeconds, 185);
        expect(migrated.anchorParagraphIdx, 0);
        expect(migrated.completedAt, isNull);
        expect(migrated.version, 3);
        expect(migrated.syncStatus, 'synced');

        final tables = await db
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
            .get();
        expect(
          tables.map((r) => r.read<String>('name')),
          contains('sync_outbox'),
        );

        final indexes = await db
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'index'")
            .get();
        expect(
          indexes.map((r) => r.read<String>('name')),
          contains('idx_outbox_pending'),
        );

        final versionRow = await db
            .customSelect('PRAGMA user_version')
            .getSingle();
        expect(versionRow.read<int>('user_version'), 2);
      },
    );

    test('seeds demo user and 16 balanced articles idempotently without overwriting cache', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await SeedLoader.ensureSeeded(db, prefs: prefs, nowMs: 1767000000000);

      final users = await db.select(db.users).get();
      expect(users, hasLength(1));
      final demoUser = users.single;
      expect(demoUser.email, SeedLoader.demoUserEmail);
      expect(demoUser.nickname, SeedLoader.demoUserNickname);
      expect(
        PasswordHasher.verifyPassword(
          password: SeedLoader.demoUserPassword,
          salt: demoUser.salt,
          expectedHash: demoUser.passwordHash,
        ),
        isTrue,
      );
      expect(
        PasswordHasher.verifyPassword(
          password: 'WrongPassword',
          salt: demoUser.salt,
          expectedHash: demoUser.passwordHash,
        ),
        isFalse,
      );

      final articles = await db.select(db.articles).get();
      expect(articles, hasLength(16));

      final combos = articles
          .map((a) => '${a.category}:${a.difficulty}')
          .toSet();
      expect(combos, hasLength(16));

      final cached = articles.where((a) => a.isCached == 1).toList();
      final uncached = articles.where((a) => a.isCached == 0).toList();
      expect(cached, hasLength(8));
      expect(uncached, hasLength(8));
      expect(cached.every((a) => a.content.isNotEmpty), isTrue);
      expect(uncached.every((a) => a.content.isEmpty), isTrue);

      for (final category in const <String>[
        'tech',
        'business',
        'culture',
        'daily',
      ]) {
        final categoryCached = cached.where((a) => a.category == category);
        expect(categoryCached, hasLength(2));
      }

      // 模拟对其中 1 篇未缓存文章执行按需缓存
      final target = uncached.first;
      const onDemandBody = 'On-demand cached body paragraph for verification.';
      await db.cacheArticleContent(
        articleId: target.id,
        content: onDemandBody,
        cachedVersion: 2,
        cachedAtMs: 1767000005000,
        remoteVersion: 2,
      );

      // 分别测试带 prefs 与不带 prefs 的重复调用幂等性
      await SeedLoader.ensureSeeded(db, prefs: prefs, nowMs: 1767000010000);
      await SeedLoader.ensureSeeded(db, nowMs: 1767000020000);

      final articlesAfter = await db.select(db.articles).get();
      expect(articlesAfter, hasLength(16));

      final usersAfter = await db.select(db.users).get();
      expect(usersAfter, hasLength(1));

      final targetAfter = articlesAfter.firstWhere((a) => a.id == target.id);
      expect(targetAfter.isCached, 1);
      expect(targetAfter.content, onDemandBody);
      expect(targetAfter.cachedVersion, 2);
    });

    test(
      'upserts reading progress idempotently with multi-user isolation',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await db.upsertReadingProgress(
          userId: 'user-a',
          articleId: 'art-01',
          progressRatio: 0.4,
          scrollOffset: 240.0,
          anchorParagraphIdx: 2,
          totalReadSeconds: 90,
          lastReadAt: 1767000001000,
        );

        await db.upsertReadingProgress(
          userId: 'user-a',
          articleId: 'art-01',
          progressRatio: 0.85,
          scrollOffset: 620.0,
          anchorParagraphIdx: 4,
          isCompleted: 1,
          completedAt: 1767000009000,
          totalReadSeconds: 210,
          lastReadAt: 1767000009000,
          version: 2,
        );

        await db.upsertReadingProgress(
          userId: 'user-b',
          articleId: 'art-01',
          progressRatio: 0.15,
          scrollOffset: 80.0,
          anchorParagraphIdx: 1,
          totalReadSeconds: 30,
          lastReadAt: 1767000005000,
        );

        final allProgress = await db.select(db.readingProgress).get();
        expect(allProgress, hasLength(2));

        final userA = allProgress.firstWhere((p) => p.userId == 'user-a');
        final userB = allProgress.firstWhere((p) => p.userId == 'user-b');
        expect(userA.progressRatio, 0.85);
        expect(userA.anchorParagraphIdx, 4);
        expect(userA.isCompleted, 1);
        expect(userA.completedAt, 1767000009000);
        expect(userA.version, 2);

        expect(userB.progressRatio, 0.15);
        expect(userB.anchorParagraphIdx, 1);
        expect(userB.isCompleted, 0);
      },
    );

    test(
      'revives soft-deleted vocabulary cleanly on re-collect without conflict',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await db.upsertVocabulary(
          id: 'vocab-1',
          userId: 'user-a',
          word: 'Resilient',
          phonetic: '/rɪˈzɪljənt/',
          meaning: 'adj. 有韧性的',
          articleId: 'art-01',
          paragraphIdx: 5,
          sentenceContext: 'Makes urban life more resilient and humane.',
          nowMs: 1767000001000,
        );

        final deletedRows = await db.softDeleteVocabulary(
          userId: 'user-a',
          normalizedWord: 'resilient',
          deletedAtMs: 1767000002000,
        );
        expect(deletedRows, 1);

        var stored = await (db.select(
          db.vocabulary,
        )..where((v) => v.userId.equals('user-a'))).getSingle();
        expect(stored.deletedAt, 1767000002000);
        expect(stored.version, 2);

        // 再次收藏同一单词，应复活原记录且不触发唯一约束冲突
        await db.upsertVocabulary(
          id: 'vocab-new-id',
          userId: 'user-a',
          word: 'resilient',
          phonetic: '/rɪˈzɪljənt/',
          meaning: 'adj. 有韧性的；抗冲击的',
          articleId: 'art-02',
          paragraphIdx: 5,
          sentenceContext: 'It represents a resilient business model.',
          nowMs: 1767000003000,
        );

        final rows = await db.select(db.vocabulary).get();
        expect(rows, hasLength(1));
        stored = rows.single;
        expect(stored.deletedAt, isNull);
        expect(stored.version, 3);
        expect(stored.articleId, 'art-02');
        expect(stored.meaning, 'adj. 有韧性的；抗冲击的');
        expect(stored.syncStatus, 'dirty');
      },
    );

    test('deduplicates analytics events idempotently by event_id', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final event = AnalyticsEventsCompanion.insert(
        eventId: 'evt-001',
        eventName: 'article_open',
        sessionId: 'sess-001',
        userId: 'user-a',
        deviceId: 'dev-001',
        appVersion: '0.1.0+1',
        platform: 'android',
        ts: 1767000001000,
        payloadJson: '{"article_id":"art-01"}',
        createdAt: 1767000001000,
      );

      await db.insertAnalyticsEventIdempotent(event);
      await db.insertAnalyticsEventIdempotent(event);

      final stored = await db.select(db.analyticsEvents).get();
      expect(stored, hasLength(1));
      expect(stored.single.eventId, 'evt-001');
      expect(stored.single.status, 'pending');
    });

    test(
      'loads >=500 offline dictionary entries with lemmatization and fallback',
      () async {
        final dict = OfflineDictionary();
        await dict.ensureLoaded();

        expect(dict.isLoaded, isTrue);
        expect(dict.entryCount, greaterThanOrEqualTo(500));

        for (final requiredWord in const <String>[
          'resilient',
          'craftsmanship',
          'ubiquitous',
        ]) {
          final entry = await dict.lookup(requiredWord);
          expect(entry.hitDict, isTrue, reason: 'Missing $requiredWord');
          expect(entry.word, requiredWord);
          expect(entry.phonetic, isNotEmpty);
          expect(entry.meaningZh, isNotEmpty);
          expect(entry.meaningEn, isNotEmpty);
          expect(entry.example, isNotEmpty);
        }

        // 词形还原命中验证
        final cities = await dict.lookup('Cities');
        expect(cities.hitDict, isTrue);
        expect(cities.word, 'city');

        final redesigned = await dict.lookup('redesigned');
        expect(redesigned.hitDict, isTrue);
        expect(redesigned.word, 'redesign');

        final running = await dict.lookup('running');
        expect(running.hitDict, isTrue);
        expect(running.word, 'run');

        // 未收录生造词兜底返回
        final unknown = await dict.lookup('zxqvblorpword');
        expect(unknown.hitDict, isFalse);
        expect(unknown.word, 'zxqvblorpword');
        expect(unknown.meaningZh, isNotEmpty);
      },
    );
  });
}
