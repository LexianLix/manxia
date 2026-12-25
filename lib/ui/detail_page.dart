import 'localized_text.dart';
import 'dart:math' as math;
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/comic.dart';
import '../data/dm5_source.dart';
import '../data/library.dart';
import '../data/reading_progress.dart';
import '../data/source_hub.dart';
import '../data/script_source.dart';
import 'app_shell.dart';
import 'book_object.dart';
import 'collection_motion.dart';
import 'reader_page.dart';
import 'offline_page.dart';
import 'source_search_page.dart';
import 'sliver_handoff.dart';
import 'room_motion.dart';
import 'manxia_motion_kit.dart';
import 'materials.dart';
import '../data/offline_library.dart';
import 'visible_listenable_builder.dart';
import 'personal_review.dart';
import 'reading_positions.dart';
import 'cover_atmosphere.dart';

class DetailPage extends StatefulWidget {
  const DetailPage({
    super.key,
    required this.comic,
    required this.library,
    required this.source,
    required this.web,
    this.bookNumber = 1,
    this.flightTag,
  });
  final Comic comic;
  final Library library;
  final Dm5Source source;
  final bool web;
  final int bookNumber;
  final Object? flightTag;
  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  bool fetchingDetail = false;
  Future<ComicDetail> fetchDetail() async {
    fetchingDetail = true;
    try {
      final result = await widget.source.detail(widget.comic);
      try {
        await widget.library.rememberChapters(result.comic, result.chapters);
      } catch (_) {
        /* Local metadata must not block a readable catalog. */
      }
      return result;
    } finally {
      fetchingDetail = false;
    }
  }

  late Future<ComicDetail> detail = fetchDetail();
  String group = '连载';
  bool ascending = true;
  bool chapterGrid = false;
  bool enteringReader = false;
  bool findingSource = false;
  Future<void> findAnotherSource() async {
    if (findingSource || widget.source is! SourceHub) return;
    findingSource = true;
    try {
      if (widget.library.editionsOf(widget.comic).length > 1) {
        await manageSources();
        return;
      }
      await showSourceRecovery(
        context,
        comic: widget.comic,
        library: widget.library,
        source: widget.source as SourceHub,
        web: widget.web,
      );
    } finally {
      findingSource = false;
    }
  }

  Future<void> manageSources() async {
    final source = widget.source;
    if (source is! SourceHub) return;
    await showLinkedSources(
      context,
      comic: widget.comic,
      library: widget.library,
      source: source,
      web: widget.web,
    );
    if (mounted) setState(() {});
  }

  final coverKey = GlobalKey();
  final scrollController = ScrollController();
  final collapseProgress = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (!scrollController.hasClients) return;
    final next = ((scrollController.offset - 88) / 96).clamp(0.0, 1.0);
    if ((next - collapseProgress.value).abs() > .01) {
      collapseProgress.value = next;
    }
  }

  @override
  void dispose() {
    scrollController.removeListener(_onScroll);
    scrollController.dispose();
    collapseProgress.dispose();
    super.dispose();
  }
  void retry() {
    if (fetchingDetail) return;
    setState(() {
      detail = fetchDetail();
    });
  }

  Future<void> copyDiagnostics(String path) async {
    final data = widget.source.detailDiagnostics[path];
    await Clipboard.setData(
      ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)),
    );
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: LocalizedText('已复制目录诊断信息')));
    }
  }

  Rect? coverBounds() {
    final object = coverKey.currentContext?.findRenderObject();
    return object is RenderBox && object.hasSize
        ? object.localToGlobal(Offset.zero) & object.size
        : null;
  }

  bool descriptionExpanded = false;
  ModalRoute<dynamic>? actionMenu;

  Future<void> restorePosition() async {
    final point = await selectReadingPosition(
      context,
      widget.library,
      widget.comic,
    );
    if (point == null || !mounted || enteringReader) return;
    final previous = widget.library.record(widget.comic);
    if (previous != null) await widget.library.save(previous, checkpoint: true);
    if (!mounted) return;
    enteringReader = true;
    try {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ReaderPage(
            comic: point.comic,
            chapter: Chapter(point.chapterPath, point.chapterTitle),
            library: widget.library,
            source: widget.source,
            web: widget.web,
            initialPage: point.page,
            initialPosition: point.position,
          ),
        ),
      );
    } finally {
      enteringReader = false;
    }
    if (mounted) setState(() {});
  }

  Future<void> read(
    Comic comic,
    Chapter chapter,
    List<Chapter> chapters, {
    bool restart = false,
  }) async {
    if (enteringReader) return;
    enteringReader = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReaderPage(
            comic: comic,
            chapter: chapter,
            chapters: chapters,
            library: widget.library,
            source: widget.source,
            web: widget.web,
            initialPage: restart ? 0 : null,
          ),
        ),
      );
    } finally {
      enteringReader = false;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ComicDetail>(
    future: detail,
    builder: (context, snapshot) {
      SourceCopyrightException? copyrightFailure =
          snapshot.error is SourceCopyrightException
          ? snapshot.error as SourceCopyrightException
          : null;
      final comic =
          snapshot.data?.comic ?? copyrightFailure?.comic ?? widget.comic;
      final coverComic = widget.comic.cover.isEmpty ? comic : widget.comic;
      final attempts = widget.source.detailDiagnostics[comic.path]?['attempts'];
      if (snapshot.connectionState == ConnectionState.done &&
          attempts is List) {
        for (final attempt in attempts.whereType<Map>()) {
          if (attempt['availability'] == 'copyright' &&
              attempt['notice'] is String) {
            copyrightFailure = SourceCopyrightException(
              attempt['notice'] as String,
            );
          }
        }
      }
      final noCopyright = copyrightFailure != null;
      final emptyCatalog =
          snapshot.error is ScriptSourceFailure &&
          (snapshot.error as ScriptSourceFailure).kind ==
              ScriptFailureKind.empty;
      final sourceName = comic.sourceId == 'local'
          ? '本地书库'
          : comic.sourceId == 'dm5'
          ? '动漫屋'
          : widget.source is SourceHub
          ? (widget.source as SourceHub).sourceNames[comic.sourceId] ?? '自定义书源'
          : '自定义书源';
      final chapters = snapshot.data?.chapters ?? <Chapter>[];
      final groups = chapters.map((c) => c.group).toSet().toList();
      if (groups.isNotEmpty && !groups.contains(group)) {
        group = groups.first;
      }
      final visible = chapters.where((c) => c.group == group).toList();
      final ordered = ascending ? visible.reversed.toList() : visible;
      final history = widget.library.record(comic);
      final compact = MediaQuery.sizeOf(context).width < 650;
      final savedChapter = history == null
          ? null
          : chapters.where((c) => c.path == history.chapterPath).firstOrNull;
      final readingGroup = savedChapter?.group ?? groups.firstOrNull ?? '连载';
      final readingChapters = chapters.reversed
          .where((c) => c.group == readingGroup)
          .toList();
      final savedIndex = savedChapter == null
          ? -1
          : readingChapters.indexOf(savedChapter);
      final lastPage =
          history != null &&
          history.total > 0 &&
          history.page == history.total - 1 &&
          (widget.library.readerOptions(comic)['mode'] == 'strip'
              ? history.position >= .97
              : history.total > 1);
      final savedMark = savedChapter == null
          ? null
          : (widget.library.meta(comic)['readChapters']
                as Map?)?[savedChapter.path];
      final completed =
          savedChapter != null && (savedMark is bool ? savedMark : lastPage);
      final next = completed
          ? readingChapters
                .skip(savedIndex + 1)
                .where((c) => !widget.library.chapterRead(comic, c.path))
                .firstOrNull
          : null;
      final target =
          next ??
          savedChapter ??
          (history == null
              ? readingChapters.firstOrNull
              : Chapter(history.chapterPath, history.chapterTitle));
      void start() {
        if (target != null) {
          read(
            comic,
            target,
            readingChapters,
            restart: completed && next == null,
          );
        }
      }

      final ready = snapshot.connectionState == ConnectionState.done;
      final linked = widget.library.editionsOf(comic).length > 1;
      final canRead =
          readingChapters.isNotEmpty ||
          (history != null &&
              !(ready && linked && (snapshot.hasError || noCopyright)));
      final canChangeSource =
          widget.source is SourceHub && (comic.sourceId != 'local' || linked);
      final stateLabel = !ready
          ? '正在读取目录'
          : noCopyright
          ? '当前书源没有版权'
          : chapters.isEmpty
          ? snapshot.hasError && !emptyCatalog
                ? '目录暂时无法读取'
                : '暂无章节'
          : '${chapters.length} 章';
      final primaryLabel = canRead
          ? next != null
                ? '阅读下一话 · {chapter}'
                : completed
                ? '重读 {chapter}'
                : savedChapter != null
                ? '继续 {chapter} · 第 {page} 页'
                : history != null
                ? '继续阅读'
                : noCopyright
                ? '阅读已下载章节'
                : '开始阅读'
          : !ready
          ? '正在读取目录'
          : canChangeSource
          ? (linked ? '关联书源' : '换源查找')
          : noCopyright
          ? '书源没有版权'
          : '重新加载';

      Widget cover(double width) => SizedBox(
        width: width,
        height: width * 1.4,
        child: DetailCover(
          coverComic,
          web: widget.web,
          opening: widget.library.option<bool>('bookOpening', true),
          animate: widget.library.motion,
          tag: widget.flightTag,
          key: coverKey,
        ),
      );
      final coverWidth = compact ? 114.0 : 148.0;
      final topInset = MediaQuery.paddingOf(context).top + kToolbarHeight;
      return Scaffold(
        extendBody: true,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          centerTitle: false,
          flexibleSpace: ValueListenableBuilder<double>(
            valueListenable: collapseProgress,
            builder: (context, t, _) => IgnorePointer(
              child: Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: const MilkGlass(
                  radius: 0,
                  role: GlassRole.chrome,
                  child: SizedBox.expand(),
                ),
              ),
            ),
          ),
          leading: Padding(
            padding: const EdgeInsets.all(6),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface.withValues(
                  alpha: .62,
                ),
                shape: BoxShape.circle,
              ),
              child: BackButton(onPressed: () => Navigator.maybePop(context)),
            ),
          ),
          title: ValueListenableBuilder<double>(
            valueListenable: collapseProgress,
            builder: (context, t, _) => AnimatedOpacity(
              duration: RoomMotion.duration(context, RoomMotion.feedback),
              opacity: t > .45 ? 1 : 0,
              child: Text(
                comic.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'ArchiveSerif',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface.withValues(
                    alpha: .62,
                  ),
                  shape: BoxShape.circle,
                ),
                child: PopupMenuButton<String>(
                  tooltip: translate('更多操作', Localizations.localeOf(context)),
                  popUpAnimationStyle: RoomMotion.sheet(context),
                  itemBuilder: (_) => [
                    if (chapters.isNotEmpty && comic.sourceId != 'local')
                      PopupMenuItem(
                        value: 'download',
                        child: Builder(
                          builder: (c) {
                            actionMenu = ModalRoute.of(c);
                            return const LocalizedText('下载章节');
                          },
                        ),
                      ),
                    const PopupMenuItem(
                      value: 'review',
                      child: LocalizedText('我的评分与短评'),
                    ),
                    if (canChangeSource)
                      PopupMenuItem(
                        value: 'editions',
                        child: LocalizedText(linked ? '关联书源' : '换源查找'),
                      ),
                    if (comic.sourceId != 'local')
                      const PopupMenuItem(
                        value: 'original',
                        child: LocalizedText('在原站打开'),
                      ),
                  ],
                  onSelected: (value) async {
                    await actionMenu?.completed;
                    if (!mounted || !context.mounted) return;
                    if (value == 'download') {
                      selectDownloads(
                        context,
                        comic,
                        chapters.reversed.toList(),
                      );
                    } else if (value == 'editions') {
                      await findAnotherSource();
                    } else if (value == 'review') {
                      await editPersonalReview(context, widget.library, comic);
                    } else {
                      try {
                        final url = widget.source is SourceHub
                            ? (widget.source as SourceHub).originalUrl(
                                comic.path,
                              )
                            : Uri.parse('${Dm5Source.origin}${comic.path}');
                        await launchUrl(
                          url,
                          mode: LaunchMode.externalApplication,
                        );
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: LocalizedText(friendlyError(error)),
                            ),
                          );
                        }
                      }
                    }
                  },
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: MilkGlass(
                  radius: 28,
                  role: GlassRole.floating,
                  shadow: true,
                  high:
                      widget.library.option<String>('quality', 'high') ==
                      'high',
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('detail-read'),
                          style: FilledButton.styleFrom(
                            backgroundColor:
                                Theme.of(context).brightness == Brightness.dark
                                ? Colors.white
                                : const Color(0xff161618),
                            foregroundColor:
                                Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xff161618)
                                : Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 13,
                            ),
                            shape: const StadiumBorder(),
                          ),
                          onPressed:
                              !canRead &&
                                  (!ready || noCopyright && !canChangeSource)
                              ? null
                              : canRead
                              ? start
                              : canChangeSource
                              ? findAnotherSource
                              : retry,
                          icon: Icon(
                            canRead
                                ? Icons.menu_book_rounded
                                : Icons.travel_explore,
                            size: 19,
                          ),
                          label: LocalizedText(
                            primaryLabel,
                            arguments: {
                              if (target != null) 'chapter': target.title,
                              if (history != null) 'page': history.page + 1,
                            },
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ListenableBuilder(
                        listenable: widget.library,
                        builder: (context, _) {
                          final collected = widget.library.contains(comic);
                          return IconButton(
                            key: const ValueKey('detail-collect'),
                            tooltip: translate(
                              collected ? '已收藏' : '加入书架',
                              Localizations.localeOf(context),
                            ),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              collectWithMotion(
                                context,
                                comic,
                                widget.library,
                                widget.web,
                                origin: coverBounds(),
                              );
                            },
                            icon: AnimatedSwitcher(
                              duration: RoomMotion.duration(
                                context,
                                RoomMotion.feedback,
                              ),
                              transitionBuilder: (child, anim) =>
                                  ScaleTransition(scale: anim, child: child),
                              child: Icon(
                                collected
                                    ? Icons.bookmark_rounded
                                    : Icons.bookmark_border_rounded,
                                key: ValueKey(collected),
                                size: 24,
                                color: collected
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: CustomScrollView(
                controller: scrollController,
                slivers: [
                  SliverToBoxAdapter(
                    child: Stack(
                      children: [
                        if (coverComic.cover.isNotEmpty &&
                            !MediaQuery.highContrastOf(context))
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            height: topInset + 210,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Opacity(
                                  opacity:
                                      Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? .62
                                      : .34,
                                  child: CoverAtmosphere(
                                    url: coverComic.cover,
                                    web: widget.web,
                                    coverWidth: ComicCover.decodeWidth(
                                      context,
                                      coverWidth,
                                    ),
                                    motion: widget.library.motion,
                                  ),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Theme.of(context).colorScheme.surface
                                            .withValues(alpha: .08),
                                        Theme.of(context).colorScheme.surface
                                            .withValues(alpha: .76),
                                        Theme.of(context).colorScheme.surface,
                                      ],
                                      stops: const [0, .66, 1],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            compact ? 20 : 60,
                            topInset + 10,
                            compact ? 20 : 60,
                            16,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  cover(coverWidth),
                                  const SizedBox(width: 18),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const SizedBox(height: 4),
                                        LocalizedText(
                                          comic.title,
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: 'ArchiveSerif',
                                            fontSize: compact ? 22 : 30,
                                            height: 1.24,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            if (comic.author.isNotEmpty)
                                              Text(
                                                comic.author,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w500,
                                                  color: quiet(context),
                                                ),
                                              ),
                                            if (comic.author.isNotEmpty)
                                              Text(
                                                '·',
                                                style: TextStyle(
                                                  color: quiet(context),
                                                ),
                                              ),
                                            Text(
                                              sourceName,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: quiet(context),
                                              ),
                                            ),
                                            Text(
                                              '·',
                                              style: TextStyle(
                                                color: quiet(context),
                                              ),
                                            ),
                                            LocalizedText(
                                              stateLabel,
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                color: quiet(context),
                                              ),
                                            ),
                                            if (!ready)
                                              const SizedBox.square(
                                                dimension: 12,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 1.8,
                                                    ),
                                              ),
                                          ],
                                        ),
                                        if (comic.tags.isNotEmpty) ...[
                                          const SizedBox(height: 12),
                                          Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: [
                                              for (final tag in comic.tags.take(
                                                4,
                                              ))
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 9,
                                                        vertical: 4,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: Theme.of(context)
                                                        .colorScheme
                                                        .onSurface
                                                        .withValues(alpha: .06),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    tag,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              if (comic.description.isNotEmpty) ...[
                                const SizedBox(height: 18),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final style = TextStyle(
                                      fontSize: 13,
                                      height: 1.65,
                                      color: quiet(context),
                                    );
                                    final measure = TextPainter(
                                      text: TextSpan(
                                        text: comic.description,
                                        style: DefaultTextStyle.of(
                                          context,
                                        ).style.merge(style),
                                      ),
                                      textDirection: Directionality.of(context),
                                      textScaler: MediaQuery.textScalerOf(
                                        context,
                                      ),
                                      maxLines: 2,
                                    )..layout(maxWidth: constraints.maxWidth);
                                    final expandable =
                                        measure.didExceedMaxLines;
                                    measure.dispose();
                                    return Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        AnimatedSize(
                                          duration: RoomMotion.duration(
                                            context,
                                            RoomMotion.feedback,
                                          ),
                                          alignment: Alignment.topLeft,
                                          curve: RoomMotion.ease,
                                          child: LocalizedText(
                                            comic.description,
                                            maxLines: descriptionExpanded
                                                ? null
                                                : 2,
                                            overflow: descriptionExpanded
                                                ? null
                                                : TextOverflow.ellipsis,
                                            style: style,
                                          ),
                                        ),
                                        if (expandable)
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              padding: EdgeInsets.zero,
                                              minimumSize: const Size(0, 32),
                                            ),
                                            onPressed: () => setState(
                                              () => descriptionExpanded =
                                                  !descriptionExpanded,
                                            ),
                                            child: LocalizedText(
                                              descriptionExpanded
                                                  ? '收起简介'
                                                  : '展开简介',
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                              if (ready &&
                                  (snapshot.hasError ||
                                      noCopyright ||
                                      chapters.isEmpty)) ...[
                                const SizedBox(height: 14),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerLow
                                        .withValues(alpha: .72),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      LocalizedText(
                                        noCopyright
                                            ? '${copyrightFailure.message}${chapters.isNotEmpty ? '\n已下载章节仍可离线阅读。' : ''}'
                                            : snapshot.hasError
                                            ? friendlyError(snapshot.error)
                                            : '尚未识别到章节目录，请重新加载。',
                                        style: small(context),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 8,
                                        children: [
                                          TextButton.icon(
                                            onPressed: retry,
                                            icon: const Icon(
                                              Icons.refresh,
                                              size: 16,
                                            ),
                                            label: const LocalizedText(
                                              '重试读取目录',
                                            ),
                                          ),
                                          if (canChangeSource)
                                            TextButton.icon(
                                              onPressed: findAnotherSource,
                                              icon: const Icon(
                                                Icons.travel_explore,
                                                size: 16,
                                              ),
                                              label: const LocalizedText(
                                                '换源查找',
                                              ),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 26 : 60,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Divider(),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: 10,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    const LocalizedText(
                                      '章节目录',
                                      style: TextStyle(fontSize: 20),
                                    ),
                                    if (chapters.isNotEmpty)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary
                                              .withValues(alpha: .10),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: ManxiaOdometerText(
                                          translate(
                                            '{count} 章',
                                            Localizations.localeOf(context),
                                            arguments: {
                                              'count': chapters.length,
                                            },
                                          ),
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.primary,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (chapters.isNotEmpty &&
                                  comic.sourceId != 'local')
                                IconButton(
                                  tooltip: translate(
                                    '下载章节',
                                    Localizations.localeOf(context),
                                  ),
                                  onPressed: () => selectDownloads(
                                    context,
                                    comic,
                                    chapters.reversed.toList(),
                                  ),
                                  icon: const Icon(
                                    Icons.download_outlined,
                                    size: 20,
                                  ),
                                ),
                              if (chapters.isNotEmpty)
                                IconButton(
                                  key: const ValueKey('detail-chapter-view'),
                                  tooltip: chapterGrid ? '切换列表视图' : '切换紧凑网格',
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => chapterGrid = !chapterGrid);
                                  },
                                  icon: Icon(
                                    chapterGrid
                                        ? Icons.view_agenda_outlined
                                        : Icons.grid_view_rounded,
                                    size: 19,
                                  ),
                                ),
                              if (chapters.isNotEmpty)
                                IconButton(
                                  tooltip: ascending ? '切换倒序' : '切换正序',
                                  onPressed: () =>
                                      setState(() => ascending = !ascending),
                                  icon: const Icon(Icons.swap_vert, size: 20),
                                ),
                            ],
                          ),
                          if (groups.length > 1)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 15,
                                bottom: 12,
                              ),
                              child: Wrap(
                                spacing: 10,
                                children: groups
                                    .map(
                                      (g) => ChoiceChip(
                                        label: LocalizedText(
                                          g,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                        selected: g == group,
                                        onSelected: (_) =>
                                            setState(() => group = g),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                  SliverHandoff(
                    identity: (group, ascending, chapterGrid, snapshot.data),
                    animate: widget.library.motion,
                    sliver: SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        compact ? 20 : 60,
                        0,
                        compact ? 20 : 60,
                        96,
                      ),
                      sliver: SliverLayoutBuilder(
                        builder: (context, constraints) {
                          final scheme = Theme.of(context).colorScheme;
                          final dark = scheme.brightness == Brightness.dark;
                          final cardBg = dark
                              ? const Color(0xff181A20)
                              : Colors.white;
                          const rowExtent = 56.0;
                          final listExtent = chapterGrid
                              ? ((ordered.length / 4).ceil() * 58.0)
                              : ordered.length * rowExtent;
                          final trailing = ordered.isEmpty
                              ? 0.0
                              : math.max(
                                  0.0,
                                  constraints.viewportMainAxisExtent -
                                      listExtent -
                                      96,
                                );
                          return SliverMainAxisGroup(
                            slivers: [
                              if (chapterGrid)
                                SliverGrid(
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: compact ? 4 : 6,
                                        mainAxisSpacing: 8,
                                        crossAxisSpacing: 8,
                                        childAspectRatio: 1.85,
                                      ),
                                  delegate: SliverChildBuilderDelegate((
                                    context,
                                    i,
                                  ) {
                                    final chapter = ordered[i];
                                    final marked =
                                        history?.chapterPath == chapter.path;
                                    final isRead = widget.library.chapterRead(
                                      comic,
                                      chapter.path,
                                    );
                                    final number = ascending
                                        ? i + 1
                                        : ordered.length - i;
                                    return Material(
                                      key: ValueKey('grid-${chapter.path}'),
                                      color: marked
                                          ? scheme.primary
                                          : cardBg,
                                      borderRadius: BorderRadius.circular(12),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: () => read(
                                          comic,
                                          chapter,
                                          visible.reversed.toList(),
                                        ),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            border: Border.all(
                                              color: marked
                                                  ? scheme.primary
                                                  : scheme.onSurface.withValues(
                                                      alpha: dark ? .10 : .07,
                                                    ),
                                              width: .8,
                                            ),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            chapter.title.length <= 7
                                                ? chapter.title
                                                : '$number',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: marked
                                                  ? FontWeight.w700
                                                  : FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                              color: marked
                                                  ? Colors.white
                                                  : isRead
                                                  ? scheme.onSurfaceVariant
                                                        .withValues(alpha: .52)
                                                  : scheme.onSurface,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  }, childCount: ordered.length),
                                )
                              else
                              SliverList(
                                delegate: SliverChildBuilderDelegate((
                                  context,
                                  i,
                                ) {
                                  final chapter = ordered[i];
                                  final marked =
                                      history?.chapterPath == chapter.path;
                                  final isRead = widget.library.chapterRead(
                                    comic,
                                    chapter.path,
                                  );
                                  final number = ascending
                                      ? i + 1
                                      : ordered.length - i;
                                  final first = i == 0;
                                  final last = i == ordered.length - 1;
                                  final rowRadius = BorderRadius.vertical(
                                    top: first
                                        ? const Radius.circular(18)
                                        : Radius.zero,
                                    bottom: last
                                        ? const Radius.circular(18)
                                        : Radius.zero,
                                  );
                                  final dividerColor = scheme.onSurface
                                      .withValues(alpha: dark ? .08 : .06);
                                  return ClipRRect(
                                    key: ValueKey(chapter.path),
                                    borderRadius: rowRadius,
                                    child: ColoredBox(
                                      color: marked
                                          ? Color.alphaBlend(
                                              scheme.primary.withValues(
                                                alpha: dark ? .14 : .06,
                                              ),
                                              cardBg,
                                            )
                                          : cardBg,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (!first)
                                            Divider(
                                              height: 0.6,
                                              thickness: 0.6,
                                              indent: 52,
                                              endIndent: 16,
                                              color: dividerColor,
                                            ),
                                          Material(
                                            type: MaterialType.transparency,
                                            child: InkWell(
                                              onTap: () => read(
                                                comic,
                                                chapter,
                                                visible.reversed.toList(),
                                              ),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 16,
                                                      vertical: 14,
                                                    ),
                                                child: Row(
                                                  children: [
                                                    SizedBox(
                                                      width: 30,
                                                      child: Text(
                                                        number
                                                            .toString()
                                                            .padLeft(2, '0'),
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          fontFeatures: const [
                                                            FontFeature.tabularFigures(),
                                                          ],
                                                          color: marked
                                                              ? scheme.primary
                                                              : scheme
                                                                    .onSurfaceVariant
                                                                    .withValues(
                                                                      alpha: isRead
                                                                          ? .45
                                                                          : .72,
                                                                    ),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child: LocalizedText(
                                                        chapter.title,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 14,
                                                          fontWeight: marked
                                                              ? FontWeight.w700
                                                              : FontWeight.w500,
                                                          color: marked
                                                              ? scheme.primary
                                                              : isRead
                                                              ? scheme
                                                                    .onSurfaceVariant
                                                                    .withValues(
                                                                      alpha: .65,
                                                                    )
                                                              : scheme
                                                                    .onSurface,
                                                        ),
                                                      ),
                                                    ),
                                                    if (marked)
                                                      Container(
                                                        margin:
                                                            const EdgeInsets.only(
                                                              left: 8,
                                                            ),
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 8,
                                                              vertical: 2.5,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: scheme.primary,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                999,
                                                              ),
                                                        ),
                                                        child:
                                                            const LocalizedText(
                                                              '上次看到',
                                                              style: TextStyle(
                                                                fontSize: 10,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color: Colors
                                                                    .white,
                                                              ),
                                                            ),
                                                      ),
                                                    ChapterOfflineBadge(
                                                      library: widget.library,
                                                      path: chapter.path,
                                                    ),
                                                    if (isRead && !marked)
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets.only(
                                                              left: 6,
                                                            ),
                                                        child: Icon(
                                                          Icons
                                                              .check_circle_outline,
                                                          size: 15,
                                                          color: scheme
                                                              .onSurfaceVariant
                                                              .withValues(
                                                                alpha: .55,
                                                              ),
                                                        ),
                                                      )
                                                    else if (!marked)
                                                      Padding(
                                                        padding:
                                                            const EdgeInsets.only(
                                                              left: 6,
                                                            ),
                                                        child: Icon(
                                                          Icons
                                                              .chevron_right_rounded,
                                                          size: 18,
                                                          color: scheme
                                                              .onSurface
                                                              .withValues(
                                                                alpha: .26,
                                                              ),
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }, childCount: ordered.length),
                              ),
                              if (trailing > 0)
                                SliverToBoxAdapter(
                                  child: SizedBox(height: trailing),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  const SliverSafeArea(
                    top: false,
                    sliver: SliverToBoxAdapter(child: SizedBox.shrink()),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class ChapterOfflineBadge extends StatelessWidget {
  const ChapterOfflineBadge({
    super.key,
    required this.library,
    required this.path,
  });
  final Library library;
  final String path;
  @override
  Widget build(BuildContext context) {
    final offline = OfflineLibrary.instance;
    if (offline == null || !identical(offline.library, library)) {
      return const SizedBox.shrink();
    }
    return VisibleListenableBuilder(
      listenable: offline,
      builder: (context, _) {
        final entry = offline.entries
            .where((e) => e['chapter']['path'] == path)
            .firstOrNull;
        if (entry == null) return const SizedBox.shrink();
        final (label, icon) = switch (entry['status']) {
          'complete' => ('已下载', Icons.download_done),
          'failed' => ('下载失败', Icons.error_outline),
          'paused' => ('下载已暂停', Icons.pause_circle_outline),
          'downloading' => ('正在下载', Icons.downloading_outlined),
          _ => ('等待下载', Icons.schedule),
        };
        return Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Tooltip(
            key: ValueKey('offline-status-$path'),
            message: translate(label, Localizations.localeOf(context)),
            child: Icon(
              icon,
              size: 14,
              color: entry['status'] == 'failed'
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).colorScheme.primary,
            ),
          ),
        );
      },
    );
  }
}
