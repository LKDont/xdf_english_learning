import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/analytics/analytics_models.dart';
import '../../core/analytics/analytics_providers.dart';
import '../../core/analytics/analytics_service.dart';
import '../../core/analytics/reading_timer.dart';
import '../../core/animations/anim_constants.dart';
import '../../core/animations/interactive_route.dart';
import '../../core/animations/shimmer_box.dart';
import '../../core/db/app_database.dart';
import '../../core/mock/connectivity_service.dart';
import '../../core/utils/word_tokenizer.dart';
import '../articles/article_models.dart';
import '../auth/auth_providers.dart';
import '../vocabulary/vocabulary_providers.dart';
import 'reader_models.dart';
import 'reader_repository.dart';
import 'reader_settings_provider.dart';
import 'widgets/completion_celebration_dialog.dart';
import 'widgets/interactive_paragraph.dart';
import 'widgets/typography_settings_sheet.dart';
import 'widgets/word_lookup_sheet.dart';

/// 顶部吸顶栏与进度条局部刷新状态（通过 `ValueNotifier` 驱动，绝不触发正文 `setState`）。
class _ReaderHeaderState {
  const _ReaderHeaderState({
    required this.headerOpacity,
    required this.progressRatio,
    required this.isCompleted,
  });

  final double headerOpacity;
  final double progressRatio;
  final bool isCompleted;
}

/// ReadFlow 文章精读详情页（全宽通栏封面、滚动联动顶栏、排版主题、四重防丢进度、文末完读与上下篇切换）。
class ArticleReaderPage extends ConsumerStatefulWidget {
  const ArticleReaderPage({
    super.key,
    required this.articleId,
    this.initialArticle,
    this.orderedArticleIds,
    this.initialParagraphIdx,
    this.highlightWord,
    this.openSource = 'list',
  });

  final String articleId;
  final ArticleRecord? initialArticle;
  final List<String>? orderedArticleIds;

  /// 由生词本「跳回原文」传入的目标段落索引。
  final int? initialParagraphIdx;

  /// 由生词本「跳回原文」传入的高亮目标词。
  final String? highlightWord;

  /// 打开来源（`list` / `search` / `vocab_jump` / `next_prev`），用于 `article_open` 埋点。
  final String openSource;

  @override
  ConsumerState<ArticleReaderPage> createState() => _ArticleReaderPageState();
}

class _ArticleReaderPageState extends ConsumerState<ArticleReaderPage>
    with SingleTickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<_ReaderHeaderState> _headerState =
      ValueNotifier<_ReaderHeaderState>(
        const _ReaderHeaderState(
          headerOpacity: 0.0,
          progressRatio: 0.0,
          isCompleted: false,
        ),
      );

  late final AnimationController _pulseController;
  late final AppLifecycleListener _lifecycleListener;
  late final ReaderRepository _readerRepo;
  late final AnalyticsService _analyticsService;
  late final String _userId;
  final ReadingTimer _readingTimer = ReadingTimer();

  Timer? _scrollDebounceTimer;
  Timer? _heartbeatTimer;

  bool _isLoading = true;
  bool _articleOpenTracked = false;
  String _lastThemeName = ReadFlowThemeMode.light.name;
  ReaderArticlePayload? _payload;
  List<String> _paragraphs = const <String>[];
  List<GlobalKey> _paragraphKeys = const <GlobalKey>[];

  String? _activeLookupWord;
  int? _activeLookupParagraphIdx;
  String? _pulseHighlightWord;
  int? _pulseHighlightParagraphIdx;

  bool _isResumed = true;
  bool _hasRestoredPosition = false;
  bool _isRestoringPosition = false;
  bool _isCompleted = false;
  double _currentProgressRatio = 0.0;
  double _currentScrollOffset = 0.0;
  int _currentAnchorParagraphIdx = 0;
  int _totalReadSeconds = 0;
  int _sessionReadSeconds = 0;
  bool _hasDirtyProgress = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _readerRepo = ref.read(readerRepositoryProvider);
    _analyticsService = ref.read(analyticsServiceProvider);
    _userId = ref.read(authControllerProvider).session?.user.id ?? '';
    _scrollController.addListener(_handleScroll);
    _lifecycleListener = AppLifecycleListener(
      onResume: () {
        _isResumed = true;
        _readingTimer.onForegroundChanged(true);
      },
      onInactive: () {
        _isResumed = false;
        _readingTimer.onForegroundChanged(false);
        _settleReadingDuration();
        _captureAndFlushProgress(force: true);
      },
      onPause: () {
        _isResumed = false;
        _readingTimer.onForegroundChanged(false);
        _settleReadingDuration();
        _captureAndFlushProgress(force: true);
      },
    );
    _startHeartbeat();
    unawaited(_loadArticle());
  }

  @override
  void dispose() {
    _scrollDebounceTimer?.cancel();
    _heartbeatTimer?.cancel();
    _readingTimer.onPageActiveChanged(false);
    _settleReadingDuration();
    if (_hasDirtyProgress) {
      _captureScrollSnapshot();
      unawaited(_flushProgress());
    }
    _pulseController.dispose();
    _lifecycleListener.dispose();
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    _headerState.dispose();
    super.dispose();
  }

  /// 同步采样当前滚动位置、精确比例与锚点段落（避免退出时 300ms 防抖尚未触发导致落库滞后）。
  void _captureScrollSnapshot() {
    if (!(_payload?.isReady ?? false) ||
        !_scrollController.hasClients ||
        _isRestoringPosition) {
      return;
    }
    final position = _scrollController.position;
    final pixels = position.pixels < 0 ? 0.0 : position.pixels;
    final maxExtent = position.maxScrollExtent;
    _currentScrollOffset = pixels;
    if (maxExtent > 0) {
      final rawRatio = (pixels / maxExtent).clamp(0.0, 0.99);
      _currentProgressRatio = _isCompleted ? 1.0 : rawRatio;
    }
    _currentAnchorParagraphIdx = _detectAnchorParagraphIndex();
  }

  void _captureAndFlushProgress({bool force = false}) {
    _scrollDebounceTimer?.cancel();
    if (!(_payload?.isReady ?? false)) {
      return;
    }
    if (!force && !_hasDirtyProgress) {
      return;
    }
    _captureScrollSnapshot();
    unawaited(_flushProgress());
  }

  void _settleReadingDuration() {
    if (!(_payload?.isReady ?? false)) {
      return;
    }
    final settled = _readingTimer.settle();
    if (settled == null) {
      return;
    }
    unawaited(
      _analyticsService.track(
        AnalyticsEventNames.readDuration,
        <String, Object?>{
          'article_id': widget.articleId,
          'duration_sec': settled.durationSec,
          'scroll_depth': double.parse(
            settled.maxScrollDepth.toStringAsFixed(3),
          ),
          'is_completed': _isCompleted,
          'theme': _lastThemeName,
        },
      ),
    );
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_isResumed || !mounted || !(_payload?.isReady ?? false)) {
        return;
      }
      _totalReadSeconds += 5;
      _sessionReadSeconds += 5;
      _hasDirtyProgress = true;
      unawaited(_flushProgress());
    });
  }

  Future<void> _loadArticle() async {
    await ref.read(readerSettingsProvider.notifier).ensureLoaded();
    if (!mounted) {
      return;
    }
    final token = ref.read(authControllerProvider).session?.token;
    final isOffline = ref.read(connectivityProvider);
    final payload = await _readerRepo.loadArticleForReading(
      articleId: widget.articleId,
      userId: _userId,
      token: token,
      isOffline: isOffline,
      orderedArticleIds: widget.orderedArticleIds,
    );
    if (!mounted) {
      return;
    }

    final article = payload.article;
    final progress = payload.progress;
    final paragraphs = (article != null && article.content.trim().isNotEmpty)
        ? article.content
              .split(RegExp(r'\n\s*\n'))
              .map((String p) => p.trim())
              .where((String p) => p.isNotEmpty)
              .toList(growable: false)
        : const <String>[];

    _isCompleted = (progress?.isCompleted ?? 0) == 1;
    _currentProgressRatio = _isCompleted
        ? 1.0
        : (progress?.progressRatio ?? 0.0).clamp(0.0, 0.99);
    _currentScrollOffset = progress?.scrollOffset ?? 0.0;
    _currentAnchorParagraphIdx = progress?.anchorParagraphIdx ?? 0;
    _totalReadSeconds = progress?.totalReadSeconds ?? 0;

    _headerState.value = _ReaderHeaderState(
      headerOpacity: 0.0,
      progressRatio: _currentProgressRatio,
      isCompleted: _isCompleted,
    );

    setState(() {
      _payload = payload;
      _paragraphs = paragraphs;
      _paragraphKeys = List<GlobalKey>.generate(
        paragraphs.length,
        (_) => GlobalKey(),
      );
      _isLoading = false;
    });

    if (payload.isReady && article != null) {
      _readingTimer.start(initialScrollDepth: _currentProgressRatio);
      if (!_articleOpenTracked) {
        _articleOpenTracked = true;
        unawaited(
          _analyticsService.track(
            AnalyticsEventNames.articleOpen,
            <String, Object?>{
              'article_id': article.id,
              'category': article.category,
              'difficulty': article.difficulty,
              'source': widget.openSource,
            },
          ),
        );
        if (isOffline && payload.status == ArticleLoadStatus.readyFromCache) {
          unawaited(
            _analyticsService.track(
              AnalyticsEventNames.offlineHit,
              <String, Object?>{'scene': 'detail', 'article_id': article.id},
            ),
          );
        }
      }
    }

    if (payload.isReady && !_hasRestoredPosition) {
      _hasRestoredPosition = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        unawaited(_restoreReadingPosition());
      });
    }
  }

  Future<void> _restoreReadingPosition() async {
    if (!mounted || !_scrollController.hasClients) {
      return;
    }

    // 1. 来自生词本「跳回原文」的显式段落定位：精确定位到目标段落并触发脉冲高亮。
    final jumpParagraph = widget.initialParagraphIdx;
    if (jumpParagraph != null &&
        jumpParagraph >= 0 &&
        jumpParagraph < _paragraphKeys.length) {
      final targetContext = _paragraphKeys[jumpParagraph].currentContext;
      if (targetContext != null) {
        await Scrollable.ensureVisible(
          targetContext,
          alignment: 0.16,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
        _triggerJumpPulseIfNeeded(jumpParagraph);
        return;
      }
    }

    // 2. 常规退出重进：优先按精确像素偏移（排版未变）或精确阅读比例（字号/行距变更后）恢复，
    //    避免按段落顶对齐跳回导致段内进度回退（例如 46% 退回 41%）。
    final maxExtent = _scrollController.position.maxScrollExtent;
    double? targetOffset;
    if (maxExtent > 0) {
      if (_isCompleted && _currentScrollOffset > 0) {
        targetOffset = _currentScrollOffset.clamp(0.0, maxExtent);
      } else if (_currentScrollOffset > 0) {
        final ratioFromOffset = (_currentScrollOffset / maxExtent).clamp(
          0.0,
          0.99,
        );
        final layoutConsistent =
            _currentProgressRatio <= 0.0 ||
            (ratioFromOffset - _currentProgressRatio).abs() <= 0.015;
        targetOffset = layoutConsistent
            ? _currentScrollOffset.clamp(0.0, maxExtent)
            : (_currentProgressRatio * maxExtent).clamp(0.0, maxExtent);
      } else if (_currentProgressRatio > 0 && !_isCompleted) {
        targetOffset = (_currentProgressRatio * maxExtent).clamp(
          0.0,
          maxExtent,
        );
      }
    }

    if (targetOffset != null && targetOffset > 0) {
      _isRestoringPosition = true;
      try {
        _scrollController.jumpTo(targetOffset);
        _currentScrollOffset = _scrollController.position.pixels;
        _headerState.value = _ReaderHeaderState(
          headerOpacity: _computeHeaderOpacity(_currentScrollOffset),
          progressRatio: _currentProgressRatio,
          isCompleted: _isCompleted,
        );
      } finally {
        _isRestoringPosition = false;
      }
      _triggerJumpPulseIfNeeded(widget.initialParagraphIdx);
      return;
    }

    // 3. 仅有段落锚点（无像素/比例记录）时的兜底恢复。
    if (_currentAnchorParagraphIdx > 0 &&
        _currentAnchorParagraphIdx < _paragraphKeys.length) {
      final targetContext =
          _paragraphKeys[_currentAnchorParagraphIdx].currentContext;
      if (targetContext != null) {
        _isRestoringPosition = true;
        try {
          await Scrollable.ensureVisible(
            targetContext,
            alignment: 0.16,
            duration: Duration.zero,
          );
          if (mounted && _scrollController.hasClients) {
            _currentScrollOffset = _scrollController.position.pixels;
            _headerState.value = _ReaderHeaderState(
              headerOpacity: _computeHeaderOpacity(_currentScrollOffset),
              progressRatio: _currentProgressRatio,
              isCompleted: _isCompleted,
            );
          }
        } finally {
          _isRestoringPosition = false;
        }
      }
    }
    _triggerJumpPulseIfNeeded(widget.initialParagraphIdx);
  }

  void _triggerJumpPulseIfNeeded(int? paragraphIdx) {
    final targetWord = widget.highlightWord?.trim();
    if (targetWord == null || targetWord.isEmpty || !mounted) {
      return;
    }
    setState(() {
      _pulseHighlightWord = WordTokenizer.normalize(targetWord);
      _pulseHighlightParagraphIdx = paragraphIdx;
    });
    unawaited(_pulseController.forward(from: 0.0));
  }

  Future<void> _handleWordLongPress(
    int paragraphIdx,
    WordToken token,
    String sentenceContext,
  ) async {
    _readingTimer.recordInteraction();
    unawaited(HapticFeedback.selectionClick());
    final vocabRepo = ref.read(vocabularyRepositoryProvider);
    final collectedSet =
        ref.read(collectedWordsSetProvider).value ?? const <String>{};
    final entry = await vocabRepo.lookupWord(token.normalizedWord);
    if (!mounted) {
      return;
    }

    final targetNormalized = entry.hitDict ? entry.word : token.normalizedWord;
    unawaited(
      _analyticsService.track(AnalyticsEventNames.wordLookup, <String, Object?>{
        'article_id': widget.articleId,
        'word': targetNormalized,
        'hit_dict': entry.hitDict,
        'paragraph_idx': paragraphIdx,
      }),
    );
    final initiallyCollected =
        collectedSet.contains(targetNormalized) ||
        collectedSet.contains(token.normalizedWord);

    setState(() {
      _activeLookupWord = token.normalizedWord;
      _activeLookupParagraphIdx = paragraphIdx;
    });

    final settings = ref.read(readerSettingsProvider);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) {
        return Theme(
          data: buildReadFlowTheme(settings.themeMode),
          child: WordLookupSheet(
            displayWord: token.text,
            normalizedWord: targetNormalized,
            entry: entry,
            sentenceContext: sentenceContext,
            initiallyCollected: initiallyCollected,
            onToggleCollect: (bool nextCollected) async {
              if (_userId.isEmpty) {
                return false;
              }
              if (nextCollected) {
                await vocabRepo.collectWord(
                  userId: _userId,
                  word: entry.hitDict ? entry.word : token.text,
                  normalizedWord: targetNormalized,
                  phonetic: entry.phonetic,
                  meaning: entry.formattedMeaning,
                  articleId: widget.articleId,
                  paragraphIdx: paragraphIdx,
                  sentenceContext: sentenceContext,
                );
                unawaited(
                  _analyticsService.track(
                    AnalyticsEventNames.wordCollect,
                    <String, Object?>{
                      'article_id': widget.articleId,
                      'word': targetNormalized,
                      'action': 'add',
                      'paragraph_idx': paragraphIdx,
                    },
                  ),
                );
                return true;
              } else {
                await vocabRepo.softDeleteWord(
                  userId: _userId,
                  normalizedWord: targetNormalized,
                );
                if (token.normalizedWord != targetNormalized) {
                  await vocabRepo.softDeleteWord(
                    userId: _userId,
                    normalizedWord: token.normalizedWord,
                  );
                }
                unawaited(
                  _analyticsService.track(
                    AnalyticsEventNames.wordCollect,
                    <String, Object?>{
                      'article_id': widget.articleId,
                      'word': targetNormalized,
                      'action': 'remove',
                      'paragraph_idx': paragraphIdx,
                    },
                  ),
                );
                return false;
              }
            },
          ),
        );
      },
    );

    if (mounted) {
      setState(() {
        _activeLookupWord = null;
        _activeLookupParagraphIdx = null;
      });
    }
  }

  double _computeHeaderOpacity(double pixels) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final coverHeight = screenWidth * 9 / 16;
    final fadeStart = coverHeight * 0.65;
    final fadeEnd = coverHeight + 48;
    return ((pixels - fadeStart) / (fadeEnd - fadeStart)).clamp(0.0, 1.0);
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    final pixels = position.pixels;
    final maxExtent = position.maxScrollExtent;
    final headerOpacity = _computeHeaderOpacity(pixels);

    if (_isRestoringPosition) {
      _headerState.value = _ReaderHeaderState(
        headerOpacity: headerOpacity,
        progressRatio: _currentProgressRatio,
        isCompleted: _isCompleted,
      );
      return;
    }

    final rawRatio = maxExtent <= 0 ? 0.0 : (pixels / maxExtent);
    // 严格遵守 99% 完读边界：未点击「阅读完成」前上限锁定在 0.99
    final nextRatio = _isCompleted ? 1.0 : rawRatio.clamp(0.0, 0.99);

    _currentScrollOffset = pixels < 0 ? 0.0 : pixels;
    if (nextRatio > _currentProgressRatio || !_isCompleted) {
      _currentProgressRatio = _isCompleted ? 1.0 : nextRatio;
    }
    _readingTimer.recordInteraction(scrollDepth: _currentProgressRatio);
    _hasDirtyProgress = true;

    _headerState.value = _ReaderHeaderState(
      headerOpacity: headerOpacity,
      progressRatio: _currentProgressRatio,
      isCompleted: _isCompleted,
    );

    _scrollDebounceTimer?.cancel();
    _scrollDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      _currentAnchorParagraphIdx = _detectAnchorParagraphIndex();
      unawaited(_flushProgress());
    });
  }

  int _detectAnchorParagraphIndex() {
    if (_paragraphKeys.isEmpty) {
      return 0;
    }
    final topAnchorY = MediaQuery.paddingOf(context).top + 72.0;
    for (var i = 0; i < _paragraphKeys.length; i++) {
      final ctx = _paragraphKeys[i].currentContext;
      if (ctx == null) {
        continue;
      }
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) {
        continue;
      }
      final bottomY = box.localToGlobal(Offset(0, box.size.height)).dy;
      if (bottomY >= topAnchorY) {
        return i;
      }
    }
    return _paragraphKeys.length - 1;
  }

  Future<void> _flushProgress() async {
    if (_userId.isEmpty || !(_payload?.isReady ?? false)) {
      return;
    }
    _hasDirtyProgress = false;
    try {
      await _readerRepo.saveProgress(
        userId: _userId,
        articleId: widget.articleId,
        progressRatio: _currentProgressRatio,
        scrollOffset: _currentScrollOffset,
        anchorParagraphIdx: _currentAnchorParagraphIdx,
        totalReadSeconds: _totalReadSeconds,
      );
    } on Object {
      // 退出或并发写库异常不阻塞页面生命周期
    }
  }

  Future<void> _handleShare() async {
    final article = _payload?.article ?? widget.initialArticle;
    if (article == null) {
      return;
    }
    final percent = _isCompleted
        ? 100
        : (_currentProgressRatio * 100).round().clamp(0, 99);
    final shareText =
        '${article.title}\n\n${article.summary}\n\n阅读进度：$percent% · 来自 ReadFlow';
    await Clipboard.setData(ClipboardData(text: shareText));
    unawaited(
      _analyticsService.track(
        AnalyticsEventNames.articleShare,
        <String, Object?>{
          'article_id': article.id,
          'channel': 'clipboard',
          'is_offline': ref.read(connectivityProvider),
        },
      ),
    );
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('已复制文章摘要，可粘贴分享'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );
  }

  Future<void> _openTypographySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) {
        return TypographySettingsSheet(
          readSeconds: _totalReadSeconds,
          progressRatio: _currentProgressRatio,
          isCompleted: _isCompleted,
        );
      },
    );
  }

  Future<void> _handleCompleteReading() async {
    if (_userId.isEmpty || !(_payload?.isReady ?? false)) {
      return;
    }
    _scrollDebounceTimer?.cancel();
    _currentAnchorParagraphIdx = _detectAnchorParagraphIndex();

    final summary = await _readerRepo.markArticleCompleted(
      userId: _userId,
      articleId: widget.articleId,
      scrollOffset: _currentScrollOffset,
      anchorParagraphIdx: _currentAnchorParagraphIdx,
      totalReadSeconds: _totalReadSeconds,
      sessionReadSeconds: _sessionReadSeconds,
      nextArticleId: _payload?.nextArticleId,
    );
    if (!mounted) {
      return;
    }

    setState(() {
      _isCompleted = true;
      _currentProgressRatio = 1.0;
    });
    _readingTimer.updateScrollDepth(1.0);
    if (summary.isFirstCompletion) {
      final article = _payload?.article ?? widget.initialArticle;
      unawaited(
        _analyticsService.track(
          AnalyticsEventNames.articleFinish,
          <String, Object?>{
            'article_id': widget.articleId,
            'total_read_sec': summary.totalReadSeconds,
            if (article != null) 'difficulty': article.difficulty,
            if (article != null) 'word_count': article.wordCount,
          },
        ),
      );
    }
    _headerState.value = _ReaderHeaderState(
      headerOpacity: _headerState.value.headerOpacity,
      progressRatio: 1.0,
      isCompleted: true,
    );

    final settings = ref.read(readerSettingsProvider);
    final action = await showDialog<CompletionDialogAction>(
      context: context,
      builder: (BuildContext dialogContext) {
        return Theme(
          data: buildReadFlowTheme(settings.themeMode),
          child: CompletionCelebrationDialog(summary: summary),
        );
      },
    );

    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case CompletionDialogAction.readNext:
        final nextId = summary.nextArticleId;
        if (nextId != null) {
          await _switchToNeighbor(nextId, isNext: true);
        }
      case CompletionDialogAction.finishAndBack:
        Navigator.of(context).maybePop(true);
      case CompletionDialogAction.stayOnPage:
        break;
    }
  }

  Future<void> _switchToNeighbor(
    String targetArticleId, {
    required bool isNext,
  }) async {
    _scrollDebounceTimer?.cancel();
    _currentAnchorParagraphIdx = _detectAnchorParagraphIndex();
    _settleReadingDuration();
    await _flushProgress();

    final isOffline = ref.read(connectivityProvider);
    if (isOffline) {
      final cached = await _readerRepo.isArticleCached(targetArticleId);
      if (!cached) {
        if (!mounted) {
          return;
        }
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(isNext ? '下一篇尚未缓存正文，联网后即可阅读' : '上一篇尚未缓存正文，联网后即可阅读'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        return;
      }
    }

    if (!mounted) {
      return;
    }
    await AppRouter.replaceArticleReader<void, void>(
      context,
      articleId: targetArticleId,
      orderedArticleIds: widget.orderedArticleIds,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(readerSettingsProvider);
    _lastThemeName = settings.themeMode.name;
    final collectedWords =
        ref.watch(collectedWordsSetProvider).value ?? const <String>{};
    final readerTheme = buildReadFlowTheme(settings.themeMode);
    final colors = ReadFlowColors.forMode(settings.themeMode);
    final article = _payload?.article ?? widget.initialArticle;

    return PopScope(
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) {
          _captureAndFlushProgress();
        }
      },
      child: Theme(
        data: readerTheme,
        child: Scaffold(
          backgroundColor: colors.canvas,
          body: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _readingTimer.recordInteraction(),
            onPointerMove: (_) => _readingTimer.recordInteraction(),
            child: Stack(
              children: <Widget>[
                _buildScrollableContent(
                  context,
                  colors,
                  settings,
                  article,
                  collectedWords,
                ),
                _buildOverlayHeader(context, colors, article),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScrollableContent(
    BuildContext context,
    ReadFlowColors colors,
    ReaderSettings settings,
    ArticleRecord? article,
    Set<String> collectedWords,
  ) {
    final status = _payload?.status;

    return CustomScrollView(
      key: const Key('reader_scroll_view'),
      controller: _scrollController,
      slivers: <Widget>[
        // 1. 全宽通栏封面（零左右边距，延伸至状态栏下方，共享元素飞行期间平滑插值圆角）
        SliverToBoxAdapter(
          child: ArticleCoverHero(
            articleId: widget.articleId,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: article != null
                  ? Image.asset(
                      article.coverAsset,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (
                        BuildContext context,
                        Object error,
                        StackTrace? stackTrace,
                      ) => ColoredBox(color: colors.hairline),
                    )
                  : ColoredBox(color: colors.hairline),
            ),
          ),
        ),
        // 2. 分类难度标签、衬线大标题与正文区
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            ReadFlowSpacing.pageHorizontal,
            18,
            ReadFlowSpacing.pageHorizontal,
            40,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (article != null) ...<Widget>[
                  Text(
                    '${ArticleCategoryOption.labelOf(article.category)} · ${article.difficulty}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: colors.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ArticleTitleHero(
                    articleId: article.id,
                    title: article.title,
                    style: ReadFlowTypography.readerTitleStyle(
                      color: colors.inkPrimary,
                      fontSize: 24,
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                if (_isLoading)
                  _buildBodyShimmer(colors)
                else if (status == ArticleLoadStatus.offlineUncached)
                  _buildOfflineUncachedCard(
                    context,
                    colors,
                    _payload?.offlineMessage ??
                        ReaderRepository.offlineUncachedTip,
                  )
                else if (status == ArticleLoadStatus.notFound)
                  _buildOfflineUncachedCard(context, colors, '未找到对应文章内容')
                else
                  _buildBodyEntrance(
                    context,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        ...List<Widget>.generate(_paragraphs.length, (
                          int index,
                        ) {
                          final bodyStyle = ReadFlowTypography.readerBodyStyle(
                            color: colors.inkPrimary,
                            fontSize: settings.fontSize,
                            lineHeight: settings.lineHeight,
                          );
                          final isPulseTarget =
                              _pulseHighlightWord != null &&
                              (_pulseHighlightParagraphIdx == null ||
                                  _pulseHighlightParagraphIdx == index);
                          final activeWordForPara =
                              _activeLookupParagraphIdx == index
                              ? _activeLookupWord
                              : null;

                          Widget paragraphWidget;
                          if (isPulseTarget) {
                            paragraphWidget = AnimatedBuilder(
                              animation: _pulseController,
                              builder: (BuildContext context, Widget? child) {
                                final pulse = _pulseController.isAnimating
                                    ? math
                                          .sin(
                                            _pulseController.value *
                                                math.pi *
                                                2,
                                          )
                                          .abs()
                                    : 0.0;
                                return InteractiveParagraph(
                                  paragraph: _paragraphs[index],
                                  paragraphIndex: index,
                                  textStyle: bodyStyle,
                                  collectedWords: collectedWords,
                                  activeLookupWord: activeWordForPara,
                                  pulseHighlightWord: _pulseHighlightWord,
                                  pulseValue: pulse,
                                  onWordLongPress:
                                      (WordToken token, String sentence) {
                                        unawaited(
                                          _handleWordLongPress(
                                            index,
                                            token,
                                            sentence,
                                          ),
                                        );
                                      },
                                );
                              },
                            );
                          } else {
                            paragraphWidget = InteractiveParagraph(
                              paragraph: _paragraphs[index],
                              paragraphIndex: index,
                              textStyle: bodyStyle,
                              collectedWords: collectedWords,
                              activeLookupWord: activeWordForPara,
                              onWordLongPress:
                                  (WordToken token, String sentence) {
                                    unawaited(
                                      _handleWordLongPress(
                                        index,
                                        token,
                                        sentence,
                                      ),
                                    );
                                  },
                            );
                          }

                          return Padding(
                            key: _paragraphKeys[index],
                            padding: const EdgeInsets.only(bottom: 18),
                            child: paragraphWidget,
                          );
                        }),
                        const SizedBox(height: 12),
                        Divider(color: colors.hairline),
                        const SizedBox(height: 20),
                        _buildArticleFooterControls(context, colors),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 正文首屏协同入场：绑定路由动画后 65%（`Interval(0.35, 1.0)`），从 `+20px` 柔和上移淡入，
  /// 直达渲染或无路由动画时安全降级为静态呈现。
  Widget _buildBodyEntrance(BuildContext context, {required Widget child}) {
    final routeAnimation = ModalRoute.of(context)?.animation;
    if (routeAnimation == null) {
      return child;
    }
    return AnimatedBuilder(
      animation: routeAnimation,
      child: child,
      builder: (BuildContext context, Widget? builtChild) {
        final t = AnimConstants.articleBodyEnterInterval.transform(
          routeAnimation.value.clamp(0.0, 1.0),
        );
        final dy = AnimConstants.articleBodyEnterTranslateY * (1.0 - t);
        return RepaintBoundary(
          child: Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, dy),
              child: builtChild,
            ),
          ),
        );
      },
    );
  }

  Widget _buildBodyShimmer(ReadFlowColors colors) {
    return const ShimmerScope(
      key: Key('reader_body_shimmer'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          ShimmerBox(height: 16),
          SizedBox(height: 10),
          ShimmerBox(height: 16),
          SizedBox(height: 10),
          ShimmerBox(width: 240, height: 16),
          SizedBox(height: 22),
          ShimmerBox(height: 16),
          SizedBox(height: 10),
          ShimmerBox(height: 16),
          SizedBox(height: 10),
          ShimmerBox(width: 200, height: 16),
        ],
      ),
    );
  }

  Widget _buildOfflineUncachedCard(
    BuildContext context,
    ReadFlowColors colors,
    String message,
  ) {
    return Container(
      key: const Key('reader_offline_uncached_card'),
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: ReadFlowRadius.cardBorderRadius,
        border: Border.all(color: colors.hairline, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.cloud_off_rounded, size: 40, color: colors.inkSecondary),
          const SizedBox(height: 14),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              color: colors.inkPrimary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 18),
          FilledButton(
            key: const Key('reader_offline_back_button'),
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('返回文章列表'),
          ),
        ],
      ),
    );
  }

  Widget _buildArticleFooterControls(
    BuildContext context,
    ReadFlowColors colors,
  ) {
    final prevId = _payload?.prevArticleId;
    final nextId = _payload?.nextArticleId;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        FilledButton.icon(
          key: const Key('reader_complete_button'),
          onPressed: _handleCompleteReading,
          style: FilledButton.styleFrom(
            backgroundColor: _isCompleted ? colors.success : colors.primary,
            minimumSize: const Size.fromHeight(48),
          ),
          icon: Icon(
            _isCompleted
                ? Icons.check_circle_rounded
                : Icons.check_circle_outline_rounded,
            size: 19,
          ),
          label: Text(_isCompleted ? '已完成精读 · 查看打卡' : '阅读完成'),
        ),
        const SizedBox(height: 12),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                key: const Key('reader_prev_article_button'),
                onPressed: prevId == null
                    ? null
                    : () => unawaited(_switchToNeighbor(prevId, isNext: false)),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  side: BorderSide(color: colors.hairline),
                ),
                child: const Text('← 上一篇'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                key: const Key('reader_next_article_button'),
                onPressed: nextId == null
                    ? null
                    : () => unawaited(_switchToNeighbor(nextId, isNext: true)),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  side: BorderSide(color: colors.hairline),
                ),
                child: const Text('下一篇 →'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildOverlayHeader(
    BuildContext context,
    ReadFlowColors colors,
    ArticleRecord? article,
  ) {
    final topPadding = MediaQuery.paddingOf(context).top;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ValueListenableBuilder<_ReaderHeaderState>(
        valueListenable: _headerState,
        builder: (BuildContext context, _ReaderHeaderState metrics, Widget? _) {
          final opacity = metrics.headerOpacity;
          final showStickyBar = opacity > 0.02;
          final pillBg = colors.surface.withValues(
            alpha: (1.0 - opacity) * 0.86,
          );
          final progressColor = metrics.isCompleted
              ? colors.success
              : colors.accent;

          return Container(
            key: const Key('reader_overlay_header'),
            color: colors.canvas.withValues(alpha: opacity),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(height: topPadding),
                SizedBox(
                  height: 52,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: <Widget>[
                        _HeaderActionPill(
                          backgroundColor: pillBg,
                          child: IconButton(
                            key: const Key('reader_back_button'),
                            tooltip: '返回',
                            constraints: const BoxConstraints.tightFor(
                              width: 38,
                              height: 38,
                            ),
                            padding: EdgeInsets.zero,
                            icon: Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 18,
                              color: colors.inkPrimary,
                            ),
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: showStickyBar && article != null
                              ? Opacity(
                                  opacity: opacity,
                                  child: Text(
                                    article.title,
                                    key: const Key('reader_sticky_title'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: colors.inkPrimary,
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        const SizedBox(width: 8),
                        _HeaderActionPill(
                          backgroundColor: pillBg,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              InkWell(
                                key: const Key('reader_typography_button'),
                                borderRadius: const BorderRadius.all(
                                  Radius.circular(20),
                                ),
                                onTap: _openTypographySheet,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 8,
                                  ),
                                  child: Text(
                                    'Aa',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: colors.inkPrimary,
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                key: const Key('reader_share_button'),
                                tooltip: '分享文章',
                                constraints: const BoxConstraints.tightFor(
                                  width: 36,
                                  height: 36,
                                ),
                                padding: EdgeInsets.zero,
                                icon: Icon(
                                  Icons.ios_share_rounded,
                                  size: 18,
                                  color: colors.inkPrimary,
                                ),
                                onPressed: _handleShare,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (showStickyBar)
                  RepaintBoundary(
                    child: Opacity(
                      opacity: opacity,
                      child: SizedBox(
                        key: const Key('reader_progress_bar'),
                        height: 2.5,
                        width: double.infinity,
                        child: Stack(
                          children: <Widget>[
                            Positioned.fill(
                              child: ColoredBox(color: colors.hairline),
                            ),
                            Positioned.fill(
                              child: TweenAnimationBuilder<double>(
                                duration: AnimConstants.progressDuration,
                                curve: AnimConstants.progressCurve,
                                tween: Tween<double>(
                                  end: metrics.progressRatio.clamp(0.0, 1.0),
                                ),
                                builder:
                                    (
                                      BuildContext context,
                                      double animatedRatio,
                                      Widget? child,
                                    ) {
                                      return Transform.scale(
                                        scaleX: animatedRatio,
                                        alignment: Alignment.centerLeft,
                                        child: child,
                                      );
                                    },
                                child: ColoredBox(color: progressColor),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HeaderActionPill extends StatelessWidget {
  const _HeaderActionPill({required this.backgroundColor, required this.child});

  final Color backgroundColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      borderRadius: const BorderRadius.all(Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
