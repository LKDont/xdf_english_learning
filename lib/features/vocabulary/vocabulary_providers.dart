import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_providers.dart';
import '../../core/db/offline_dictionary.dart';
import '../auth/auth_providers.dart';
import 'vocabulary_models.dart';
import 'vocabulary_repository.dart';

/// 全局单例离线英汉词典 Provider。
final Provider<OfflineDictionary> offlineDictionaryProvider =
    Provider<OfflineDictionary>((Ref ref) => OfflineDictionary());

/// 生词本仓库 Provider。
final Provider<VocabularyRepository> vocabularyRepositoryProvider =
    Provider<VocabularyRepository>((Ref ref) {
      return VocabularyRepository(
        db: ref.watch(appDatabaseProvider),
        dictionary: ref.watch(offlineDictionaryProvider),
      );
    });

/// 当前登录用户有效生词列表响应式流。
final StreamProvider<List<VocabularyItem>>
activeVocabularyProvider = StreamProvider<List<VocabularyItem>>((Ref ref) {
  final userId = ref.watch(
    authControllerProvider.select((AuthState s) => s.session?.user.id ?? ''),
  );
  return ref.watch(vocabularyRepositoryProvider).watchActiveVocabulary(userId);
});

/// 当前登录用户已收藏小写词元集合响应式流（用于阅读器正文即时高亮）。
final StreamProvider<Set<String>>
collectedWordsSetProvider = StreamProvider<Set<String>>((Ref ref) {
  final userId = ref.watch(
    authControllerProvider.select((AuthState s) => s.session?.user.id ?? ''),
  );
  return ref.watch(vocabularyRepositoryProvider).watchCollectedWordsSet(userId);
});
