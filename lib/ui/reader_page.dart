import 'localized_text.dart';
import 'room_motion.dart';
import 'reader_gestures.dart';
import '../data/reading_progress.dart';
import '../data/reading_journal.dart';
import '../data/chapter_links.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../data/comic.dart';
import '../data/dm5_source.dart';
import '../data/library.dart';
import '../data/source_hub.dart';
import '../data/offline_library.dart';
import 'app_shell.dart' show EmptyState, friendlyError;
import 'reader_surfaces.dart';
import 'reader_layout.dart';
import 'reader_preloader.dart';
import 'reader_page_map.dart';
import 'chapter_catalog.dart';
import 'content_handoff.dart';
import 'manxia_motion_kit.dart';
import 'materials.dart';
import 'ai_super_resolution.dart';
import 'reader_optics.dart';
import 'highlight_gallery_page.dart';
import 'manga_translate_overlay.dart';
import '../data/chapter_matching.dart';
import '../data/highlight_clips.dart';
import '../data/manga_translator.dart';
import '../data/reading_profiles.dart';
import 'reading_profiles_page.dart';
import 'source_search_page.dart';
import '../data/script_source.dart';

enum _ChapterEndAction { mark, next, catalog, readQueued, postpone }

/// Keeps the touch target and native Slider semantics while drawing only the
/// small lens. Dragging grows it around the same center as the seek position.
class _ReaderSliderThumb extends SliderComponentShape {
  const _ReaderSliderThumb({required this.reduced});
  final bool reduced;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(24, 18);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final contact = reduced ? 0.0 : activationAnimation.value;
    final bounds = Rect.fromCenter(
      center: center,
      width: 22 + 10 * contact,
      height: 15 + 5 * contact,
    );
    final lens = RRect.fromRectAndRadius(bounds, const Radius.circular(11));
    final tint = sliderTheme.activeTrackColor ?? Colors.black;
    final color = sliderTheme.thumbColor ?? Colors.white;
    if (contact > .05) {
      context.canvas.drawRRect(
        lens.inflate(3 * contact),
        Paint()
          ..color = tint.withValues(alpha: .16 * contact)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    context.canvas
      ..drawShadow(Path()..addRRect(lens), Colors.black38, 2, false)
      ..drawRRect(lens, Paint()..color = color)
      ..drawRRect(
        lens,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = tint.withValues(alpha: .48 + .32 * contact)
          ..strokeWidth = 1.15,
      );
  }
}

class ReaderPage extends StatefulWidget {
  const ReaderPage({
    super.key,
    required this.comic,
    required this.chapter,
    required this.library,
    required this.source,
    required this.web,
    this.chapters = const [],
    this.initialPage,
    this.initialPosition = 0,
  });
  final Comic comic;
  final Chapter chapter;
  final Library library;
  final Dm5Source source;
  final bool web;
  final List<Chapter> chapters;
  final int? initialPage;
  final double initialPosition;
  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const device = MethodChannel('io.manxia/device');
  late Chapter chapter = widget.chapter;
  late List<Chapter> chapters = widget.chapters;
  late Map<String, dynamic> options = widget.library.readerOptions(
    widget.comic,
  );
  final idleCommand = ReaderControl();
  ReadingProfileSelection? profilePreview;
  Map<String, dynamic>? profileBefore;
  bool applyingProfile = false;
  bool controlsBeforeProfile = true;
  ReaderControl get command => scene?.control ?? idleCommand;
  _ChapterScene? scene, incoming, outgoing;
  final ownedScenes = <_ChapterScene>{};
  Chapter? pendingChapter;
  String? chapterError;
  bool chapterImagesChanged = false;
  int? pendingPage;
  double pendingFraction = 0;
  late final transition =
      AnimationController(vsync: this, duration: RoomMotion.feedback, value: 1)
        ..addListener(markPainted)
        ..addStatusListener(finishTransition);
  _ChapterScene? paintScheduled;
  int page = 0, total = 0, request = 0;
  int? scrubPage;
  bool scrubbing = false;
  ({Chapter chapter, int page, double position})? returnPoint;
  String? returningChapter;
  bool pageMapOpen = false;
  int seekGeneration = 0;
  bool seeking = false;
  VoidCallback? releaseSeekPriority;
  void cancelSeek() {
    seekGeneration++;
    seeking = false;
    releaseSeekPriority?.call();
    releaseSeekPriority = null;
  }

  double fraction = 0;
  bool controls = true, first = true;
  Offset doubleTapPoint = Offset.zero;
  bool foreground = true;
  String? warmPath;
  List<String>? warmUrls;
  Future<List<String>>? warmPages;
  int warmGeneration = 0;
  bool get bottomTools => options['toolbarDock'] == 'bottom';
  VoidCallback? releaseDownloadPriority;
  Timer? saveTimer;
  Timer? chromeTimer;
  Timer? islandTimer;
  ManxiaIslandNotice? islandNotice;
  bool translating = false;
  bool showTranslation = false;
  MangaTranslationResult? currentTranslation;
  TranslatedBubble? inspectedBubble;
  int translateGeneration = 0;
  ChapterBatchCancelToken? batchTranslateCancel;
  ChapterBatchProgress? batchTranslateProgress;
  String? preGuidedMode;
  bool loupeEnabled = false;
  bool superResBypass = false;

  bool get doublePageShift => options['doublePageShift'] != false;
  bool get bookGutter => options['bookGutter'] != false;

  bool get guidedView => options['guidedView'] == true && mode != 'strip';

  ReaderVisualFilter get visualFilter => ReaderVisualFilter.fromId(
    options['visualFilter'] ??
        widget.library.option<String>('visualFilter', 'original'),
  );

  SuperResMode get superResMode => SuperResMode.fromId(
    options['superResMode'] ??
        widget.library.option<String>('superResMode', 'anime4k'),
  );

  double get superResStrength =>
      ((options['superResStrength'] as num?) ??
              widget.library.option<double>('superResStrength', 0.80))
          .toDouble()
          .clamp(0.2, 1.0);

  MangaTranslatorConfig get translatorConfig =>
      MangaTranslatorConfig.fromOptions(widget.library.options);

  String? get activePageUrl =>
      urls.isNotEmpty && page >= 0 && page < urls.length ? urls[page] : null;

  void _prefetchNextPageTranslation() {
    final cfg = translatorConfig;
    if (!cfg.configured || !cfg.autoTranslate) return;
    final nextIdx = page + 1;
    if (nextIdx >= 0 && nextIdx < urls.length) {
      unawaited(
        MangaTranslatorService.instance.prefetchPage(
          url: urls[nextIdx],
          web: widget.web,
          config: cfg,
          seriesKey: widget.comic.path,
        ),
      );
    }
  }

  void _syncPageTranslation({bool triggerAuto = false}) {
    inspectedBubble = null;
    final url = activePageUrl;
    if (url == null) {
      currentTranslation = null;
      return;
    }
    final cfg = translatorConfig;
    final cached = MangaTranslatorService.instance.cached(url, cfg.targetLang);
    if (cached != null) {
      currentTranslation = cached;
      if (cfg.autoTranslate) showTranslation = true;
      _prefetchNextPageTranslation();
      return;
    }
    currentTranslation = null;
    if (triggerAuto && cfg.autoTranslate && cfg.configured && !translating) {
      unawaited(translateCurrentPage(silentIfUnconfigured: true));
    }
  }

  Future<void> captureHighlight() async {
    final url = activePageUrl;
    if (url == null) return;
    chromeTimer?.cancel();
    final png = await command.captureActivePagePng?.call();
    if (!mounted) return;
    final input = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      animationStyle: RoomMotion.sheet(context),
      builder: (c) => readerContent(
        AlertDialog(
          title: const LocalizedText('定格这一幕'),
          content: TextField(
            controller: input,
            decoration: InputDecoration(
              hintText: translate(
                '{chapter} · 第 {page} 页，写一句短评（可选）',
                Localizations.localeOf(context),
                arguments: {'chapter': chapter.title, 'page': page + 1},
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const LocalizedText('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, input.text),
              child: const LocalizedText('收入高光画廊'),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(seconds: 1), input.dispose);
    if (!mounted) return;
    armChromeTimer();
    if (note == null) return;
    await HighlightClipStore.shared.saveClip(
      widget.library,
      comic: widget.comic,
      chapter: chapter,
      page: page,
      imageUrl: url,
      pngBytes: png,
      note: note,
    );
    if (!mounted) return;
    showIsland(
      ManxiaIslandNotice(
        icon: Icons.photo_filter_rounded,
        title: '已收入高光定格画廊',
        subtitle: '${chapter.title} · 第 ${page + 1} 页',
        actionLabel: '查看画廊',
        onAction: () {
          setState(() => islandNotice = null);
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => HighlightGalleryPage(
                library: widget.library,
                source: widget.source,
                web: widget.web,
              ),
            ),
          );
        },
      ),
      duration: const Duration(seconds: 4),
    );
  }

  Future<void> switchSourceForChapter() async {
    final source = widget.source;
    if (source is! SourceHub) {
      showIsland(
        const ManxiaIslandNotice(
          icon: Icons.swap_horiz_rounded,
          title: '当前为单源或本地漫画',
        ),
      );
      return;
    }
    chromeTimer?.cancel();
    final editions = widget.library
        .editionsOf(widget.comic)
        .where((e) => e.path != widget.comic.path)
        .toList();
    if (editions.isEmpty) {
      await showSourceRecovery(
        context,
        comic: widget.comic,
        library: widget.library,
        source: source,
        web: widget.web,
      );
      if (mounted) armChromeTimer();
      return;
    }
    final chosen = await showReaderSheet<Comic>(
      (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const LocalizedText(
                '无感换源看本话',
                style: TextStyle(
                  fontFamily: 'ArchiveSerif',
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              LocalizedText(
                '自动匹配「${chapter.title}」并保持当前阅读进度。',
                style: TextStyle(
                  fontSize: 12,
                  color: readerTheme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              for (final alt in editions)
                ListTile(
                  leading: const Icon(Icons.swap_horiz_rounded),
                  title: Text(alt.title),
                  subtitle: Text(
                    source.sourceNames[alt.sourceId] ?? alt.sourceId,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.pop(c, alt),
                ),
              ListTile(
                leading: const Icon(Icons.travel_explore_rounded),
                title: const LocalizedText('搜索关联更多备用源'),
                onTap: () {
                  Navigator.pop(c);
                  showSourceRecovery(
                    context,
                    comic: widget.comic,
                    library: widget.library,
                    source: source,
                    web: widget.web,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    armChromeTimer();
    if (chosen == null) return;
    showIsland(
      const ManxiaIslandNotice(
        icon: Icons.swap_horiz_rounded,
        title: '正在匹配备用源同话章节…',
      ),
      duration: const Duration(seconds: 10),
    );
    try {
      final detail = await source.detail(chosen);
      if (!mounted) return;
      final ordered = detail.chapters.reversed.toList();
      final matches = matchChapters(chapter, ordered);
      final targetChapter = matches.isNotEmpty && matches.first.score >= 60
          ? matches.first.chapter
          : ordered.firstOrNull;
      if (targetChapter == null) {
        throw const FormatException('备用源暂无可用章节');
      }
      final ratio = total > 1 ? page / (total - 1) : 0.0;
      await Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(
          builder: (_) => ReaderPage(
            comic: detail.comic,
            chapter: targetChapter,
            chapters: ordered,
            library: widget.library,
            source: source,
            web: widget.web,
            initialPage: (ratio * 10).round().clamp(0, 999),
            initialPosition: fraction,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        showIsland(
          ManxiaIslandNotice(
            icon: Icons.error_outline_rounded,
            title: '换源失败',
            subtitle: '$e',
          ),
        );
      }
    }
  }

  Future<void> openGlossarySheet({
    String initialSource = '',
    String initialTarget = '',
  }) async {
    chromeTimer?.cancel();
    await showReaderSheet<void>(
      (c) => MangaGlossarySheet(
        seriesKey: widget.comic.path,
        seriesTitle: widget.comic.title,
        initialSource: initialSource,
        initialTarget: initialTarget,
      ),
    );
    if (mounted) {
      setState(() {});
      armChromeTimer();
    }
  }

  Future<void> startBatchTranslateChapter() async {
    final cfg = translatorConfig;
    if (!cfg.configured) {
      await openTranslatorConfig(translateAfter: false);
      return;
    }
    if (urls.isEmpty) return;
    batchTranslateCancel?.cancel();
    final token = ChapterBatchCancelToken();
    batchTranslateCancel = token;
    final snapshotUrls = List<String>.from(urls);
    setState(() {
      showTranslation = true;
      batchTranslateProgress = ChapterBatchProgress(
        done: 0,
        total: snapshotUrls.length,
        cached: 0,
        failed: 0,
      );
    });
    showIsland(
      ManxiaIslandNotice(
        icon: Icons.auto_awesome_rounded,
        title: '正在整话后台预译（0/${snapshotUrls.length} 页）',
        actionLabel: '取消',
        onAction: () {
          token.cancel();
          setState(() {
            batchTranslateProgress = null;
            islandNotice = null;
          });
        },
      ),
      duration: const Duration(minutes: 5),
    );

    final finalProg = await MangaTranslatorService.instance
        .translateChapterBatch(
          urls: snapshotUrls,
          web: widget.web,
          config: cfg,
          seriesKey: widget.comic.path,
          cancelToken: token,
          onProgress: (p) {
            if (!mounted || !identical(batchTranslateCancel, token)) return;
            setState(() {
              batchTranslateProgress = p;
              final active = activePageUrl;
              if (active != null) {
                final fresh = MangaTranslatorService.instance.cached(
                  active,
                  cfg.targetLang,
                );
                if (fresh != null) currentTranslation = fresh;
              }
            });
            if (!p.cancelled && p.done < p.total) {
              showIsland(
                ManxiaIslandNotice(
                  icon: Icons.auto_awesome_rounded,
                  title: '正在整话后台预译（${p.done}/${p.total} 页）',
                  subtitle: p.failed > 0 ? '${p.failed} 页失败，其余已缓存' : '可边翻页边看，译好自动贴合',
                  actionLabel: '取消',
                  onAction: () {
                    token.cancel();
                    setState(() {
                      batchTranslateProgress = null;
                      islandNotice = null;
                    });
                  },
                ),
                duration: const Duration(minutes: 5),
              );
            }
          },
        );

    if (!mounted || !identical(batchTranslateCancel, token)) return;
    setState(() {
      batchTranslateProgress = null;
      batchTranslateCancel = null;
      _syncPageTranslation(triggerAuto: false);
    });
    showIsland(
      ManxiaIslandNotice(
        icon: finalProg.cancelled
            ? Icons.stop_circle_outlined
            : Icons.check_circle_rounded,
        title: finalProg.cancelled
            ? '已停止整话预译（已完成 ${finalProg.done}/${finalProg.total} 页）'
            : '整话预译完成（${finalProg.done - finalProg.failed}/${finalProg.total} 页已缓存）',
        subtitle: finalProg.failed > 0 ? '${finalProg.failed} 页接口失败，翻到该页可重试' : null,
      ),
      duration: const Duration(seconds: 4),
    );
  }

  Future<void> editInspectedBubble(TranslatedBubble bubble) async {
    final url = activePageUrl;
    if (url == null) return;
    chromeTimer?.cancel();
    final ctrl = TextEditingController(text: bubble.translated);
    final edited = await showDialog<String>(
      context: context,
      animationStyle: RoomMotion.sheet(context),
      builder: (c) => readerContent(
        AlertDialog(
          title: const LocalizedText('微调此气泡译文'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (bubble.original.isNotEmpty) ...[
                Text(
                  bubble.original,
                  style: TextStyle(
                    fontSize: 12,
                    color: readerTheme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              TextField(
                controller: ctrl,
                maxLines: 4,
                minLines: 1,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '修正译文（立即写入本地缓存）',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const LocalizedText('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, ctrl.text),
              child: const LocalizedText('保存修正'),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(seconds: 1), ctrl.dispose);
    if (!mounted) return;
    armChromeTimer();
    if (edited == null || edited.trim().isEmpty) return;
    final updated = await MangaTranslatorService.instance
        .updateBubbleTranslation(
          url: url,
          targetLang: translatorConfig.targetLang,
          target: bubble,
          newTranslated: edited,
        );
    if (!mounted || updated == null) return;
    setState(() {
      currentTranslation = updated;
      inspectedBubble = bubble.copyWith(translated: edited.trim());
    });
  }

  Future<void> openTranslatorConfig({bool translateAfter = false}) async {
    chromeTimer?.cancel();
    final glossaryCount = MangaTranslatorService.instance
        .glossaryForSeries(widget.comic.path)
        .length;
    final saved = await showReaderSheet<MangaTranslatorConfig>(
      (c) => MangaTranslatorConfigSheet(
        initial: translatorConfig,
        glossaryCount: glossaryCount,
        onOpenGlossary: () => openGlossarySheet(),
        onBatchTranslate: startBatchTranslateChapter,
        onSave: (next) => widget.library.setOption('translator', next.toJson()),
      ),
    );
    if (!mounted) return;
    armChromeTimer();
    if (saved != null && saved.configured && translateAfter) {
      await translateCurrentPage(forceRefresh: true);
    }
  }

  Future<void> translateCurrentPage({
    bool forceRefresh = false,
    bool silentIfUnconfigured = false,
  }) async {
    final url = activePageUrl;
    if (url == null) return;
    final cfg = translatorConfig;
    if (!cfg.configured) {
      if (!silentIfUnconfigured) {
        await openTranslatorConfig(translateAfter: true);
      }
      return;
    }
    if (!forceRefresh &&
        showTranslation &&
        currentTranslation?.url == url &&
        !translating) {
      setState(() => showTranslation = false);
      return;
    }
    final cached = MangaTranslatorService.instance.cached(url, cfg.targetLang);
    if (!forceRefresh && cached != null) {
      setState(() {
        currentTranslation = cached;
        showTranslation = true;
      });
      return;
    }
    final gen = ++translateGeneration;
    setState(() => translating = true);
    showIsland(
      const ManxiaIslandNotice(
        icon: Icons.translate_rounded,
        title: 'AI 正在识别漫画气泡并翻译…',
      ),
      duration: const Duration(seconds: 12),
    );
    try {
      final result = await MangaTranslatorService.instance.translatePage(
        url: url,
        web: widget.web,
        config: cfg,
        seriesKey: widget.comic.path,
        forceRefresh: forceRefresh,
      );
      if (!mounted || gen != translateGeneration) return;
      setState(() {
        translating = false;
        currentTranslation = result;
        showTranslation = true;
      });
      _prefetchNextPageTranslation();
      showIsland(
        ManxiaIslandNotice(
          icon: Icons.check_circle_rounded,
          title: result.bubbles.isEmpty
              ? '本页未检测到外语对白气泡'
              : '已翻译 ${result.bubbles.length} 处对话气泡',
          subtitle: result.bubbles.isEmpty ? null : '点气泡可看原文，点「译」可随时隐藏',
        ),
      );
    } catch (e) {
      if (!mounted || gen != translateGeneration) return;
      setState(() => translating = false);
      showIsland(
        ManxiaIslandNotice(
          icon: Icons.error_outline_rounded,
          title: '翻译失败',
          subtitle: '$e',
          actionLabel: '配置',
          onAction: () => openTranslatorConfig(translateAfter: true),
        ),
        duration: const Duration(seconds: 5),
      );
    }
  }

  void openSuperResPicker() {
    chromeTimer?.cancel();
    showReaderSheet<void>(
      (c) => StatefulBuilder(
        builder: (c, update) {
          final currentMode = superResMode;
          final strength = superResStrength;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.auto_fix_high_rounded,
                        color: readerTheme.colorScheme.primary,
                        size: 21,
                      ),
                      const SizedBox(width: 8),
                      const LocalizedText(
                        'AI 超分超清画质',
                        style: TextStyle(
                          fontFamily: 'ArchiveSerif',
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      if (currentMode != SuperResMode.off)
                        Listener(
                          onPointerDown: (_) {
                            HapticFeedback.selectionClick();
                            setState(() => superResBypass = true);
                            update(() {});
                          },
                          onPointerUp: (_) {
                            setState(() => superResBypass = false);
                            update(() {});
                          },
                          onPointerCancel: (_) {
                            setState(() => superResBypass = false);
                            update(() {});
                          },
                          child: AnimatedContainer(
                            duration: RoomMotion.press,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: superResBypass
                                  ? readerTheme.colorScheme.primary
                                  : readerTheme.colorScheme.onSurface
                                        .withValues(alpha: .08),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: LocalizedText(
                              superResBypass ? '原画对比中' : '按住对比原画',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: superResBypass
                                    ? Colors.white
                                    : readerTheme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LocalizedText(
                    '120Hz GPU 着色器实时边缘重建，立刻拯救低清糊图与泛灰扫描版。',
                    style: TextStyle(
                      fontSize: 12,
                      color: readerTheme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final m in SuperResMode.values)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      selected: currentMode == m,
                      leading: Icon(
                        currentMode == m
                            ? Icons.check_circle_rounded
                            : Icons.auto_fix_high_outlined,
                      ),
                      title: LocalizedText(
                        m.label,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: LocalizedText(
                        m.description,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => options['superResMode'] = m.id);
                        widget.library.setReaderOption(
                          widget.comic,
                          'superResMode',
                          m.id,
                        );
                        widget.library.setOption('superResMode', m.id);
                        update(() {});
                      },
                    ),
                  if (currentMode != SuperResMode.off) ...[
                    const SizedBox(height: 6),
                    ManxiaRotaryDial(
                      label: '超分锐化强度',
                      value: strength,
                      min: .25,
                      max: 1.0,
                      formatValue: (v) => '${(v * 100).round()}%',
                      onChanged: (v) {
                        setState(() => options['superResStrength'] = v);
                        widget.library.setReaderOption(
                          widget.comic,
                          'superResStrength',
                          v,
                        );
                        widget.library.setOption('superResStrength', v);
                        update(() {});
                      },
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      if (superResBypass && mounted) setState(() => superResBypass = false);
      if (mounted) armChromeTimer();
    });
  }

  void openVisualFilterPicker() {
    chromeTimer?.cancel();
    showReaderSheet<void>(
      (c) => StatefulBuilder(
        builder: (c, update) {
          final current = visualFilter;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 6, 22, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.palette_outlined,
                        color: readerTheme.colorScheme.primary,
                        size: 21,
                      ),
                      const SizedBox(width: 8),
                      const LocalizedText(
                        '漫画纸感与光学滤镜',
                        style: TextStyle(
                          fontFamily: 'ArchiveSerif',
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LocalizedText(
                    '单通道 GPU 实时调色，兼顾实体单行本纸感与深夜关灯护眼体验。',
                    style: TextStyle(
                      fontSize: 12,
                      color: readerTheme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final f in ReaderVisualFilter.values)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      selected: current == f,
                      leading: Icon(
                        current == f ? Icons.check_circle_rounded : f.icon,
                      ),
                      title: LocalizedText(
                        f.label,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: LocalizedText(
                        f.description,
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => options['visualFilter'] = f.id);
                        widget.library.setReaderOption(
                          widget.comic,
                          'visualFilter',
                          f.id,
                        );
                        widget.library.setOption('visualFilter', f.id);
                        update(() {});
                      },
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      if (mounted) armChromeTimer();
    });
  }
  void showIsland(
    ManxiaIslandNotice notice, {
    Duration duration = const Duration(seconds: 3),
  }) {
    islandTimer?.cancel();
    if (!mounted) return;
    setState(() => islandNotice = notice);
    islandTimer = Timer(duration, () {
      if (mounted) setState(() => islandNotice = null);
    });
  }
  final readingWatch = Stopwatch()..start();
  Timer? readingTimer;
  int readingTicks = 0;
  bool readingDirty = false;
  late final readingClock = ReadingClock(
    elapsed: () => readingWatch.elapsedMilliseconds,
    now: DateTime.now,
    onSlice: (r, milliseconds, at, seen) {
      readingDirty =
          widget.library.journal.add(
            r,
            milliseconds,
            at,
            seen: seen,
            visiblePages: paired && r.page > 0 ? 2 : 1,
          ) ||
          readingDirty;
    },
  );
  void noteReading({
    bool interaction = false,
    bool flush = false,
    bool? active,
  }) {
    final decoded =
        scene?.presented == true &&
        urls.isNotEmpty &&
        firstVisiblePage < urls.length &&
        command.decodedUrls.contains(urls[firstVisiblePage]) &&
        command.decodedUrls.contains(urls[lastVisiblePage]);
    final value = decoded
        ? ReadingRecord(
            comic: widget.comic,
            chapterPath: chapter.path,
            chapterTitle: chapter.title,
            page: firstVisiblePage,
            total: total,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
            position: fraction,
          )
        : null;
    readingClock.update(
      value,
      active:
          decoded &&
          (active ??
              (foreground && (ModalRoute.of(context)?.isCurrent ?? true))) &&
          profilePreview == null,
      interaction: interaction,
    );
    if (flush && readingDirty) {
      readingDirty = false;
      unawaited(widget.library.persistFeatures(notify: false));
    }
  }

  void armChromeTimer() {
    chromeTimer?.cancel();
    final seconds =
        (options['chromeTimeout'] as num?)?.toInt() ??
        widget.library.option<int>('chromeTimeout', 0);
    if (seconds <= 0 || !controls) return;
    chromeTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted) return;
      if (total == 0) {
        armChromeTimer();
        return;
      }
      if (ModalRoute.of(context)?.isCurrent == true) {
        setState(() => controls = false);
      }
    });
  }

  void toggleChrome() {
    if (profilePreview != null) return;
    noteReading(interaction: true);
    setState(() => controls = !controls);
    armChromeTimer();
  }

  List<String> urls = [];
  String get mode => options['mode'] as String;
  bool get rtl => options['rtl'] == true;
  double viewportWidth = 0;
  bool get paired =>
      options['doublePage'] == true && viewportWidth >= 900 && mode == 'page';
  int get firstVisiblePage =>
      paired && page > 0 ? 1 + ((page - 1) ~/ 2) * 2 : page;
  int get lastVisiblePage => total <= 0
      ? 0
      : paired && page > 0
      ? (firstVisiblePage + 1).clamp(0, total - 1)
      : page;
  String get pageLabel => total <= 0
      ? '加载中'
      : lastVisiblePage > firstVisiblePage
      ? '${firstVisiblePage + 1}–${lastVisiblePage + 1} / $total'
      : '${page + 1} / $total';
  @override
  void initState() {
    super.initState();
    MangaTranslatorService.instance.attachPrefs(widget.library.prefs);
    WidgetsBinding.instance.addObserver(this);
    readingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) noteReading(flush: ++readingTicks % 3 == 0);
    });
    if (!['auto', 'left', 'right'].contains(options['hand'])) {
      options['hand'] = 'auto';
    }
    for (final key in ['leftTapWidth', 'rightTapWidth']) {
      options[key] = tapAreaWidth(options, key);
    }
    if (chapters.isNotEmpty &&
        widget.library.chapterCount(widget.comic) == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.library.rememberChapters(widget.comic, chapters);
      });
    }
    load();
    if (chapters.isEmpty) {
      widget.source
          .detail(widget.comic)
          .then((detail) {
            if (!mounted) return;
            widget.library.rememberChapters(widget.comic, detail.chapters);
            final group = detail.chapters
                .where((c) => c.path == chapter.path)
                .firstOrNull
                ?.group;
            setState(
              () => chapters = detail.chapters
                  .where((c) => group == null || c.group == group)
                  .toList()
                  .reversed
                  .toList(),
            );
            if (scene?.presented == true) prepareOffline();
          })
          .catchError((Object _) {});
    }
    if (options['keepAwake'] == true) {
      WakelockPlus.enable().catchError((Object _) {});
    }
    native('volumeKeys', options['volumeKeys'] == true);
    armChromeTimer();
    device.setMethodCallHandler((call) async {
      if (call.method == 'volume') turn((call.arguments as int?) ?? 1);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    viewportWidth = MediaQuery.sizeOf(context).width;
    noteReading(flush: true);
    if (MediaQuery.disableAnimationsOf(context) && transition.isAnimating) {
      transition.value = 1;
    }
  }

  Future<void> load([
    Chapter? selected,
    int? at,
    double? offset,
    bool fresh = false,
  ]) async {
    cancelSeek();
    scrubPage = null;
    scrubbing = false;
    final target = selected ?? pendingChapter ?? chapter;
    if (selected != null &&
        pendingChapter?.path == target.path &&
        chapterError == null) {
      return;
    }
    releaseDownloadPriority?.call();
    releaseDownloadPriority = OfflineLibrary.instance?.prioritizeReading();
    final release = releaseDownloadPriority;
    final generation = ++request;
    final restart = chapterImagesChanged && !fresh;
    if (fresh || restart) {
      warmGeneration++;
      warmPath = null;
      warmPages = null;
      warmUrls = null;
    }
    preloader.clear();
    final record = widget.library.record(widget.comic);
    final initial =
        first &&
        target.path == widget.chapter.path &&
        widget.initialPage != null;
    final wantedPage =
        (restart ? 0 : at) ??
        (selected == null && pendingChapter != null ? pendingPage : null) ??
        (initial
            ? widget.initialPage!
            : record?.chapterPath == target.path
            ? record!.page
            : 0);
    final wantedFraction =
        (restart ? 0.0 : offset) ??
        (selected == null && pendingChapter != null
            ? pendingFraction
            : initial
            ? widget.initialPosition
            : record?.chapterPath == target.path
            ? record!.position
            : 0);
    final obsolete = incoming;
    final previousUrls = scene?.activeChapter.path == target.path
        ? scene!.activeUrls
        : incoming?.urls;
    setState(() {
      incoming = null;
      pendingChapter = target;
      pendingPage = wantedPage;
      pendingFraction = wantedFraction;
      chapterError = null;
      chapterImagesChanged = false;
    });
    retire(obsolete);
    try {
      final list = fresh
          ? await refreshChapterLinks(
              widget.source,
              target.path,
              previousUrls ?? [],
              completed: previousUrls?.length ?? 0,
            )
          : restart
          ? await widget.source.networkPages(target.path)
          : await (warmPath == target.path && warmPages != null
                ? warmPages!
                : widget.source.pages(target.path));
      if (!mounted || generation != request) return;
      if (list.isEmpty) {
        release?.call();
        setState(() {
          chapterFailureTitle = '这一章暂无可读图片';
          chapterError = '这一章没有返回可读取的图片，请重新加载。';
        });
        return;
      }
      final prepared = _ChapterScene(
        target,
        List.unmodifiable(list),
        generation,
        wantedPage.clamp(0, list.length - 1),
        wantedFraction.clamp(0, 1),
      );
      prepared.refreshed = fresh || restart;
      ownedScenes.add(prepared);
      prepared.control.onDecoded = () {
        if (mounted && identical(scene, prepared)) noteReading();
      };
      setState(() => incoming = prepared);
    } catch (e) {
      release?.call();
      if (mounted && generation == request) {
        setState(() {
          chapterFailureTitle = e is SourceCopyrightException
              ? '当前书源没有版权'
              : e is ScriptSourceFailure && e.kind == ScriptFailureKind.empty
              ? '这一章暂无可读图片'
              : '这一章暂时无法打开';
          chapterError = friendlyError(e);
          chapterImagesChanged = e is ChapterImagesChanged;
        });
      }
    }
  }

  void retire(_ChapterScene? value) {
    if (value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ownedScenes.remove(value)) value.control.dispose();
    });
  }

  void cancelLoad() {
    returningChapter = null;
    releaseDownloadPriority?.call();
    releaseDownloadPriority = null;
    final obsolete = incoming;
    request++;
    setState(() {
      incoming = null;
      pendingChapter = null;
      pendingPage = null;
      chapterError = null;
      chapterImagesChanged = false;
    });
    retire(obsolete);
    preload();
  }

  void ready(_ChapterScene value) {
    if (!mounted ||
        !identical(incoming, value) ||
        value.request != request ||
        value.failed) {
      return;
    }
    releaseDownloadPriority?.call();
    releaseDownloadPriority = null;
    value.ready = true;
    // Finish the currently visible blend before handing off another frame.
    // A ready third request waits here; rapid retargeting cannot snap layers.
    if (outgoing == null || !transition.isAnimating) commit(value);
  }

  void failed(_ChapterScene value) {
    if (!mounted || !identical(incoming, value) || value.request != request) {
      return;
    }
    releaseDownloadPriority?.call();
    releaseDownloadPriority = null;
    value.failed = true;
    setState(() {
      chapterFailureTitle = '这一章暂时无法打开';
      chapterError = '这一章的首屏图片加载失败，可以重试。';
    });
  }

  void commit(_ChapterScene value) {
    if (!mounted || !identical(incoming, value) || value.request != request) {
      return;
    }
    noteReading();
    save();
    saveTimer?.cancel();
    final previous = scene;
    if (previous?.presented == true &&
        previous!.activeChapter.path != value.chapter.path) {
      value.previous = (
        chapter: previous.activeChapter,
        page: previous.page,
        position: previous.position,
      );
    }
    warmGeneration++;
    warmPath = null;
    warmPages = null;
    warmUrls = null;
    setState(() {
      outgoing = previous;
      scene = value;
      incoming = null;
      chapter = value.chapter;
      if (returningChapter == value.chapter.path) {
        returnPoint = null;
        returningChapter = null;
      }
      urls = value.urls;
      page = value.page;
      fraction = value.position;
      total = value.urls.length;
      first = false;
      pendingChapter = null;
      pendingPage = null;
      chapterError = null;
    });
    noteReading();
    if (MediaQuery.disableAnimationsOf(context) || !widget.library.motion) {
      transition.value = 1;
      finishTransition(AnimationStatus.completed);
      markPainted();
    } else {
      transition.forward(from: 0);
    }
  }

  void finishTransition(AnimationStatus status) {
    if (!mounted || status != AnimationStatus.completed) return;
    final obsolete = outgoing;
    if (obsolete != null) {
      setState(() => outgoing = null);
      retire(obsolete);
    }
    if (incoming?.ready == true && incoming?.failed == false) commit(incoming!);
  }

  void markPainted() {
    final value = scene;
    if (value == null ||
        value.presented ||
        identical(paintScheduled, value) ||
        transition.value <= 0) {
      return;
    }
    paintScheduled = value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(scene, value) || transition.value <= 0) return;
      setState(() {
        value.presented = true;
      });
      save();
      noteReading();
      preload();
      prepareOffline();
      final prior = value.previous;
      if (prior != null && options['showChapterSwitchToast'] == true) {
        showIsland(
          ManxiaIslandNotice(
            icon: Icons.auto_stories_rounded,
            title: translate(
              '已进入 {chapter}',
              Localizations.localeOf(context),
              arguments: {'chapter': value.chapter.title},
            ),
            actionLabel: '返回上一章',
            onAction: () {
              setState(() => islandNotice = null);
              changeChapter(
                prior.chapter,
                at: prior.page,
                offset: prior.position,
              );
            },
          ),
        );
      }
    });
  }

  ReadingRecord record() => ReadingRecord(
    comic: widget.comic,
    chapterPath: chapter.path,
    chapterTitle: chapter.title,
    page: page,
    total: total,
    position: fraction,
    updatedAt: DateTime.now().millisecondsSinceEpoch,
  );
  void save({bool checkpoint = false}) {
    if (total > 0 && scene?.presented == true) {
      widget.library.save(record(), checkpoint: checkpoint);
    }
  }

  void position(int value, double offset) {
    if (!mounted) return;
    noteReading();
    if (seeking && (value != page || (offset - fraction).abs() > .004)) {
      setState(cancelSeek);
    }
    if (value != page) forward = value > page;
    scene?.page = value;
    scene?.position = offset;
    fraction = offset;
    if (value != page) {
      setState(() {
        page = value;
        _syncPageTranslation(triggerAuto: true);
      });
    }
    noteReading();
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 350), save);
    preload();
  }

  bool forward = true;
  Future<void> prepareOffline() async {
    if (profilePreview != null) return;
    final offline = OfflineLibrary.instance;
    if (offline == null || widget.comic.sourceId == 'local') return;
    final configured = options['smartOfflineChapters'];
    final count =
        configured is num &&
            configured.isFinite &&
            [3, 5, 10].contains(configured)
        ? configured.toInt()
        : 0;
    final index = chapters.indexWhere((c) => c.path == chapter.path);
    if (index < 0) return;
    try {
      await offline.prepareNext(
        widget.comic,
        chapters.skip(index + 1).take(count),
      );
    } catch (_) {
      /* Optional preparation must not interrupt the current page. */
    }
  }

  late final preloader = ReaderPreloader((url, width) async {
    final provider = await pageProvider(url, widget.web, width);
    if (!mounted) return false;
    var success = true;
    await precacheImage(provider, context, onError: (_, _) => success = false);
    return success;
  });
  void preload() {
    if (mode == 'strip' && options['continuousStrip'] == true) {
      preloader.clear();
      return;
    }
    if (!foreground || total == 0 || pendingChapter != null) {
      preloader.clear();
      return;
    }
    final count = widget.library.option<int>('preload', 2).clamp(0, 5);
    final window = <String>[];
    for (var step = 1; mode != 'strip' && step <= count; step++) {
      final i = forward ? lastVisiblePage + step : firstVisiblePage - step;
      if (i >= 0 && i < urls.length) window.add(urls[i]);
    }
    if (count > 0 && warmUrls?.isNotEmpty == true) window.add(warmUrls!.first);
    preloader.replace(window, decodeWidth);
    if (count > 0 &&
        lastVisiblePage >= total - 3 &&
        widget.library.option<bool>('warmNextChapter', true)) {
      warmNext();
    }
  }

  Chapter? get nextChapter {
    final index = chapters.indexWhere((c) => c.path == chapter.path);
    return index >= 0 && index + 1 < chapters.length
        ? chapters[index + 1]
        : null;
  }

  Future<void> warmNext() async {
    final next = nextChapter;
    if (next == null || warmPath == next.path || !foreground) return;
    warmPath = next.path;
    final origin = chapter.path, token = ++warmGeneration;
    final future = widget.source.pages(next.path);
    warmPages = future;
    try {
      final list = await future;
      if (!mounted ||
          !foreground ||
          token != warmGeneration ||
          chapter.path != origin) {
        return;
      }
      warmUrls = list;
      preload();
    } catch (_) {
      if (mounted && token == warmGeneration) {
        warmPages = null;
        warmUrls = null;
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) {
      setState(() => foreground = state == AppLifecycleState.resumed);
    }
    noteReading(flush: true);
    if (!foreground) save(checkpoint: true);
    if (!foreground) {
      preloader.clear();
      warmGeneration++;
      warmPath = null;
      warmPages = null;
      warmUrls = null;
    } else {
      preload();
    }
  }

  int get decodeWidth =>
      switch (widget.library.option<String>('quality', 'high')) {
        'low' => 1000,
        'standard' => 1500,
        _ => 2200,
      };
  void keepReturnPoint() {
    if (scene?.presented != true) return;
    save(checkpoint: true);
    returnPoint ??= (chapter: chapter, page: page, position: fraction);
  }

  Future<bool> seek(
    int target, {
    double offset = 0,
    bool remember = true,
  }) async {
    if (total == 0 || scene?.presented != true || pendingChapter != null) {
      return false;
    }
    if (target == page && (offset - fraction).abs() < .002) return true;
    cancelSeek();
    final generation = seekGeneration;
    final origin = scene, originChapter = chapter.path, links = urls;
    final anchor = paired && target > 0 ? 1 + ((target - 1) ~/ 2) * 2 : target;
    final indexes = [
      anchor.clamp(0, total - 1),
      if (paired && anchor > 0 && anchor + 1 < total) anchor + 1,
    ];
    chromeTimer?.cancel();
    preloader.clear();
    final release = OfflineLibrary.instance?.prioritizeReading();
    releaseSeekPriority = release;
    setState(() => seeking = true);
    try {
      for (final index in indexes) {
        final provider = await pageProvider(
          links[index],
          widget.web,
          decodeWidth,
        );
        if (!mounted || generation != seekGeneration) return false;
        var success = true;
        await precacheImage(
          provider,
          context,
          onError: (_, _) => success = false,
        );
        if (!success) throw StateError('Page not ready');
      }
      if (!mounted ||
          generation != seekGeneration ||
          !identical(scene, origin) ||
          chapter.path != originChapter ||
          !identical(urls, links)) {
        return false;
      }
      if (remember) keepReturnPoint();
      setState(() => seeking = false);
      go(anchor, offset: offset);
      return true;
    } catch (_) {
      if (mounted && generation == seekGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: LocalizedText(
              '第 {page} 页暂时无法加载，已保留当前位置',
              arguments: {'page': target + 1},
            ),
            action: SnackBarAction(
              label: translate('重试', Localizations.localeOf(context)),
              onPressed: () => seek(target, offset: offset, remember: remember),
            ),
          ),
        );
      }
      return false;
    } finally {
      release?.call();
      if (mounted && generation == seekGeneration) {
        releaseSeekPriority = null;
        setState(() => seeking = false);
        armChromeTimer();
        preload();
      }
    }
  }

  Future<void> returnToReading() async {
    final point = returnPoint;
    if (point == null || pendingChapter != null) return;
    if (point.chapter.path == chapter.path) {
      final restored = await seek(
        point.page,
        offset: point.position,
        remember: false,
      );
      if (mounted && restored) setState(() => returnPoint = null);
      return;
    }
    returningChapter = point.chapter.path;
    await changeChapter(point.chapter, at: point.page, offset: point.position);
    if (mounted &&
        chapter.path == point.chapter.path &&
        pendingChapter == null) {
      setState(() {
        returnPoint = null;
        returningChapter = null;
      });
    }
  }

  Future<void> pageMap() async {
    final origin = scene;
    if (origin?.presented != true || pendingChapter != null || pageMapOpen) {
      return;
    }
    pageMapOpen = true;
    chromeTimer?.cancel();
    preloader.clear();
    ModalRoute<dynamic>? route;
    try {
      final selected = await showModalBottomSheet<int>(
        context: context,
        isScrollControlled: true,
        sheetAnimationStyle: RoomMotion.sheet(context),
        builder: (c) {
          route = ModalRoute.of(c);
          return ReaderPageMap(
            urls: List.unmodifiable(urls),
            web: widget.web,
            selected: page,
          );
        },
      );
      await route?.completed;
      if (!mounted || !identical(scene, origin)) return;
      if (selected != null) await seek(selected);
    } finally {
      pageMapOpen = false;
      if (mounted) {
        preload();
        armChromeTimer();
      }
    }
  }

  void go(int value, {double offset = 0}) {
    if (total == 0 || scene?.presented != true) return;
    command.go(value.clamp(0, total - 1), position: offset.clamp(0, 1));
  }

  void turn(int direction) {
    noteReading(interaction: true);
    if (seeking) setState(cancelSeek);
    if (guidedView && (command.onStepPanel?.call(direction) ?? false)) {
      return;
    }
    if (direction > 0 &&
        total > 0 &&
        lastVisiblePage >= total - 1 &&
        scene?.presented == true) {
      chapterEnd();
      return;
    }
    final target = command.target ?? firstVisiblePage;
    final anchor = paired && target > 0 ? 1 + ((target - 1) ~/ 2) * 2 : target;
    final step = paired && anchor > 0 ? 2 : 1;
    go(anchor + direction * step);
  }

  Future<void> changeChapter(
    Chapter value, {
    int? at,
    double offset = 0,
  }) async {
    save();
    if (scene != null && value.path == chapter.path) {
      if (pendingChapter != null) cancelLoad();
      if (at != null) go(at, offset: offset);
      return;
    }
    await load(value, at, offset);
  }

  bool endSheetOpen = false;
  Future<void> chapterEnd() async {
    if (endSheetOpen || scene?.presented != true) return;
    endSheetOpen = true;
    chromeTimer?.cancel();
    final finished = chapter, next = nextChapter;
    final queue = widget.library.readingQueue;
    final queueIndex = queue.indexOf(widget.comic);
    final queued = next == null ? queue.nextAfter(widget.comic) : null;
    ModalRoute<dynamic>? sheetRoute;
    try {
      final choice = await showReaderSheet<_ChapterEndAction>((c) {
        sheetRoute = ModalRoute.of(c);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LocalizedText(
                  '本章告一段落',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 10),
                Text(finished.title),
                const SizedBox(height: 20),
                FilledButton.icon(
                  icon: Icon(
                    next == null ? Icons.done_all : Icons.arrow_forward,
                  ),
                  label: LocalizedText(next == null ? '标记本章已读' : '读完并继续下一章'),
                  onPressed: () => Navigator.pop(c, _ChapterEndAction.mark),
                ),
                if (next != null)
                  TextButton(
                    onPressed: () => Navigator.pop(c, _ChapterEndAction.next),
                    child: const LocalizedText('仅继续下一章'),
                  ),
                if (next == null && (queued != null || queueIndex >= 0))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.playlist_play),
                    title: LocalizedText(
                      queued == null
                          ? '完成并移出待读'
                          : queueIndex >= 0
                          ? '完成并读下一本'
                          : '读下一本待读漫画',
                    ),
                    subtitle: queued == null ? null : Text(queued.title),
                    onTap: () => Navigator.pop(c, _ChapterEndAction.readQueued),
                  ),
                if (next == null &&
                    queueIndex >= 0 &&
                    queueIndex < queue.books.length - 1)
                  TextButton(
                    onPressed: () =>
                        Navigator.pop(c, _ChapterEndAction.postpone),
                    child: const LocalizedText('将本书移到队尾'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(c, _ChapterEndAction.catalog),
                  child: const LocalizedText('返回章节目录'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const LocalizedText('留在当前页'),
                ),
              ],
            ),
          ),
        );
      });
      await sheetRoute?.completed;
      if (!mounted || chapter.path != finished.path) return;
      switch (choice) {
        case _ChapterEndAction.mark:
          final wasRead = widget.library.chapterRead(
            widget.comic,
            finished.path,
          );
          await widget.library.setChapterRead(
            widget.comic,
            finished.path,
            true,
          );
          if (!mounted) return;
          if (next != null) {
            await changeChapter(next);
          } else {
            setState(() {});
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const LocalizedText('本章已标为已读'),
                action: SnackBarAction(
                  label: translate('撤销', Localizations.localeOf(context)),
                  onPressed: () => widget.library.setChapterRead(
                    widget.comic,
                    finished.path,
                    wasRead,
                  ),
                ),
              ),
            );
          }
        case _ChapterEndAction.next:
          if (next != null) await changeChapter(next);
        case _ChapterEndAction.catalog:
          catalog();
        case _ChapterEndAction.readQueued:
          await openNextQueued(finished, queued);
        case _ChapterEndAction.postpone:
          await widget.library.moveQueued(widget.comic, queue.books.length - 1);
        case null:
          break;
      }
    } finally {
      endSheetOpen = false;
      if (mounted) armChromeTimer();
    }
  }

  Future<void> openNextQueued(Chapter finished, Comic? queued) async {
    final library = widget.library;
    final route = ModalRoute.of(context);
    try {
      final record = queued == null ? null : library.record(queued);
      final detail = queued != null && record == null
          ? await widget.source.detail(queued)
          : null;
      final chapters = detail?.chapters ?? const <Chapter>[];
      final group = chapters.firstOrNull?.group;
      final ordered = chapters.reversed
          .where((entry) => entry.group == group)
          .toList();
      final target = record == null
          ? ordered.firstOrNull
          : Chapter(record.chapterPath, record.chapterTitle);
      if (queued != null && target == null) {
        throw SourceException('暂无章节');
      }
      if (!mounted ||
          route?.isCurrent != true ||
          chapter.path != finished.path) {
        return;
      }
      await library.setChapterRead(widget.comic, finished.path, true);
      await library.setQueued(widget.comic, false);
      if (!mounted ||
          route?.isCurrent != true ||
          target == null ||
          queued == null) {
        return;
      }
      save();
      unawaited(
        Navigator.of(context).pushReplacement<void, void>(
          MaterialPageRoute(
            builder: (_) => ReaderPage(
              comic: detail?.comic ?? record?.comic ?? queued,
              chapter: target,
              chapters: ordered,
              library: library,
              source: widget.source,
              web: widget.web,
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted || route?.isCurrent != true) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: LocalizedText(friendlyError(error))));
    }
  }

  Future<void> native(String method, dynamic args) async {
    try {
      await device.invokeMethod(method, args);
    } catch (_) {}
  }

  Widget surface(_ChapterScene value) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTapDown: options['doubleTapZoom'] == true
          ? (details) => doubleTapPoint = details.globalPosition
          : null,
      onDoubleTap: options['doubleTapZoom'] == true
          ? () {
              if (identical(scene, value) && value.presented) {
                value.control.onZoom?.call(doubleTapPoint);
              }
            }
          : null,
      onTapUp: (d) {
        if (!identical(scene, value) || !value.presented) return;
        final width = MediaQuery.sizeOf(context).width;
        final tapToTurn =
            options['tapZones'] == true &&
            value.control.transform.getMaxScaleOnAxis() <= 1.001;
        final action = tapToTurn && mode != 'strip'
            ? readerTap(d.localPosition.dx / width, options, rtl)
            : ReaderTap.controls;
        switch (action) {
          case ReaderTap.previous:
            turn(-1);
          case ReaderTap.next:
            turn(1);
          case ReaderTap.controls:
            toggleChrome();
        }
      },
      child: ReaderLayout(
        key: ObjectKey(value),
        urls: value.activeUrls,
        source: widget.source,
        chapter: value.activeChapter,
        catalog: chapters,
        continuous: options['continuousStrip'] == true,
        active: value.presented && foreground,
        warm: widget.library.option<int>('preload', 2) > 0,
        onChapter: (current, links) {
          if (!identical(scene, value) || !value.presented) return;
          if (chapter.path == current.path && identical(urls, links)) return;
          final changed = chapter.path != current.path;
          setState(() {
            value.streamChapter = current;
            value.streamUrls = links;
            chapter = current;
            urls = links;
            total = links.length;
          });
          if (changed) prepareOffline();
        },
        onStreamError: (error) {
          if (!identical(incoming, value)) return;
          setState(() {
            chapterFailureTitle = error is SourceCopyrightException
                ? '当前书源没有版权'
                : '这一章暂时无法打开';
            chapterError = friendlyError(error);
            chapterImagesChanged = error is ChapterImagesChanged;
          });
        },
        onRestart: (chapter) => load(chapter, 0, 0),
        web: widget.web,
        mode: mode,
        rtl: rtl,
        paired: paired,
        coverShift: doublePageShift,
        bookGutter: bookGutter,
        startPage: value.page,
        position: value.position,
        control: value.control,
        onPosition: (p, f) {
          if (identical(scene, value) && value.presented) position(p, f);
        },
        onReady: () => ready(value),
        onLoadError: () => failed(value),
        onImageError: (index, error) {
          value.failurePage = index;
          if (error is NetworkImageLoadException &&
              expiredImageStatus(error.statusCode)) {
            retryImage(value, index, automatic: true);
          }
        },
        onRetryPage: (index) => retryImage(value, index),
        speed: identical(scene, value) && value.presented && foreground
            ? (options['autoScroll'] as num).toDouble()
            : 0,
        paper: options['turn'] == 'paper',
        crop: (options['crop'] as num).toDouble(),
        autoCrop: options['autoCrop'] == true,
        guidedView: guidedView,
        decodeWidth: decodeWidth,
      ),
    );
  }

  Future<void> retryChapter() async {
    final value = incoming;
    final index = value?.failurePage ?? value?.page ?? 0;
    if (value != null &&
        value.failed &&
        index < value.urls.length &&
        value.urls[index].startsWith('offline:')) {
      await retryImage(value, index);
    } else {
      await load();
    }
  }

  final repairingPages = <String>{};
  Future<void> retryImage(
    _ChapterScene value,
    int index, {
    bool automatic = false,
  }) async {
    if (automatic &&
        pendingChapter != null &&
        pendingChapter!.path != value.chapter.path) {
      return;
    }
    if (!mounted ||
        (!identical(value, scene) && !identical(value, incoming)) ||
        (automatic && value.refreshed)) {
      return;
    }
    if (value.urls[index].startsWith('offline:')) {
      final key = '${value.request}/$index';
      if (!repairingPages.add(key)) return;
      try {
        await OfflineLibrary.instance!.repairPage(value.urls[index]);
        if (mounted &&
            (identical(value, scene) || identical(value, incoming))) {
          await load(value.activeChapter, value.page, value.position);
        }
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: LocalizedText(friendlyError(error))),
          );
        }
      } finally {
        repairingPages.remove(key);
      }
      return;
    }
    value.refreshed = true;
    await load(value.chapter, value.page, value.position, true);
  }

  Widget chapterSurfaces() {
    final current = scene, previous = outgoing, prepared = incoming;
    final currentBody = current == null ? null : surface(current);
    final previousBody = previous == null ? null : surface(previous);
    final preparedBody = prepared == null ? null : surface(prepared);
    Widget layer(
      _ChapterScene value,
      Widget body,
      double alpha, {
      bool active = false,
    }) => KeyedSubtree(
      key: ValueKey(value),
      child: IgnorePointer(
        ignoring: !active || !value.presented,
        child: ExcludeSemantics(
          excluding: !active || !value.presented,
          child: TickerMode(
            // A prepared strip needs its short restore scroll before onReady.
            enabled: !identical(value, previous),
            child: Opacity(opacity: alpha, child: body),
          ),
        ),
      ),
    );
    Widget? waiting;
    if (current == null || (previous == null && !current.presented)) {
      if (chapterError != null && current == null) {
        waiting = SingleChildScrollView(
          child: Column(
            children: [
              EmptyState(
                expression: 'puzzled',
                icon: Icons.cloud_off_outlined,
                title: chapterFailureTitle,
                message: chapterError!,
                action: retryChapter,
                actionLabel: '重新加载',
              ),
              if (canRecoverSource)
                OutlinedButton.icon(
                  onPressed: recoverSource,
                  icon: const Icon(Icons.travel_explore, size: 17),
                  label: const LocalizedText('换源查找'),
                ),
              TextButton(
                onPressed: openChapterOriginal,
                child: const LocalizedText('在原站打开'),
              ),
            ],
          ),
        );
      } else {
        waiting = const Center(
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      }
    }
    return AnimatedBuilder(
      animation: transition,
      builder: (_, _) {
        final t = RoomMotion.ease.transform(transition.value);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (waiting != null)
              Opacity(opacity: current == null ? 1 : 1 - t, child: waiting),
            if (previousBody != null) layer(previous!, previousBody, 1 - t),
            if (currentBody != null)
              layer(current!, currentBody, t, active: true),
            if (preparedBody != null) layer(prepared!, preparedBody, 0),
            TweenAnimationBuilder<double>(
              tween: Tween(
                begin: (options['warmth'] as num? ?? 0).toDouble(),
                end: (options['warmth'] as num? ?? 0).toDouble().clamp(0, 1),
              ),
              duration: RoomMotion.duration(context, RoomMotion.feedback),
              curve: RoomMotion.ease,
              builder: (_, value, _) => IgnorePointer(
                child: ColoredBox(
                  key: const ValueKey('reader-warmth'),
                  color: const Color(0xffffbb70).withValues(alpha: value * .24),
                ),
              ),
            ),
            if ((options['brightness'] as num) < 1)
              IgnorePointer(
                child: ColoredBox(
                  color: Colors.black.withValues(
                    alpha: 1 - (options['brightness'] as num).toDouble(),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Future<void> openChapterOriginal() async {
    final target = pendingChapter ?? chapter;
    try {
      final url = widget.source is SourceHub
          ? (widget.source as SourceHub).originalUrl(target.path)
          : Uri.parse('${Dm5Source.origin}${target.path}');
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: LocalizedText(friendlyError(e))));
      }
    }
  }

  String chapterFailureTitle = '这一章暂时无法打开';
  bool get canRecoverSource =>
      widget.source is SourceHub &&
      (widget.comic.sourceId != 'local' ||
          widget.library.editionsOf(widget.comic).length > 1);

  bool recoveringSource = false;
  Future<void> recoverSource() async {
    if (recoveringSource || !canRecoverSource) return;
    final target = pendingChapter ?? chapter;
    recoveringSource = true;
    try {
      final saved = target.path == chapter.path
          ? record()
          : ReadingRecord(
              comic: widget.comic,
              chapterPath: target.path,
              chapterTitle: target.title,
              page: 0,
              total: 0,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            );
      final source = widget.source as SourceHub;
      if (widget.library.editionsOf(widget.comic).length > 1) {
        await showLinkedSources(
          context,
          comic: widget.comic,
          library: widget.library,
          source: source,
          web: widget.web,
          resumeFrom: saved,
        );
      } else {
        await showSourceRecovery(
          context,
          comic: widget.comic,
          library: widget.library,
          source: source,
          web: widget.web,
          resumeFrom: saved,
        );
      }
    } finally {
      recoveringSource = false;
    }
  }

  Widget chapterStatus() => ContentHandoff(
    child: pendingChapter == null || scene == null
        ? const SizedBox.shrink(key: ValueKey('chapter-idle'))
        : Container(
            key: ValueKey((pendingChapter!.path, chapterError == null)),
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
            decoration: BoxDecoration(
              color: readerTheme.colorScheme.surfaceContainerHigh.withValues(
                alpha: .95,
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LocalizedText(
                  chapterError == null ? '正在打开 {chapter}' : '未能打开 {chapter}',
                  arguments: {'chapter': pendingChapter!.title},
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 7),
                if (chapterError == null) ...[
                  const LinearProgressIndicator(minHeight: 2),
                  const SizedBox(height: 7),
                  LocalizedText(
                    incoming == null ? '正在读取章节…' : '正在准备首屏图片…',
                    style: const TextStyle(fontSize: 11),
                  ),
                ] else
                  LocalizedText(
                    chapterError!,
                    style: const TextStyle(fontSize: 11),
                  ),
                Wrap(
                  spacing: 8,
                  children: [
                    if (chapterError != null)
                      TextButton(
                        onPressed: retryChapter,
                        child: LocalizedText(
                          chapterImagesChanged ? '从本章开头重新加载' : '重试',
                        ),
                      ),
                    if (chapterError != null &&
                        widget.comic.sourceId != 'local')
                      TextButton(
                        onPressed: openChapterOriginal,
                        child: const LocalizedText('在原站打开'),
                      ),
                    if (chapterError != null && canRecoverSource)
                      TextButton(
                        onPressed: recoverSource,
                        child: const LocalizedText('换源查找'),
                      ),
                    TextButton(
                      onPressed: cancelLoad,
                      child: const LocalizedText('继续当前章'),
                    ),
                  ],
                ),
              ],
            ),
          ),
  );

  @override
  void dispose() {
    noteReading(active: false, flush: true);
    readingTimer?.cancel();
    readingWatch.stop();
    cancelSeek();
    releaseDownloadPriority?.call();
    releaseDownloadPriority = null;
    WidgetsBinding.instance.removeObserver(this);
    warmGeneration++;
    preloader.dispose();
    chromeTimer?.cancel();
    islandTimer?.cancel();
    saveTimer?.cancel();
    batchTranslateCancel?.cancel();
    if (total > 0 && scene?.presented == true) {
      final value = record();
      final library = widget.library;
      scheduleMicrotask(() => library.save(value, checkpoint: true));
    }
    request++;
    transition.dispose();
    for (final value in ownedScenes.toList()) {
      retire(value);
    }
    idleCommand.dispose();
    device.setMethodCallHandler(null);
    native('volumeKeys', false);
    native('brightness', -1.0);
    WakelockPlus.disable().catchError((Object _) {});
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  ThemeData get readerTheme => Theme.of(context);

  Widget readerContent(Widget child) => Theme(
    data: readerTheme,
    child: DefaultTextStyle(
      style: readerTheme.textTheme.bodyMedium!,
      child: child,
    ),
  );

  Widget headerChrome(BuildContext context) => ReaderChrome(
    visible: controls,
    top: !bottomTools,
    child: MilkGlass(
      radius: 28,
      role: GlassRole.floating,
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      high: widget.library.option<String>('quality', 'high') == 'high',
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      child: Row(
        children: [
          IconButton(
            tooltip: translate('返回目录', Localizations.localeOf(context)),
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.chevron_left, size: 26),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.comic.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                ContentHandoff(
                  child: Text(
                    chapter.title,
                    key: ValueKey(chapter.path),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: readerTheme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: translate('章节与书签', Localizations.localeOf(context)),
            onPressed: catalog,
            icon: const Icon(Icons.format_list_bulleted, size: 20),
          ),
          IconButton(
            tooltip: translate('添加书签', Localizations.localeOf(context)),
            onPressed: total > 0 ? bookmark : null,
            icon: const Icon(Icons.bookmark_add_outlined, size: 20),
          ),
          if (bottomTools)
            IconButton(
              tooltip: translate('收起工具栏', Localizations.localeOf(context)),
              onPressed: toggleChrome,
              icon: const Icon(Icons.keyboard_arrow_down, size: 20),
            ),
          IconButton(
            tooltip: translate('阅读设置', Localizations.localeOf(context)),
            onPressed: settings,
            icon: const Icon(Icons.tune, size: 20),
          ),
        ],
      ),
    ),
  );
  Widget _quickToolPill({
    Key? key,
    required bool active,
    required Color activeColor,
    required IconData icon,
    required String label,
    bool loading = false,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
  }) => InkWell(
    key: key,
    onTap: onTap,
    onLongPress: onLongPress,
    borderRadius: BorderRadius.circular(14),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: active
            ? activeColor.withValues(alpha: .16)
            : readerTheme.colorScheme.onSurface.withValues(alpha: .06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (loading)
            SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: activeColor,
              ),
            )
          else
            Icon(
              icon,
              size: 15,
              color: active
                  ? activeColor
                  : readerTheme.colorScheme.onSurfaceVariant,
            ),
          const SizedBox(width: 5),
          LocalizedText(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: active ? activeColor : readerTheme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    ),
  );

  Widget footerChrome(BuildContext context) => ReaderChrome(
    visible: controls,
    top: false,
    child: MilkGlass(
      radius: 26,
      role: GlassRole.floating,
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      high: widget.library.option<String>('quality', 'high') == 'high',
      padding: const EdgeInsets.fromLTRB(9, 0, 9, 3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (seeking)
            const LinearProgressIndicator(
              key: ValueKey('reader-seek-loading'),
              minHeight: 1,
            ),
          if (scrubPage != null && scrubPage! < urls.length)
            Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 4),
              child: Container(
                key: const ValueKey('reader-scrub-preview'),
                padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                decoration: BoxDecoration(
                  color: readerTheme.colorScheme.surfaceContainerLowest
                      .withValues(alpha: .72),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: readerTheme.colorScheme.onSurface.withValues(
                      alpha: .12,
                    ),
                    width: .7,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .16),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 64,
                      height: 88,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: ReaderThumbnail(
                          url: urls[scrubPage!],
                          web: widget.web,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ManxiaOdometerText(
                          '${scrubPage! + 1} / $total',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: readerTheme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        ManxiaOdometerText(
                          '${(((scrubPage! + 1) / total) * 100).round()}%',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: readerTheme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (returnPoint != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const ValueKey('reader-return-point'),
                onPressed: pendingChapter == null ? returnToReading : null,
                icon: const Icon(Icons.undo, size: 16),
                label: const LocalizedText('返回刚才位置'),
              ),
            ),
          if (total > 1)
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: _ReaderSliderThumb(
                  reduced: MediaQuery.disableAnimationsOf(context),
                ),
                thumbColor: readerTheme.colorScheme.surfaceContainerLowest,
              ),
              child: Slider(
                value: (scrubPage ?? page).clamp(0, total - 1).toDouble(),
                max: (total - 1).toDouble(),
                divisions: total - 1,
                label: '${(scrubPage ?? page) + 1} / $total',
                onChangeStart: (v) {
                  chromeTimer?.cancel();
                  setState(() {
                    scrubbing = true;
                    scrubPage = v.round();
                  });
                },
                onChanged: (v) {
                  if (scrubbing) {
                    final next = v.round();
                    if (next != scrubPage) {
                      HapticFeedback.selectionClick();
                      setState(() => scrubPage = next);
                    }
                  } else {
                    // Keyboard and accessibility adjustments have no drag end.
                    seek(v.round());
                  }
                },
                onChangeEnd: (v) async {
                  setState(() {
                    scrubbing = false;
                    scrubPage = null;
                  });
                  await seek(v.round());
                  armChromeTimer();
                },
              ),
            ),
          if (total > 0 && lastVisiblePage >= total - 1)
            TextButton.icon(
              onPressed: chapterEnd,
              icon: const Icon(Icons.done_all, size: 17),
              label: const LocalizedText('本章读完'),
            ),
          if (total > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _quickToolPill(
                      key: const ValueKey('reader-super-res'),
                      active: superResMode != SuperResMode.off,
                      activeColor: readerTheme.colorScheme.primary,
                      icon: Icons.auto_fix_high_rounded,
                      label: superResMode == SuperResMode.off
                          ? 'AI 超清'
                          : superResMode.label,
                      onTap: openSuperResPicker,
                    ),
                    const SizedBox(width: 7),
                    _quickToolPill(
                      key: const ValueKey('reader-guided-view'),
                      active: guidedView,
                      activeColor: const Color(0xff7C5CFF),
                      icon: Icons.crop_free_rounded,
                      label: guidedView ? '分镜中' : '分镜聚焦',
                      onTap: () {
                        HapticFeedback.selectionClick();
                        final next = !(options['guidedView'] == true);
                        setState(() {
                          if (next) {
                            if (mode == 'strip') {
                              preGuidedMode = 'strip';
                              options['mode'] = 'page';
                            }
                            options['guidedView'] = true;
                            controls = false;
                            loupeEnabled = false;
                          } else {
                            options['guidedView'] = false;
                            if (preGuidedMode != null) {
                              options['mode'] = preGuidedMode;
                              preGuidedMode = null;
                            }
                          }
                        });
                        widget.library.setReaderOption(
                          widget.comic,
                          'guidedView',
                          next,
                        );
                        if (!next) {
                          command.onResetPanel?.call();
                        } else {
                          showIsland(
                            const ManxiaIslandNotice(
                              icon: Icons.crop_free_rounded,
                              title: '分镜聚焦 2.0 已开启',
                              subtitle: '轻点或左右滑切格 · 双击切全页预览',
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 7),
                    _quickToolPill(
                      key: const ValueKey('reader-visual-filter'),
                      active: visualFilter != ReaderVisualFilter.original,
                      activeColor: const Color(0xffB45309),
                      icon: visualFilter.icon,
                      label: visualFilter == ReaderVisualFilter.original
                          ? '纸感滤镜'
                          : visualFilter.label,
                      onTap: openVisualFilterPicker,
                    ),
                    const SizedBox(width: 7),
                    _quickToolPill(
                      key: const ValueKey('reader-loupe'),
                      active: loupeEnabled,
                      activeColor: const Color(0xff0F766E),
                      icon: Icons.search_rounded,
                      label: loupeEnabled ? '放大镜中' : '放大镜',
                      onTap: () {
                        HapticFeedback.selectionClick();
                        final next = !loupeEnabled;
                        setState(() {
                          loupeEnabled = next;
                          if (next) controls = false;
                        });
                        if (next) {
                          showIsland(
                            const ManxiaIslandNotice(
                              icon: Icons.search_rounded,
                              title: '2.4× 局部高清放大镜已开启',
                              subtitle: '按住画面拖动查看细节与小字，再点底栏关闭',
                            ),
                          );
                        }
                      },
                    ),
                    const SizedBox(width: 7),
                    _quickToolPill(
                      key: const ValueKey('reader-translate'),
                      active: showTranslation || translating,
                      activeColor: const Color(0xff2B7BF4),
                      icon: Icons.translate_rounded,
                      loading: translating,
                      label: translating
                          ? '翻译中…'
                          : showTranslation
                          ? '隐藏译文'
                          : '实时翻译',
                      onTap: translating ? null : translateCurrentPage,
                      onLongPress: () =>
                          openTranslatorConfig(translateAfter: true),
                    ),
                    const SizedBox(width: 7),
                    _quickToolPill(
                      key: const ValueKey('reader-highlight-clip'),
                      active: false,
                      activeColor: const Color(0xffD97706),
                      icon: Icons.photo_filter_rounded,
                      label: '定格',
                      onTap: captureHighlight,
                    ),
                    if (widget.source is SourceHub &&
                        widget.comic.sourceId != 'local') ...[
                      const SizedBox(width: 7),
                      _quickToolPill(
                        key: const ValueKey('reader-source-switch'),
                        active: false,
                        activeColor: const Color(0xff10B981),
                        icon: Icons.swap_horiz_rounded,
                        label: '换源',
                        onTap: switchSourceForChapter,
                      ),
                    ],
                    IconButton(
                      tooltip: translate('翻译设置', Localizations.localeOf(context)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          openTranslatorConfig(translateAfter: false),
                      icon: const Icon(Icons.settings_outlined, size: 17),
                    ),
                  ],
                ),
              ),
            ),
          Row(
            children: [
              IconButton(
                tooltip: translate('上一页', Localizations.localeOf(context)),
                onPressed: page > 0 ? () => turn(-1) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InkWell(
                      key: const ValueKey('reader-page-map'),
                      onTap: total > 0 ? pageMap : null,
                      borderRadius: BorderRadius.circular(18),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.grid_view_outlined, size: 14),
                            const SizedBox(width: 7),
                            Flexible(
                              child: total == 0
                                  ? const LocalizedText(
                                      '加载章节中',
                                      style: TextStyle(fontSize: 12),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  : ManxiaOdometerText(
                                      scrubPage != null
                                          ? '${scrubPage! + 1} / $total'
                                          : pageLabel,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (total > 0 &&
                  lastVisiblePage >= total - 1 &&
                  chapters.indexWhere((c) => c.path == chapter.path) <
                      chapters.length - 1 &&
                  chapters.any((c) => c.path == chapter.path))
                IconButton(
                  onPressed: () => changeChapter(
                    chapters[chapters.indexWhere(
                          (c) => c.path == chapter.path,
                        ) +
                        1],
                  ),
                  tooltip: translate('下一章', Localizations.localeOf(context)),
                  icon: const Icon(Icons.last_page),
                )
              else
                IconButton(
                  tooltip: translate('下一页', Localizations.localeOf(context)),
                  onPressed: lastVisiblePage < total - 1 ? () => turn(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
            ],
          ),
        ],
      ),
    ),
  );

  void cancelProfilePreview() {
    if (profileBefore == null || applyingProfile) return;
    setState(() {
      options = profileBefore!;
      profileBefore = null;
      profilePreview = null;
      controls = controlsBeforeProfile;
    });
    armChromeTimer();
  }

  Future<void> chooseReadingProfile() async {
    final selection = await showReaderSheet<ReadingProfileSelection>(
      (c) => SizedBox(
        height: MediaQuery.sizeOf(c).height * .72,
        child: ReadingProfilesPanel(
          library: widget.library,
          comic: widget.comic,
          current: Map.of(options),
          onPreview: (value) => Navigator.pop(c, value),
        ),
      ),
    );
    if (!mounted || selection == null) return;
    chromeTimer?.cancel();
    setState(() {
      profileBefore = Map.of(options);
      controlsBeforeProfile = controls;
      profilePreview = selection;
      options = widget.library.previewReadingProfile(
        widget.comic,
        selection.profile,
        asDefault: selection.asDefault,
      );
      controls = false;
    });
  }

  Future<void> applyProfilePreview() async {
    final selection = profilePreview;
    if (selection == null || applyingProfile) return;
    setState(() => applyingProfile = true);
    try {
      final change = await widget.library.applyReadingProfile(
        widget.comic,
        selection.profile,
        asDefault: selection.asDefault,
      );
      if (!mounted) return;
      setState(() {
        options = widget.library.readerOptions(widget.comic);
        profileBefore = null;
        profilePreview = null;
        applyingProfile = false;
        controls = true;
      });
      preload();
      armChromeTimer();
      showIsland(
        ManxiaIslandNotice(
          icon: Icons.auto_awesome_rounded,
          title: '阅读方案已应用',
          actionLabel: '撤销',
          onAction: () async {
            setState(() => islandNotice = null);
            final undone = await change.undo();
            if (mounted && undone) {
              setState(
                () => options = widget.library.readerOptions(widget.comic),
              );
              preload();
              armChromeTimer();
            }
          },
        ),
        duration: const Duration(seconds: 4),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => applyingProfile = false);
      cancelProfilePreview();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Widget profilePreviewRail(ReadingProfileSelection selection) => MilkGlass(
    key: ValueKey(selection.profile.id),
    radius: 18,
    high: widget.library.option<String>('quality', 'high') == 'high',
    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LocalizedText(
          '预览：{name}',
          arguments: {'name': readingProfileName(context, selection.profile)},
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(
              key: const ValueKey('reading-profile-cancel'),
              onPressed: applyingProfile ? null : cancelProfilePreview,
              child: const LocalizedText('取消预览'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey('reading-profile-apply'),
              onPressed: applyingProfile ? null : applyProfilePreview,
              child: const LocalizedText('应用方案'),
            ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: profilePreview == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) cancelProfilePreview();
      },
      child: Listener(
        onPointerDown: (_) => noteReading(interaction: true),
        onPointerSignal: (_) => noteReading(interaction: true),
        child: Theme(
          data: readerTheme,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            backgroundColor: switch (options['background']) {
              'theme' => Colors.transparent,
              'paper' => const Color(0xfff3f1e9),
              'sepia' => const Color(0xffdaceb9),
              _ => const Color(0xff111512),
            },
            body: SafeArea(
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                      turn(rtl ? -1 : 1),
                  const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                      turn(rtl ? 1 : -1),
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      Navigator.maybePop(context),
                  const SingleActivator(LogicalKeyboardKey.space): () =>
                      toggleChrome(),
                },
                child: Focus(
                  autofocus: true,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fill(
                        child: ReaderLoupeOverlay(
                          enabled: loupeEnabled,
                          child: ReaderVisualFilterBox(
                            filter: visualFilter,
                            child: SuperResScope(
                              mode: superResMode,
                              strength: superResStrength,
                              bypass: superResBypass,
                              child: PageTranslationScope(
                                visible: showTranslation,
                                displayMode: translatorConfig.displayMode,
                                results: MangaTranslatorService.instance
                                    .resultsForLanguage(
                                      translatorConfig.targetLang,
                                    ),
                                onInspect: (b) => setState(
                                  () => inspectedBubble =
                                      inspectedBubble == b ? null : b,
                                ),
                                child: chapterSurfaces(),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (guidedView)
                        Positioned.fill(
                          child: ValueListenableBuilder<Rect?>(
                            valueListenable: command.activePanelRect,
                            builder: (context, rect, _) =>
                                PanelSpotlightOverlay(
                                  viewportRect: rect,
                                  accentColor: readerTheme.colorScheme.primary,
                                ),
                          ),
                        ),
                      if (showTranslation &&
                          ((translatorConfig.displayMode == 'panel' &&
                                  currentTranslation != null &&
                                  currentTranslation!.url == activePageUrl) ||
                              inspectedBubble != null))
                        Positioned.fill(
                          child: MangaTranslationOverlay(
                            result:
                                currentTranslation ??
                                MangaTranslationResult(
                                  url: activePageUrl ?? '',
                                  targetLang: translatorConfig.targetLang,
                                  bubbles: [?inspectedBubble],
                                ),
                            displayMode: translatorConfig.displayMode,
                            inspectedBubble: inspectedBubble,
                            onClearInspected: () =>
                                setState(() => inspectedBubble = null),
                            onEditBubble: editInspectedBubble,
                            onAddToGlossary: (b) => openGlossarySheet(
                              initialSource: b.original,
                              initialTarget: b.translated,
                            ),
                            onToggleDisplayMode: () {
                              final cfg = translatorConfig;
                              final next = cfg.copyWith(
                                displayMode: cfg.displayMode == 'bubble'
                                    ? 'panel'
                                    : 'bubble',
                              );
                              widget.library.setOption(
                                'translator',
                                next.toJson(),
                              );
                              setState(() => inspectedBubble = null);
                            },
                            onClose: () => setState(() {
                              showTranslation = false;
                              inspectedBubble = null;
                            }),
                          ),
                        ),
                      if (guidedView)
                        Positioned(
                          left: 12,
                          bottom: 10,
                          child: ValueListenableBuilder<
                              ({int current, int total, bool detected})?>(
                            valueListenable: command.panelStatus,
                            builder: (context, status, _) {
                              if (controls) return const SizedBox.shrink();
                              return Container(
                                key: const ValueKey('reader-guided-bar'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: .72),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: .16),
                                    width: .7,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    InkWell(
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        turn(-1);
                                      },
                                      child: const Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 3,
                                        ),
                                        child: Icon(
                                          Icons.chevron_left_rounded,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        if (status != null) {
                                          command.onResetPanel?.call();
                                        } else {
                                          command.onStepPanel?.call(1);
                                        }
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 3,
                                        ),
                                        child: Text(
                                          status == null
                                              ? '全页 · 点此进入分镜'
                                              : '分镜 ${status.current}/${status.total}${status.detected ? ' · 智能' : ' · 分区'}',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(999),
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        turn(1);
                                      },
                                      child: const Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 3,
                                        ),
                                        child: Icon(
                                          Icons.chevron_right_rounded,
                                          size: 16,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      if (loupeEnabled && !controls)
                        Positioned(
                          right: 12,
                          bottom: 28,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(999),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => loupeEnabled = false);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xff0F766E)
                                    .withValues(alpha: .90),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.search_off_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    '退出放大镜',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      AnimatedPositioned(
                        duration: RoomMotion.duration(
                          context,
                          RoomMotion.feedback,
                        ),
                        curve: RoomMotion.ease,
                        top: controls ? 74 : 12,
                        left: 12,
                        right: 12,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            chapterStatus(),
                            if (islandNotice != null) ...[
                              const SizedBox(height: 6),
                              ManxiaDynamicIsland(
                                notice: islandNotice,
                                highQuality:
                                    widget.library.option<String>(
                                      'quality',
                                      'high',
                                    ) ==
                                    'high',
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (!bottomTools)
                        Align(
                          alignment: Alignment.topCenter,
                          child: headerChrome(context),
                        ),
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (bottomTools) headerChrome(context),
                            footerChrome(context),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 10,
                        bottom: 6,
                        child: ReaderChrome(
                          visible: !controls && profilePreview == null,
                          top: false,
                          child: LocalizedText(
                            pageLabel,
                            style: TextStyle(
                              fontSize: 10,
                              color: readerTheme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: IgnorePointer(
                          ignoring: profilePreview == null,
                          child: AnimatedSwitcher(
                            duration: RoomMotion.duration(
                              context,
                              RoomMotion.feedback,
                            ),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation.drive(
                                    CurveTween(
                                      curve: const _ProfileFadeCurve(),
                                    ),
                                  ),
                                  child: SlideTransition(
                                    position: animation.drive(
                                      Tween(
                                        begin: const Offset(0, .08),
                                        end: Offset.zero,
                                      ).chain(
                                        CurveTween(curve: RoomMotion.ease),
                                      ),
                                    ),
                                    child: child,
                                  ),
                                ),
                            child: profilePreview == null
                                ? const SizedBox.shrink()
                                : profilePreviewRail(profilePreview!),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> bookmark() async {
    final input = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      animationStyle: RoomMotion.sheet(context),
      builder: (c) => readerContent(
        AlertDialog(
          title: const LocalizedText('留一枚书签'),
          content: TextField(
            controller: input,
            decoration: InputDecoration(
              hintText: translate(
                '{chapter} · 第 {page} 页，可添加备注',
                Localizations.localeOf(context),
                arguments: {'chapter': chapter.title, 'page': page + 1},
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const LocalizedText('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, '__page_favorite__'),
              child: const LocalizedText('收藏这一页'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, input.text),
              child: const LocalizedText('保存书签'),
            ),
          ],
        ),
      ),
    );
    Future.delayed(const Duration(seconds: 1), input.dispose);
    if (note != null) {
      await widget.library.addBookmark(
        record(),
        note: note == '__page_favorite__' ? '' : note,
        favorite: note == '__page_favorite__',
      );
      if (mounted) {
        showIsland(
          ManxiaIslandNotice(
            icon: Icons.bookmark_added_rounded,
            title: '书签已保存',
            subtitle: '${chapter.title} · 第 ${page + 1} 页',
          ),
        );
      }
    }
  }

  Future<T?> showReaderSheet<T>(WidgetBuilder builder) =>
      showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black.withValues(alpha: .22),
        useSafeArea: true,
        sheetAnimationStyle: RoomMotion.sheet(context),
        builder: (c) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: readerContent(
            MilkGlass(
              radius: 24,
              high: widget.library.option<String>('quality', 'high') == 'high',
              child: builder(c),
            ),
          ),
        ),
      );

  void catalog() => showReaderSheet(
    (c) => DefaultTabController(
      length: 2,
      animationDuration: RoomMotion.duration(c, RoomMotion.feedback),
      child: SizedBox(
        height: MediaQuery.sizeOf(c).height * .78,
        child: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(child: LocalizedText('章节目录')),
                Tab(child: LocalizedText('我的书签')),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  chapters.isEmpty
                      ? const Center(
                          child: LocalizedText('当前没有完整目录，请返回漫画详情加载。'),
                        )
                      : ChapterCatalog(
                          chapters: chapters,
                          current: chapter.path,
                          isRead: (ch) =>
                              widget.library.chapterRead(widget.comic, ch.path),
                          onToggleRead: (ch) async {
                            await widget.library.setChapterRead(
                              widget.comic,
                              ch.path,
                              !widget.library.chapterRead(
                                widget.comic,
                                ch.path,
                              ),
                            );
                            if (mounted) setState(() {});
                          },
                          onSelected: (ch) async {
                            final route = ModalRoute.of(c);
                            if (ch.path != chapter.path) keepReturnPoint();
                            Navigator.pop(c);
                            await route?.completed;
                            if (mounted) changeChapter(ch);
                          },
                        ),
                  ListenableBuilder(
                    listenable: widget.library,
                    builder: (c, _) {
                      final marks = widget.library.bookmarks
                          .where((b) => b['comicPath'] == widget.comic.path)
                          .toList();
                      return marks.isEmpty
                          ? const Center(
                              child: LocalizedText('还没有书签，点击阅读器右上角添加。'),
                            )
                          : ListView.builder(
                              itemCount: marks.length,
                              itemBuilder: (c, i) {
                                final mark = marks[i];
                                return ListTile(
                                  title: LocalizedText(
                                    '{chapter} · 第 {page} 页',
                                    arguments: {
                                      'chapter': mark['chapterTitle'],
                                      'page': (mark['page'] as int) + 1,
                                    },
                                  ),
                                  subtitle: LocalizedText(mark['note'] ?? ''),
                                  trailing: IconButton(
                                    tooltip: translate(
                                      '删除书签',
                                      Localizations.localeOf(context),
                                    ),
                                    onPressed: () => widget.library
                                        .removeBookmark(mark['id']),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                  onTap: () async {
                                    final route = ModalRoute.of(c);
                                    keepReturnPoint();
                                    Navigator.pop(c);
                                    await route?.completed;
                                    if (!mounted) return;
                                    if (mark['chapterPath'] == chapter.path) {
                                      go(
                                        mark['page'],
                                        offset: (mark['position'] as num? ?? 0)
                                            .toDouble(),
                                      );
                                    } else {
                                      changeChapter(
                                        Chapter(
                                          mark['chapterPath'],
                                          mark['chapterTitle'],
                                        ),
                                        at: mark['page'],
                                        offset:
                                            (mark['position'] as num?)
                                                ?.toDouble() ??
                                            0,
                                      );
                                    }
                                  },
                                );
                              },
                            );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  void settings() => showReaderSheet(
    (c) => StatefulBuilder(
      builder: (c, update) {
        void set(String key, dynamic value) {
          setState(() => options[key] = value);
          update(() {});
          widget.library.setReaderOption(widget.comic, key, value);
          preload();
        }

        Widget toggle(
          String title,
          String key, {
          void Function(bool)? action,
        }) => ManxiaOpticsSwitchTile(
          contentPadding: EdgeInsets.zero,
          title: LocalizedText(title, style: const TextStyle(fontSize: 13)),
          value: options[key] == true,
          onChanged: (v) {
            set(key, v);
            action?.call(v);
          },
        );
        Widget slider(
          String title,
          String key,
          double min,
          double max, {
          String Function(double)? formatValue,
        }) => ManxiaRotaryDial(
          label: title,
          value: (options[key] as num? ?? min).toDouble().clamp(min, max),
          min: min,
          max: max,
          formatValue: formatValue,
          onChanged: (v) => set(key, v),
        );
        final automatic = mode == 'strip'
            ? slider(
                '自动滚动速度（0 为关闭）',
                'autoScroll',
                0,
                120,
                formatValue: (v) => v <= .5 ? '0' : '${v.round()} px/s',
              )
            : const SizedBox(width: double.infinity);
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(c).height * .76,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LocalizedText(
                    '阅读设置',
                    style: TextStyle(
                      fontFamily: 'ArchiveSerif',
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ManxiaLensTabs<String>(
                    expand: true,
                    direction:
                        MediaQuery.sizeOf(c).width < 600 &&
                            (Localizations.localeOf(c).languageCode == 'en' ||
                                MediaQuery.textScalerOf(c).scale(14) > 18)
                        ? Axis.vertical
                        : Axis.horizontal,
                    value: mode,
                    labels: const {
                      'page': '横向',
                      'strip': '连续条漫',
                      'vertical': '竖向',
                    },
                    onChanged: (v) {
                      save();
                      set('mode', v);
                    },
                  ),
                  const SizedBox(height: 18),
                  const LocalizedText(
                    '阅读背景',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final swatch in const [
                        ('theme', '跟随应用', Color(0xfff1ebe1), Color(0xff4a3931)),
                        ('ink', '夜墨', Color(0xff111512), Color(0xffd7dfd9)),
                        ('paper', '纸白', Color(0xfff7f4ee), Color(0xff2c2924)),
                        ('sepia', '旧纸', Color(0xffdaceb9), Color(0xff4c3d28)),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                set('background', swatch.$1);
                              },
                              child: AnimatedContainer(
                                duration: RoomMotion.duration(
                                  c,
                                  RoomMotion.feedback,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: swatch.$3,
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(
                                    color: options['background'] == swatch.$1
                                        ? readerTheme.colorScheme.primary
                                        : readerTheme.colorScheme.onSurface
                                              .withValues(alpha: .16),
                                    width: options['background'] == swatch.$1
                                        ? 2.0
                                        : .8,
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      options['background'] == swatch.$1
                                          ? Icons.check_circle_rounded
                                          : Icons.circle_outlined,
                                      size: 14,
                                      color: swatch.$4,
                                    ),
                                    const SizedBox(height: 4),
                                    LocalizedText(
                                      swatch.$2,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: swatch.$4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  slider(
                    '画面亮度',
                    'brightness',
                    .15,
                    1,
                    formatValue: (v) => '${(v * 100).round()}%',
                  ),
                  slider(
                    '护眼暖色',
                    'warmth',
                    0,
                    1,
                    formatValue: (v) => '${(v * 100).round()}%',
                  ),
                  if (MediaQuery.disableAnimationsOf(c))
                    automatic
                  else
                    AnimatedSize(
                      duration: RoomMotion.feedback,
                      curve: RoomMotion.ease,
                      alignment: Alignment.topLeft,
                      child: automatic,
                    ),
                  const SizedBox(height: 6),
                  const Divider(height: 16),
                  toggle('从右向左翻页', 'rtl'),
                  toggle('宽屏自动双页', 'doublePage'),
                  if (options['doublePage'] == true) ...[
                    toggle('双页封面单页偏移', 'doublePageShift'),
                    toggle('实体书脊中缝阴影', 'bookGutter'),
                  ],
                  toggle('自动裁白边', 'autoCrop'),
                  toggle('切章提示', 'showChapterSwitchToast'),
                  if (OfflineLibrary.instance != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await OfflineLibrary.instance!.enqueue(
                            widget.comic,
                            chapter,
                          );
                          if (mounted) {
                            showIsland(
                              ManxiaIslandNotice(
                                icon: Icons.download_done_rounded,
                                title: '当前章节已加入下载队列',
                                subtitle: chapter.title,
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: const LocalizedText('下载当前章节'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _ChapterScene {
  _ChapterScene(
    this.chapter,
    this.urls,
    this.request,
    this.page,
    this.position,
  );
  final Chapter chapter;
  final List<String> urls;
  Chapter? streamChapter;
  List<String>? streamUrls;
  Chapter get activeChapter => streamChapter ?? chapter;
  List<String> get activeUrls => streamUrls ?? urls;
  final int request;
  final control = ReaderControl();
  int page;
  double position;
  bool ready = false, failed = false, presented = false;
  bool refreshed = false;
  int? failurePage;
  ({Chapter chapter, int page, double position})? previous;
}

class _ProfileFadeCurve extends Curve {
  const _ProfileFadeCurve();
  @override
  double transformInternal(double t) => RoomMotion.contentOpacity(t);
}
