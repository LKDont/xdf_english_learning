import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/db/offline_dictionary.dart';
import '../../core/mock/mock_remote_client.dart';
import '../../core/utils/word_tokenizer.dart';
import 'vocabulary_models.dart';

/// 生词本本地 SQLite 仓库（支持响应式流、软删除复活幂等与离线查词）。
class VocabularyRepository {
  VocabularyRepository({
    required this.db,
    required this.dictionary,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final OfflineDictionary dictionary;
  final Uuid _uuid;
  final DateTime Function() _clock;

  /// 查询离线词典（支持词形还原与未命中本地兜底）。
  Future<DictionaryEntry> lookupWord(String rawWord) {
    return dictionary.lookup(rawWord);
  }

  /// 实时订阅当前用户的有效生词列表（`deleted_at IS NULL`，按更新时间倒序）。
  Stream<List<VocabularyItem>> watchActiveVocabulary(String userId) {
    if (userId.isEmpty) {
      return Stream<List<VocabularyItem>>.value(const <VocabularyItem>[]);
    }
    return _buildActiveQuery(userId).watch().map(_mapRows);
  }

  /// 一次性查询当前用户的有效生词列表。
  Future<List<VocabularyItem>> fetchActiveVocabulary(String userId) async {
    if (userId.isEmpty) {
      return const <VocabularyItem>[];
    }
    final rows = await _buildActiveQuery(userId).get();
    return _mapRows(rows);
  }

  /// 实时订阅当前用户已收藏的小写词元集合（供阅读器正文高亮联动）。
  Stream<Set<String>> watchCollectedWordsSet(String userId) {
    return watchActiveVocabulary(userId).map(
      (List<VocabularyItem> items) =>
          items.map((VocabularyItem item) => item.normalizedWord).toSet(),
    );
  }

  /// 收藏生词（支持软删除后再次收藏自动复活，无唯一索引冲突）。
  Future<void> collectWord({
    required String userId,
    required String word,
    String? normalizedWord,
    required String phonetic,
    required String meaning,
    required String articleId,
    required int paragraphIdx,
    required String sentenceContext,
  }) async {
    final normalized = (normalizedWord ?? WordTokenizer.normalize(word))
        .trim()
        .toLowerCase();
    if (userId.isEmpty || normalized.isEmpty) {
      return;
    }

    final nowMs = _clock().millisecondsSinceEpoch;
    final existing = await _findVocabularyRecord(
      userId: userId,
      normalizedWord: normalized,
    );
    final baseVersion = existing?.version ?? 0;

    await db.upsertVocabulary(
      id: _uuid.v4(),
      userId: userId,
      word: word.trim(),
      normalizedWord: normalized,
      phonetic: phonetic.trim(),
      meaning: meaning.trim(),
      articleId: articleId,
      paragraphIdx: paragraphIdx,
      sentenceContext: sentenceContext.trim(),
      nowMs: nowMs,
    );

    final updated = await _findVocabularyRecord(
      userId: userId,
      normalizedWord: normalized,
    );
    if (updated != null) {
      await _enqueueVocabularySync(
        updated,
        operation: 'upsert',
        baseVersion: baseVersion,
        nowMs: nowMs,
      );
    }
  }

  /// 软删除指定生词（写入 `deleted_at` 墓碑并递增版本号，同时入队待同步）。
  Future<int> softDeleteWord({
    required String userId,
    required String normalizedWord,
  }) async {
    final normalized = normalizedWord.trim().toLowerCase();
    if (userId.isEmpty || normalized.isEmpty) {
      return 0;
    }
    final nowMs = _clock().millisecondsSinceEpoch;
    final existing = await _findVocabularyRecord(
      userId: userId,
      normalizedWord: normalized,
    );
    final baseVersion = existing?.version ?? 0;

    final affected = await db.softDeleteVocabulary(
      userId: userId,
      normalizedWord: normalized,
      deletedAtMs: nowMs,
    );

    if (affected > 0) {
      final updated = await _findVocabularyRecord(
        userId: userId,
        normalizedWord: normalized,
      );
      if (updated != null) {
        await _enqueueVocabularySync(
          updated,
          operation: 'delete',
          baseVersion: baseVersion,
          nowMs: nowMs,
        );
      }
    }
    return affected;
  }

  Future<VocabularyRecord?> _findVocabularyRecord({
    required String userId,
    required String normalizedWord,
  }) {
    return (db.select(db.vocabulary)..where(
          (tbl) =>
              tbl.userId.equals(userId) &
              tbl.normalizedWord.equals(normalizedWord),
        ))
        .getSingleOrNull();
  }

  Future<void> _enqueueVocabularySync(
    VocabularyRecord record, {
    required String operation,
    required int baseVersion,
    required int nowMs,
  }) {
    final payload = RemoteVocabularyPayload(
      id: record.id,
      userId: record.userId,
      word: record.word,
      normalizedWord: record.normalizedWord,
      phonetic: record.phonetic,
      meaning: record.meaning,
      articleId: record.articleId,
      paragraphIdx: record.paragraphIdx,
      sentenceContext: record.sentenceContext,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
      deletedAt: record.deletedAt,
      version: record.version,
    );
    return db.enqueueSyncOutbox(
      id: _uuid.v4(),
      userId: record.userId,
      entityType: 'vocabulary',
      entityKey: record.normalizedWord,
      operation: operation,
      payloadJson: jsonEncode(payload.toJson()),
      baseVersion: baseVersion,
      nowMs: nowMs,
    );
  }

  Selectable<QueryRow> _buildActiveQuery(String userId) {
    return db.customSelect(
      '''
      SELECT
        v.id AS v_id,
        v.user_id AS v_user_id,
        v.word AS v_word,
        v.normalized_word AS v_normalized_word,
        v.phonetic AS v_phonetic,
        v.meaning AS v_meaning,
        v.article_id AS v_article_id,
        v.paragraph_idx AS v_paragraph_idx,
        v.sentence_context AS v_sentence_context,
        v.created_at AS v_created_at,
        v.updated_at AS v_updated_at,
        v.deleted_at AS v_deleted_at,
        v.version AS v_version,
        v.sync_status AS v_sync_status,
        a.title AS a_title,
        a.category AS a_category,
        a.difficulty AS a_difficulty
      FROM vocabulary v
      LEFT JOIN articles a ON v.article_id = a.id
      WHERE v.user_id = ? AND v.deleted_at IS NULL
      ORDER BY v.updated_at DESC, v.created_at DESC
      ''',
      variables: <Variable<Object>>[Variable.withString(userId)],
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
        db.vocabulary,
        db.articles,
      },
    );
  }

  static List<VocabularyItem> _mapRows(List<QueryRow> rows) {
    return rows
        .map((QueryRow row) {
          final record = VocabularyRecord(
            id: row.read<String>('v_id'),
            userId: row.read<String>('v_user_id'),
            word: row.read<String>('v_word'),
            normalizedWord: row.read<String>('v_normalized_word'),
            phonetic: row.read<String>('v_phonetic'),
            meaning: row.read<String>('v_meaning'),
            articleId: row.read<String>('v_article_id'),
            paragraphIdx: row.read<int>('v_paragraph_idx'),
            sentenceContext: row.read<String>('v_sentence_context'),
            createdAt: row.read<int>('v_created_at'),
            updatedAt: row.read<int>('v_updated_at'),
            deletedAt: row.readNullable<int>('v_deleted_at'),
            version: row.read<int>('v_version'),
            syncStatus: row.read<String>('v_sync_status'),
          );
          return VocabularyItem(
            record: record,
            articleTitle: row.readNullable<String>('a_title') ?? '精读文章',
            articleCategory: row.readNullable<String>('a_category') ?? 'tech',
            articleDifficulty: row.readNullable<String>('a_difficulty') ?? 'B1',
          );
        })
        .toList(growable: false);
  }
}
