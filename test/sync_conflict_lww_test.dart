import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xdf_english_learning/core/db/app_database.dart';
import 'package:xdf_english_learning/core/db/offline_dictionary.dart';
import 'package:xdf_english_learning/core/db/seed_loader.dart';
import 'package:xdf_english_learning/core/mock/mock_remote_client.dart';
import 'package:xdf_english_learning/core/mock/mock_token_service.dart';
import 'package:xdf_english_learning/core/mock/sync_engine.dart';
import 'package:xdf_english_learning/features/reader/reader_repository.dart';
import 'package:xdf_english_learning/features/vocabulary/vocabulary_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SyncEngine domain conflict merge rules', () {
    test('merges reading_progress with max seconds, OR completion, earliest completedAt, LWW position, and incremented version', () {
      const local = RemoteReadingProgressPayload(
        userId: 'user-1',
        articleId: 'art-01',
        progressRatio: 0.72,
        scrollOffset: 940.0,
        anchorParagraphIdx: 4,
        isCompleted: 0,
        completedAt: null,
        totalReadSeconds: 320,
        lastReadAt: 2000,
        version: 2,
      );
      const remote = RemoteReadingProgressPayload(
        userId: 'user-1',
        articleId: 'art-01',
        progressRatio: 1.0,
        scrollOffset: 620.0,
        anchorParagraphIdx: 2,
        isCompleted: 1,
        completedAt: 1500,
        totalReadSeconds: 260,
        lastReadAt: 1500,
        version: 3,
      );

      final merged = SyncEngine.mergeReadingProgress(
        local: local,
        remote: remote,
      );

      expect(merged.totalReadSeconds, 320); // max(320, 260)
      expect(merged.isCompleted, 1); // 0 || 1
      expect(merged.completedAt, 1500); // 最早非空完读时间
      expect(merged.progressRatio, 1.0); // 完读锁定 1.0
      expect(merged.scrollOffset, 940.0); // local lastReadAt 更新，位置胜出
      expect(merged.anchorParagraphIdx, 4);
      expect(merged.version, 4); // max(2, 3) + 1

      // 两者均已完读时，completed_at 取更早的时间戳
      const localCompletedLater = RemoteReadingProgressPayload(
        userId: 'user-1',
        articleId: 'art-02',
        progressRatio: 1.0,
        scrollOffset: 1000.0,
        anchorParagraphIdx: 5,
        isCompleted: 1,
        completedAt: 5000,
        totalReadSeconds: 180,
        lastReadAt: 5000,
        version: 4,
      );
      const remoteCompletedEarlier = RemoteReadingProgressPayload(
        userId: 'user-1',
        articleId: 'art-02',
        progressRatio: 1.0,
        scrollOffset: 1200.0,
        anchorParagraphIdx: 6,
        isCompleted: 1,
        completedAt: 4200,
        totalReadSeconds: 240,
        lastReadAt: 4200,
        version: 5,
      );
      final mergedBothCompleted = SyncEngine.mergeReadingProgress(
        local: localCompletedLater,
        remote: remoteCompletedEarlier,
      );
      expect(mergedBothCompleted.completedAt, 4200);
      expect(mergedBothCompleted.totalReadSeconds, 240);
      expect(mergedBothCompleted.version, 6);
    });

    test('merges vocabulary by updated_at LWW with soft-delete tombstone preventing resurrection and newer re-collect clearing tombstone', () {
      const localStaleCollect = RemoteVocabularyPayload(
        id: 'v-1',
        userId: 'user-1',
        word: 'resilient',
        normalizedWord: 'resilient',
        phonetic: '/rɪˈzɪliənt/',
        meaning: 'adj. 有韧性的',
        articleId: 'art-01',
        paragraphIdx: 2,
        sentenceContext: 'Resilient cities adapt quickly.',
        createdAt: 1000,
        updatedAt: 1200,
        deletedAt: null,
        version: 2,
      );
      const remoteNewerDelete = RemoteVocabularyPayload(
        id: 'v-1',
        userId: 'user-1',
        word: 'resilient',
        normalizedWord: 'resilient',
        phonetic: '/rɪˈzɪliənt/',
        meaning: 'adj. 有韧性的',
        articleId: 'art-01',
        paragraphIdx: 2,
        sentenceContext: 'Resilient cities adapt quickly.',
        createdAt: 1000,
        updatedAt: 1800,
        deletedAt: 1800,
        version: 3,
      );

      // 1. 远端更晚的软删除墓碑胜出，阻止旧端同步复活
      final tombstoneWins = SyncEngine.mergeVocabulary(
        local: localStaleCollect,
        remote: remoteNewerDelete,
      );
      expect(tombstoneWins.deletedAt, 1800);
      expect(tombstoneWins.updatedAt, 1800);
      expect(tombstoneWins.version, 4);

      // 2. 本地更晚的再次收藏胜出，清除 deleted_at 墓碑
      const localNewerRecollect = RemoteVocabularyPayload(
        id: 'v-1',
        userId: 'user-1',
        word: 'resilient',
        normalizedWord: 'resilient',
        phonetic: '/rɪˈzɪliənt/',
        meaning: 'adj. 有弹性的；有韧性的',
        articleId: 'art-01',
        paragraphIdx: 5,
        sentenceContext: 'Resilient streets stay quiet.',
        createdAt: 1000,
        updatedAt: 2600,
        deletedAt: null,
        version: 4,
      );
      final recollectWins = SyncEngine.mergeVocabulary(
        local: localNewerRecollect,
        remote: remoteNewerDelete,
      );
      expect(recollectWins.deletedAt, isNull);
      expect(recollectWins.updatedAt, 2600);
      expect(recollectWins.paragraphIdx, 5);
      expect(recollectWins.version, 5);
    });
  });

  group('SyncEngine outbox lifecycle, conflict convergence & 401 guard', () {
    test('enqueues offline writes, resolves remote conflicts on online sync, flushes outbox, and intercepts 401', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await SeedLoader.ensureSeeded(db);

      var offline = true;
      var unauthorizedTriggered = false;
      var nowMs = 10000;
      DateTime clock() => DateTime.fromMillisecondsSinceEpoch(nowMs);

      final tokenService = MockTokenService();
      final validToken = tokenService.issueToken(
        userId: SeedLoader.demoUserId,
        email: SeedLoader.demoUserEmail,
        now: clock(),
      );
      final remote = MockRemoteDataSource(
        tokenService: tokenService,
        isOffline: () => offline,
        latency: Duration.zero,
        onUnauthorized: () => unauthorizedTriggered = true,
        clock: clock,
      );
      final readerRepo = ReaderRepository(db: db, remote: remote, clock: clock);
      final vocabRepo = VocabularyRepository(
        db: db,
        dictionary: OfflineDictionary(),
        clock: clock,
      );
      final syncEngine = SyncEngine(db: db, remote: remote);

      // 1. 离线状态下写入阅读进度与生词收藏 -> 自动进入 sync_outbox
      await readerRepo.saveProgress(
        userId: SeedLoader.demoUserId,
        articleId: 'art-01',
        progressRatio: 0.55,
        scrollOffset: 480.0,
        anchorParagraphIdx: 3,
        totalReadSeconds: 90,
      );
      nowMs = 11000;
      await vocabRepo.collectWord(
        userId: SeedLoader.demoUserId,
        word: 'resilient',
        phonetic: '/rɪˈzɪliənt/',
        meaning: 'adj. 有韧性的',
        articleId: 'art-01',
        paragraphIdx: 3,
        sentenceContext: 'Resilient cities.',
      );

      expect(await syncEngine.getPendingCount(SeedLoader.demoUserId), 2);

      // 离线期间调用 syncNow：不报错崩溃，保留待同步队列
      final offlineResult = await syncEngine.syncNow(
        userId: SeedLoader.demoUserId,
        token: validToken,
      );
      expect(offlineResult.isSuccess, isFalse);
      expect(offlineResult.remainingPendingCount, 2);

      // 2. 模拟另一端在云端已抢先写入更高版本（触发冲突合并）
      remote.seedRemoteReadingProgress(
        const RemoteReadingProgressPayload(
          userId: SeedLoader.demoUserId,
          articleId: 'art-01',
          progressRatio: 1.0,
          scrollOffset: 300.0,
          anchorParagraphIdx: 1,
          isCompleted: 1,
          completedAt: 9500,
          totalReadSeconds: 150,
          lastReadAt: 9500,
          version: 5,
        ),
      );
      remote.seedRemoteVocabulary(
        const RemoteVocabularyPayload(
          id: 'remote-v-1',
          userId: SeedLoader.demoUserId,
          word: 'resilient',
          normalizedWord: 'resilient',
          phonetic: '/rɪˈzɪliənt/',
          meaning: 'adj. 有韧性的',
          articleId: 'art-01',
          paragraphIdx: 1,
          sentenceContext: 'Remote deleted later.',
          createdAt: 9000,
          updatedAt: 15000,
          deletedAt: 15000,
          version: 4,
        ),
      );

      // 3. 切回在线执行同步 -> 冲突合并、本地回写 synced、云端收敛、outbox 清空
      offline = false;
      final onlineResult = await syncEngine.syncNow(
        userId: SeedLoader.demoUserId,
        token: validToken,
      );
      expect(onlineResult.isSuccess, isTrue);
      expect(onlineResult.syncedCount, 2);
      expect(onlineResult.conflictMergedCount, 2);
      expect(onlineResult.remainingPendingCount, 0);

      final localProgress =
          await (db.select(db.readingProgress)..where(
                (tbl) =>
                    tbl.userId.equals(SeedLoader.demoUserId) &
                    tbl.articleId.equals('art-01'),
              ))
              .getSingle();
      expect(localProgress.isCompleted, 1);
      expect(localProgress.completedAt, 9500);
      expect(localProgress.totalReadSeconds, 150);
      expect(localProgress.anchorParagraphIdx, 3); // local lastReadAt=10000 更新
      expect(localProgress.version, 6);
      expect(localProgress.syncStatus, 'synced');

      final cloudProgress = remote.peekRemoteReadingProgress(
        SeedLoader.demoUserId,
        'art-01',
      );
      expect(cloudProgress?.version, 6);

      // 生词本被远端更新时间的软删除墓碑合并，不复活
      final localVocab =
          await (db.select(db.vocabulary)..where(
                (tbl) =>
                    tbl.userId.equals(SeedLoader.demoUserId) &
                    tbl.normalizedWord.equals('resilient'),
              ))
              .getSingle();
      expect(localVocab.deletedAt, 15000);
      expect(localVocab.syncStatus, 'synced');
      expect(localVocab.version, 5);

      // 4. 401 无效 Token 拦截验证
      nowMs = 20000;
      await readerRepo.saveProgress(
        userId: SeedLoader.demoUserId,
        articleId: 'art-02',
        progressRatio: 0.3,
        scrollOffset: 200.0,
        anchorParagraphIdx: 1,
        totalReadSeconds: 30,
      );
      await expectLater(
        syncEngine.syncNow(
          userId: SeedLoader.demoUserId,
          token: 'invalid.token.signature',
        ),
        throwsA(isA<UnauthorizedException>()),
      );
      expect(unauthorizedTriggered, isTrue);
    });
  });
}
