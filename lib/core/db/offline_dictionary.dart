import 'dart:convert';

import 'package:flutter/services.dart';

/// 离线词典查询结果模型。
class DictionaryEntry {
  const DictionaryEntry({
    required this.word,
    required this.phonetic,
    required this.partOfSpeech,
    required this.meaningZh,
    required this.meaningEn,
    required this.example,
    required this.hitDict,
    this.queryWord,
  });

  factory DictionaryEntry.fromJson(Map<String, dynamic> json) {
    final word = (json['word'] as String).trim().toLowerCase();
    return DictionaryEntry(
      word: word,
      phonetic: json['phonetic'] as String? ?? '',
      partOfSpeech: json['partOfSpeech'] as String? ?? '',
      meaningZh: json['meaningZh'] as String? ?? '',
      meaningEn: json['meaningEn'] as String? ?? '',
      example: json['example'] as String? ?? '',
      hitDict: true,
    );
  }

  /// 词典词头（命中时为原型词，未命中时为归一化查询词）。
  final String word;

  /// IPA 国际音标。
  final String phonetic;

  /// 词性缩写（如 `n.`、`v.`、`adj.`、`adv.`）。
  final String partOfSpeech;

  /// 中文释义。
  final String meaningZh;

  /// 英文释义。
  final String meaningEn;

  /// 英文例句。
  final String example;

  /// 是否命中本地离线词典。
  final bool hitDict;

  /// 原始查询词（经词形还原命中时保留原始形态便于界面展示）。
  final String? queryWord;

  String get formattedMeaning =>
      partOfSpeech.isEmpty ? meaningZh : '$partOfSpeech $meaningZh';

  DictionaryEntry copyWith({String? queryWord}) {
    return DictionaryEntry(
      word: word,
      phonetic: phonetic,
      partOfSpeech: partOfSpeech,
      meaningZh: meaningZh,
      meaningEn: meaningEn,
      example: example,
      hitDict: hitDict,
      queryWord: queryWord ?? this.queryWord,
    );
  }
}

/// 离线英汉词典加载与查词引擎（支持懒加载、词形还原与未命中兜底）。
class OfflineDictionary {
  OfflineDictionary({
    this.bundle,
    this.assetPath = 'assets/data/dictionary.json',
  });

  final AssetBundle? bundle;
  final String assetPath;

  Map<String, DictionaryEntry>? _index;
  Future<void>? _loadingFuture;

  static const Map<String, String> _irregularLemmas = <String, String>{
    'are': 'be',
    'was': 'be',
    'were': 'be',
    'been': 'be',
    'better': 'good',
    'best': 'good',
    'worse': 'bad',
    'worst': 'bad',
    'began': 'begin',
    'begun': 'begin',
    'brought': 'bring',
    'built': 'build',
    'bought': 'buy',
    'caught': 'catch',
    'children': 'child',
    'chose': 'choose',
    'chosen': 'choose',
    'came': 'come',
    'did': 'do',
    'done': 'do',
    'drawn': 'draw',
    'drew': 'draw',
    'driven': 'drive',
    'drove': 'drive',
    'fell': 'fall',
    'fallen': 'fall',
    'felt': 'feel',
    'feet': 'foot',
    'found': 'find',
    'gave': 'give',
    'given': 'give',
    'went': 'go',
    'gone': 'go',
    'grew': 'grow',
    'grown': 'grow',
    'had': 'have',
    'heard': 'hear',
    'held': 'hold',
    'kept': 'keep',
    'knew': 'know',
    'known': 'know',
    'led': 'lead',
    'left': 'leave',
    'lost': 'lose',
    'made': 'make',
    'meant': 'mean',
    'men': 'man',
    'met': 'meet',
    'paid': 'pay',
    'people': 'person',
    'ran': 'run',
    'risen': 'rise',
    'rose': 'rise',
    'said': 'say',
    'saw': 'see',
    'seen': 'see',
    'sent': 'send',
    'shown': 'show',
    'spent': 'spend',
    'spoke': 'speak',
    'spoken': 'speak',
    'stood': 'stand',
    'taken': 'take',
    'took': 'take',
    'taught': 'teach',
    'thought': 'think',
    'told': 'tell',
    'understood': 'understand',
    'women': 'woman',
    'won': 'win',
    'wore': 'wear',
    'worn': 'wear',
    'wrote': 'write',
    'written': 'write',
  };

  bool get isLoaded => _index != null;

  int get entryCount => _index?.length ?? 0;

  /// 懒加载并解析离线词典 JSON，建立小写词元内存索引。
  Future<void> ensureLoaded() async {
    if (_index != null) {
      return;
    }
    _loadingFuture ??= _loadInternal();
    await _loadingFuture;
  }

  Future<void> _loadInternal() async {
    final assetBundle = bundle ?? rootBundle;
    final raw = await assetBundle.loadString(assetPath);
    final decoded = jsonDecode(raw) as List<dynamic>;
    final map = <String, DictionaryEntry>{};
    for (final item in decoded) {
      final entry = DictionaryEntry.fromJson(
        Map<String, dynamic>.from(item as Map),
      );
      map[entry.word] = entry;
    }
    _index = map;
  }

  /// 异步查询单词（首次调用自动触发懒加载）。
  Future<DictionaryEntry> lookup(String rawWord) async {
    await ensureLoaded();
    return lookupSync(rawWord);
  }

  /// 同步查询单词（调用前需确保已执行 [ensureLoaded]）。
  DictionaryEntry lookupSync(String rawWord) {
    final index = _index;
    final normalized = normalizeWord(rawWord);
    if (normalized.isEmpty || index == null) {
      return _fallbackEntry(normalized.isEmpty ? rawWord.trim() : normalized);
    }

    final exact = index[normalized];
    if (exact != null) {
      return exact.copyWith(queryWord: normalized);
    }

    for (final candidate in _generateLemmaCandidates(normalized)) {
      final matched = index[candidate];
      if (matched != null) {
        return matched.copyWith(queryWord: normalized);
      }
    }

    return _fallbackEntry(normalized);
  }

  /// 归一化英文单词：去除首尾标点并转为小写。
  static String normalizeWord(String rawWord) {
    final trimmed = rawWord.trim().toLowerCase();
    return trimmed.replaceAll(RegExp(r"^[^a-z]+|[^a-z]+$"), '');
  }

  /// 生成常见英语变形词的词根候选列表（供词典查词与阅读器变形词下划线/高亮匹配复用）。
  static List<String> lemmaCandidates(String normalizedWord) {
    if (normalizedWord.isEmpty) {
      return const <String>[];
    }
    return _generateLemmaCandidates(normalizedWord);
  }

  static List<String> _generateLemmaCandidates(String word) {
    final candidates = <String>[];
    void addCandidate(String value) {
      if (value.isNotEmpty && value != word && !candidates.contains(value)) {
        candidates.add(value);
      }
    }

    final irregular = _irregularLemmas[word];
    if (irregular != null) {
      addCandidate(irregular);
    }

    if (word.endsWith("'s") || word.endsWith('’s')) {
      addCandidate(word.substring(0, word.length - 2));
    }

    // 复数与第三人称单数还原
    if (word.endsWith('ies') && word.length > 4) {
      addCandidate('${word.substring(0, word.length - 3)}y');
    }
    if (word.endsWith('ves') && word.length > 4) {
      addCandidate('${word.substring(0, word.length - 3)}f');
      addCandidate('${word.substring(0, word.length - 3)}fe');
    }
    if (word.endsWith('es') && word.length > 3) {
      addCandidate(word.substring(0, word.length - 2));
      addCandidate(word.substring(0, word.length - 1));
    }
    if (word.endsWith('s') && !word.endsWith('ss') && word.length > 2) {
      addCandidate(word.substring(0, word.length - 1));
    }

    // 过去式 / 过去分词还原
    if (word.endsWith('ied') && word.length > 4) {
      addCandidate('${word.substring(0, word.length - 3)}y');
    }
    if (word.endsWith('ed') && word.length > 4) {
      final stem = word.substring(0, word.length - 2);
      addCandidate(stem);
      addCandidate(word.substring(0, word.length - 1));
      if (stem.length >= 2 && stem[stem.length - 1] == stem[stem.length - 2]) {
        addCandidate(stem.substring(0, stem.length - 1));
      }
    }

    // 现在分词 / 动名词还原
    if (word.endsWith('ying') && word.length > 5) {
      addCandidate('${word.substring(0, word.length - 4)}ie');
    }
    if (word.endsWith('ing') && word.length > 5) {
      final stem = word.substring(0, word.length - 3);
      addCandidate(stem);
      addCandidate('${stem}e');
      if (stem.length >= 2 && stem[stem.length - 1] == stem[stem.length - 2]) {
        addCandidate(stem.substring(0, stem.length - 1));
      }
    }

    // 比较级、最高级与副词还原
    if (word.endsWith('ier') && word.length > 4) {
      addCandidate('${word.substring(0, word.length - 3)}y');
    }
    if (word.endsWith('iest') && word.length > 5) {
      addCandidate('${word.substring(0, word.length - 4)}y');
    }
    if (word.endsWith('er') && word.length > 4) {
      final stem = word.substring(0, word.length - 2);
      addCandidate(stem);
      addCandidate(word.substring(0, word.length - 1));
      if (stem.length >= 2 && stem[stem.length - 1] == stem[stem.length - 2]) {
        addCandidate(stem.substring(0, stem.length - 1));
      }
    }
    if (word.endsWith('est') && word.length > 5) {
      final stem = word.substring(0, word.length - 3);
      addCandidate(stem);
      addCandidate(word.substring(0, word.length - 2));
      if (stem.length >= 2 && stem[stem.length - 1] == stem[stem.length - 2]) {
        addCandidate(stem.substring(0, stem.length - 1));
      }
    }
    if (word.endsWith('ily') && word.length > 4) {
      addCandidate('${word.substring(0, word.length - 3)}y');
    }
    if (word.endsWith('ly') && word.length > 4) {
      addCandidate(word.substring(0, word.length - 2));
    }

    return candidates;
  }

  static DictionaryEntry _fallbackEntry(String word) {
    return DictionaryEntry(
      word: word,
      phonetic: '',
      partOfSpeech: 'n./v.',
      meaningZh: '离线词典暂未收录，建议结合原文语境收藏复习',
      meaningEn:
          'Not listed in the offline lexicon; review in article context.',
      example: '',
      hitDict: false,
      queryWord: word,
    );
  }
}
