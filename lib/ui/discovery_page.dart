import 'room_design.dart';
import 'manxia_motion_kit.dart';
import 'visible_listenable_builder.dart';
import 'localized_text.dart';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/comic.dart';
import '../data/discovery.dart';
import '../data/discovery_explore.dart';
import '../data/dm5_source.dart';
import '../data/library.dart';
import '../data/follow_updates.dart';
import '../data/discovery_preferences.dart';
import 'discovery_preferences_page.dart';
import '../data/source_hub.dart';
import 'app_shell.dart' show ComicGrid, EmptyState, friendlyError, quiet, small;
import 'source_browser.dart';
import 'discovery_collection.dart';
import 'book_link.dart';
import 'book_object.dart';
import 'retained_sections.dart';
import 'content_handoff.dart';
import 'room_motion.dart';
import 'search_page.dart';

class DiscoveryPage extends StatefulWidget {
  const DiscoveryPage({
    super.key,
    required this.library,
    required this.source,
    required this.web,
    required this.onOpen,
    this.navigationRequest,
    this.onReadUpdate,
    this.scrollable = false,
  });
  final Library library;
  final Dm5Source source;
  final bool web, scrollable;
  final ValueChanged<Comic> onOpen;
  final Future<void> Function(Comic)? onReadUpdate;
  final ValueNotifier<String?>? navigationRequest;
  @override
  State<DiscoveryPage> createState() => _DiscoveryPageState();
}

class _DiscoveryPageState extends State<DiscoveryPage>
    with SingleTickerProviderStateMixin {
  Discovery? shown, pending;
  bool refreshing = false, applying = false;
  bool hasBrowsed = false, catalogVisited = false;
  ScrollPosition? ancestorScroll;
  final viewportScroll = ScrollController(keepScrollOffset: false);
  final sectionOffsets = <String, double>{};
  int sectionRequest = 0;
  ModalRoute<dynamic>? popupRoute;
  void noteBrowse() {
    if ((widget.scrollable && viewportScroll.hasClients
            ? viewportScroll.offset
            : ancestorScroll?.pixels ?? 0) >
        12) {
      hasBrowsed = true;
    }
  }

  final headingKey = GlobalKey();
  late final reveal = AnimationController(
    vsync: this,
    duration: RoomMotion.feedback,
    value: 1,
  );

  String tab = '逛一逛';
  String? topic;
  final tabsKey = GlobalKey();
  void selectTab(String value) {
    final next = value == '更新' ? '收藏更新' : value;
    if (next == tab) return;
    if (widget.scrollable && viewportScroll.hasClients) {
      sectionOffsets[tab] = viewportScroll.offset;
    }
    final generation = ++sectionRequest;
    setState(() {
      tab = next;
      if (tab == '全部漫画') catalogVisited = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != sectionRequest) return;
      final saved = sectionOffsets[next];
      if (widget.scrollable && saved != null && viewportScroll.hasClients) {
        viewportScroll.jumpTo(
          saved.clamp(0, viewportScroll.position.maxScrollExtent),
        );
        return;
      }
      if (mounted && tabsKey.currentContext != null) {
        Scrollable.ensureVisible(
          tabsKey.currentContext!,
          alignment: 0,
          duration: RoomMotion.duration(context, RoomMotion.page),
          curve: RoomMotion.ease,
        );
      }
    });
  }

  String? error;
  bool checking = false;
  String? openingUpdate;
  int openingRequest = 0;
  Future<void> readUpdate(Comic comic) async {
    final action = widget.onReadUpdate;
    if (action == null ||
        widget.library.updates[comic.path]?['changed'] != true) {
      widget.onOpen(comic);
      return;
    }
    if (openingUpdate != null) return;
    final request = ++openingRequest;
    setState(() => openingUpdate = comic.path);
    try {
      await action(comic);
    } finally {
      if (mounted && request == openingRequest) {
        setState(() => openingUpdate = null);
      }
    }
  }

  String updateFilter = '未读更新';
  Iterable<Comic> get followBooks => widget.library.favorites.where((book) {
    if (book.sourceId == 'local') return false;
    final update = widget.library.updates[book.path];
    if (updateFilter == '全部收藏') return true;
    if (updateFilter == '检查失败') return update?['checkError'] != null;
    return update?['changed'] == true;
  });
  List<Comic> dailyPicks(Discovery snapshot, DateTime date) => snapshot.daily(
    date,
    edition: widget.library.option<int>('dailyEdition', 0),
  );

  void openCollection(String title, List<Comic> books, {String? path}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DiscoveryCollection(
          title: title,
          books: books,
          library: widget.library,
          source: widget.source,
          web: widget.web,
          onOpen: widget.onOpen,
          path: path,
        ),
      ),
    );
  }

  Widget preview(List<Comic> books) => books.isEmpty
      ? Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: LocalizedText('这个栏目暂时没有漫画，试试其他栏目。', style: small(context)),
        )
      : ComicGrid(
          horizontal: true,
          discoveryActions: false,
          books: books.take(8).toList(),
          library: widget.library,
          web: widget.web,
          onOpen: widget.onOpen,
          minItemWidth: 126,
        );

  Widget featuredComic(Comic comic, {int index = 0, int total = 1}) => BookLink(
    key: ValueKey((comic.sourceId, comic.path)),
    comic: comic,
    web: widget.web,
    onOpen: widget.onOpen,
    cover: ComicCover(comic, web: widget.web, cacheWidth: 360, fit: BoxFit.cover),
    builder: (cover, open) {
      final scheme = Theme.of(context).colorScheme;
      final dark = scheme.brightness == Brightness.dark;
      return Container(
        decoration: BoxDecoration(
          color: dark ? const Color(0xff181A20) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: scheme.onSurface.withValues(alpha: dark ? .10 : .065),
            width: .8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .26 : .05),
              blurRadius: 18,
              spreadRadius: -4,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 104,
                    height: 146,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: scheme.onSurface.withValues(
                            alpha: dark ? .12 : .07,
                          ),
                          width: .6,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: cover,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: .11),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: LocalizedText(
                                '编辑精选',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                            const Spacer(),
                            if (total > 1)
                              ManxiaOdometerText(
                                '${(index + 1).toString().padLeft(2, '0')} / ${total.toString().padLeft(2, '0')}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          comic.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                fontFamily: 'ArchiveSerif',
                                fontSize: 19,
                                height: 1.24,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          comic.author.isNotEmpty
                              ? comic.author
                              : comic.latest.isNotEmpty
                              ? comic.latest
                              : '人气推荐',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (comic.tags.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: [
                              for (final tag in comic.tags.take(3))
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.onSurface.withValues(
                                      alpha: dark ? .08 : .05,
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    tag,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: dark
                                ? Colors.white
                                : const Color(0xff161618),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              LocalizedText(
                                '翻开看看',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: dark
                                      ? const Color(0xff161618)
                                      : Colors.white,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 14,
                                color: dark
                                    ? const Color(0xff161618)
                                    : Colors.white,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  String get cacheKey =>
      'discovery.cache.${widget.library.option<String>('source', 'dm5')}';
  Future<Discovery?> cached() async {
    final saved = widget.library.prefs.getString(cacheKey);
    if (saved != null) {
      try {
        return Discovery.fromJson(jsonDecode(saved), cached: true);
      } catch (_) {
        /* An invalid cache must not block a fresh source request. */
      }
    }
    if (widget.source is SourceHub &&
        (widget.source as SourceHub).selectedId != 'dm5') {
      return null;
    }
    return Discovery.fromJson(
      jsonDecode(await rootBundle.loadString('assets/discovery.json')),
      cached: true,
    );
  }

  @override
  void initState() {
    super.initState();
    viewportScroll.addListener(noteBrowse);
    widget.navigationRequest?.addListener(receiveNavigation);
    receiveNavigation();
    initialize();
  }

  void receiveNavigation() {
    final request = widget.navigationRequest?.value;
    if (request == null) return;
    widget.navigationRequest!.value = null;
    selectTab(request);
  }

  @override
  void didUpdateWidget(covariant DiscoveryPage old) {
    super.didUpdateWidget(old);
    if (old.navigationRequest != widget.navigationRequest) {
      old.navigationRequest?.removeListener(receiveNavigation);
      widget.navigationRequest?.addListener(receiveNavigation);
      receiveNavigation();
    }
  }

  Future<void> initialize() async {
    try {
      final saved = await cached();
      if (!mounted) return;
      setState(() => shown = saved);
    } catch (_) {
      /* Network loading remains available without the bundled cache. */
    }
    if (mounted) refresh();
  }

  String contentIdentity(Discovery value) {
    final json = value.toJson()..remove('capturedAt');
    return jsonEncode(json);
  }

  Future<void> refresh() async {
    if (refreshing) return;
    final requestedCache = cacheKey;
    setState(() {
      refreshing = true;
      error = null;
    });
    try {
      final result = await widget.source.discover();
      if (!mounted || cacheKey != requestedCache) return;
      await widget.library.prefs.setString(
        requestedCache,
        jsonEncode(result.toJson()),
      );
      if (!mounted) return;
      setState(() {
        if (shown == null ||
            (!hasBrowsed && tab == '逛一逛') ||
            contentIdentity(shown!) == contentIdentity(result)) {
          shown = result;
          pending = null;
        } else {
          // Keep the list being read, its filters and its scroll extent stable.
          pending = result;
        }
      });
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => refreshing = false);
    }
  }

  Future<void> applyPending() async {
    if (pending == null || applying) return;
    setState(() => applying = true);
    try {
      if (headingKey.currentContext != null) {
        await Scrollable.ensureVisible(
          headingKey.currentContext!,
          alignment: 0,
          duration: RoomMotion.duration(context, RoomMotion.page),
          curve: RoomMotion.ease,
        );
      }
      if (!mounted) return;
      if (!MediaQuery.disableAnimationsOf(context)) {
        try {
          await reveal.reverse().orCancel;
        } on TickerCanceled {
          /* Reduction or disposal. */
        }
      }
      if (!mounted) return;
      setState(() {
        shown = pending ?? shown;
        pending = null;
        applying = false;
      });
      if (MediaQuery.disableAnimationsOf(context)) {
        reveal.value = 1;
      } else {
        reveal.forward();
      }
    } finally {
      if (mounted && applying) setState(() => applying = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scroll = Scrollable.maybeOf(context)?.position;
    if (!identical(scroll, ancestorScroll)) {
      ancestorScroll?.removeListener(noteBrowse);
      ancestorScroll = scroll;
      ancestorScroll?.addListener(noteBrowse);
    }
    if (!TickerMode.valuesOf(context).enabled) {
      openingRequest++;
      openingUpdate = null;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      reveal.value = applying ? 0 : 1;
    }
  }

  @override
  void dispose() {
    viewportScroll.dispose();
    ancestorScroll?.removeListener(noteBrowse);
    widget.navigationRequest?.removeListener(receiveNavigation);
    reveal.dispose();
    super.dispose();
  }

  Widget heading(String title, String sub, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              LocalizedText(sub, style: small(context)),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.library,
    builder: (context, _) =>
        ContentHandoff(fill: widget.scrollable, child: buildContent(context)),
  );

  Widget layout(List<Widget> header, Widget section, Widget catalog) {
    if (!widget.scrollable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [...header, section],
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final inset = box.maxWidth > 1172
            ? (box.maxWidth - 1100) / 2
            : box.maxWidth < 600
            ? 20.0
            : 36.0;
        return CustomScrollView(
          controller: viewportScroll,
          key: const PageStorageKey('discovery-scroll'),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                inset,
                12,
                inset,
                112 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: header,
                    ),
                  ),
                  SliverOffstage(
                    offstage: tab == '全部漫画',
                    sliver: SliverToBoxAdapter(
                      child: TickerMode(enabled: tab != '全部漫画', child: section),
                    ),
                  ),
                  if (catalogVisited || tab == '全部漫画')
                    SliverOffstage(
                      offstage: tab != '全部漫画',
                      sliver: TickerMode(
                        enabled: tab == '全部漫画',
                        child: catalog,
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget buildContent(BuildContext context) {
    final loaded = shown;
    if (loaded == null) {
      if (error != null && !refreshing) {
        return EmptyState(
          key: const ValueKey('discovery-error'),
          icon: Icons.cloud_off,
          title: '暂时无法打开漫画源',
          message: error!,
          action: refresh,
          actionLabel: '重试',
        );
      }
      return Column(
        key: const ValueKey('discovery-loading'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          heading('发现', '正在寻找下一段故事'),
          const _DiscoveryShimmerSkeleton(),
        ],
      );
    }
    final snapshot = Discovery(
      books: widget.library.discoveryBooks(loaded.books),
      sections: loaded.sections.map(
        (k, v) => MapEntry(k, widget.library.discoveryBooks(v)),
      ),
      ranks: loaded.ranks.map(
        (k, v) => MapEntry(k, widget.library.discoveryBooks(v)),
      ),
      capturedAt: loaded.capturedAt,
      cached: loaded.cached,
      sectionPaths: loaded.sectionPaths,
      rankPaths: loaded.rankPaths,
    );
    final explore = DiscoveryExplore(snapshot);
    final topics = explore.availableTopics;
    final selectedTopic = topics.contains(topic) ? topic : null;
    final pool = explore.filter(explore.all, selectedTopic);
    final liked = [
      ...widget.library.favorites,
      ...widget.library.history.map((r) => r.comic),
    ];
    final day = DateTime.now().toUtc().add(const Duration(hours: 8));
    final expanded = Discovery(
      books: pool,
      sections: snapshot.sections,
      ranks: snapshot.ranks,
      capturedAt: snapshot.capturedAt,
    );
    final canPersonalize = liked.any(
      (book) =>
          book.tags.isNotEmpty ||
          snapshot.sections.values.any(
            (books) => books.any(
              (b) => b.path == book.path && b.sourceId == book.sourceId,
            ),
          ),
    );
    final picks = !canPersonalize
        ? dailyPicks(expanded, day)
        : expanded.forYou(liked, count: pool.length);
    final niche = explore.outsideCharts;
    final outside = explore.filter(
      niche.values.expand((e) => e),
      selectedTopic,
    );
    final nicheBooks = outside
        .where(
          (b) =>
              !liked.any((c) => c.path == b.path && c.sourceId == b.sourceId),
        )
        .toList();
    final displayed = picks
        .take(6)
        .map((b) => '${b.sourceId}/${b.path}')
        .toSet();
    final nichePreview = nicheBooks
        .where((b) => !displayed.contains('${b.sourceId}/${b.path}'))
        .take(3)
        .toList();
    displayed.addAll(nichePreview.map((b) => '${b.sourceId}/${b.path}'));
    final fresh = explore.filter(
      snapshot.sections['万人追更'] ?? snapshot.books,
      selectedTopic,
    );
    final freshPreview = fresh
        .where((b) => !displayed.contains('${b.sourceId}/${b.path}'))
        .toList();
    return FadeTransition(
      key: const ValueKey('discovery-ready'),
      opacity: reveal,
      child: layout(
        [
          KeyedSubtree(
            key: headingKey,
            child: Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: LocalizedText(
                      '发现',
                      style: Theme.of(context).textTheme.headlineLarge
                          ?.copyWith(
                            fontFamily: 'ArchiveSerif',
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.5,
                          ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('discovery-options'),
                    tooltip: translate(
                      '刷新发现页',
                      Localizations.localeOf(context),
                    ),
                    onPressed: refreshing
                        ? null
                        : () {
                            if (pending != null) {
                              applyPending();
                            } else {
                              refresh();
                            }
                          },
                    icon: const Icon(Icons.refresh_rounded, size: 22),
                  ),
                ],
              ),
            ),
          ),
          InkWell(
            key: const ValueKey('open-comic-search'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ComicSearchPage(
                  library: widget.library,
                  source: widget.source,
                  web: widget.web,
                  onOpen: widget.onOpen,
                ),
              ),
            ),
            child: Ink(
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xff181A20)
                    : Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: .07),
                  width: .8,
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.search_rounded, size: 19, color: quiet(context)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: LocalizedText(
                      '搜索漫画、作者或关键词',
                      style: TextStyle(fontSize: 13.5, color: quiet(context)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          KeyedSubtree(
            key: tabsKey,
            child: RoomTabs<String>(
              expand: true,
              value: tab == '全部漫画' ? '全部漫画' : '逛一逛',
              labels: const {'逛一逛': '精选', '全部漫画': '全部作品'},
              onChanged: selectTab,
            ),
          ),
          if (error != null || pending != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Expanded(
                    child: LocalizedText(
                      pending != null ? '发现页有新内容，当前列表已保留' : '刷新失败，已保留当前目录',
                      style: small(context),
                    ),
                  ),
                  if (pending != null)
                    TextButton(
                      onPressed: applying ? null : applyPending,
                      child: const LocalizedText('查看新内容'),
                    ),
                  if (error != null)
                    TextButton(
                      onPressed: refreshing ? null : refresh,
                      child: const LocalizedText('重试'),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 20),
        ],
        RetainedSections(
          index: tab,
          order: const ['逛一逛', '全部漫画', '收藏更新'],
          animate: widget.library.motion,
          builder: (section) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (section == '逛一逛') ...[
                if (topics.isNotEmpty) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const LocalizedText('全部题材'),
                          selected: selectedTopic == null,
                          onSelected: (_) => setState(() => topic = null),
                        ),
                        for (final tag in topics.take(6))
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: ChoiceChip(
                              label: Text(tag),
                              selected: selectedTopic == tag,
                              onSelected: (_) => setState(() => topic = tag),
                            ),
                          ),
                        if (topics.length > 6)
                          IconButton(
                            tooltip: translate(
                              '更多题材',
                              Localizations.localeOf(context),
                            ),
                            onPressed: () => chooseTopic(topics),
                            icon: const Icon(Icons.more_horiz),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                if (picks.isNotEmpty) ...[
                  _SpotlightCarousel(
                    books: picks.take(4).toList(),
                    itemBuilder: (comic, idx, total) =>
                        featuredComic(comic, index: idx, total: total),
                  ),
                  if (picks.length > 1) ...[
                    const SizedBox(height: 24),
                    _sectionTitle(
                      !canPersonalize ? '今天想看什么' : '为你挑选',
                      !canPersonalize ? '从这里开始，遇见下一本' : '根据你的阅读口味挑选',
                      () => openCollection('为你挑选', picks),
                    ),
                    preview(picks.skip(1).take(6).toList()),
                  ],
                ] else
                  preview(picks),
                if (freshPreview.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  _sectionTitle(
                    '最近值得看看',
                    '近期更新与热门作品',
                    () => openCollection(
                      '最近值得看看',
                      fresh,
                      path: selectedTopic == null
                          ? snapshot.sectionPaths['万人追更']
                          : null,
                    ),
                  ),
                  preview(freshPreview),
                ],
                const SizedBox(height: 18),
                TextButton.icon(
                  onPressed: () => selectTab('全部漫画'),
                  icon: const Icon(Icons.explore_outlined, size: 18),
                  label: LocalizedText(
                    '继续探索 · {count} 部',
                    arguments: {'count': explore.all.length},
                  ),
                ),
              ],
              if (section == '全部漫画' && !widget.scrollable)
                if (usesSourceBrowser)
                  SourceBrowser(
                    source: widget.source,
                    library: widget.library,
                    web: widget.web,
                    onOpen: widget.onOpen,
                  )
                else
                  ComicGrid(
                    discoveryActions: true,
                    books: explore.all,
                    library: widget.library,
                    web: widget.web,
                    onOpen: widget.onOpen,
                  ),
              if (section == '收藏更新') ...[
                _sectionTitle(
                  '收藏追更',
                  checking ? '正在检查收藏…' : '检查收藏是否出现新章节',
                  checking || widget.library.favorites.isEmpty
                      ? null
                      : () => checkUpdates(),
                  actionLabel: '检查更新',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final filter in [
                      '未读更新',
                      '全部收藏',
                      if (widget.library.updates.values.any(
                        (u) => u['checkError'] != null,
                      ))
                        '检查失败',
                    ])
                      ChoiceChip(
                        label: LocalizedText(filter),
                        selected: updateFilter == filter,
                        onSelected: (_) =>
                            setState(() => updateFilter = filter),
                      ),
                    if (widget.library.updates.values.any(
                      (u) => u['changed'] == true,
                    ))
                      TextButton(
                        onPressed: () => widget.library.markUpdatesRead(
                          widget.library.favorites.map((b) => b.path),
                        ),
                        child: const LocalizedText('全部标为已读'),
                      ),
                    if (widget.library.updates.values.any(
                      (u) => u['checkError'] != null,
                    ))
                      TextButton(
                        onPressed: checking
                            ? null
                            : () => checkUpdates(failedOnly: true),
                        child: const LocalizedText('重试检查失败'),
                      ),
                  ],
                ),
                if (followBooks.isEmpty && widget.library.favorites.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: LocalizedText('当前分组没有作品'),
                  ),
                for (final book in followBooks)
                  BookLink(
                    comic: book,
                    web: widget.web,
                    onOpen: readUpdate,
                    builder: (cover, open) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SizedBox(
                        width: 38,
                        height: 54,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: cover,
                        ),
                      ),
                      title: Text(book.title),
                      subtitle: LocalizedText(
                        widget.library.updates[book.path]?['checkError']
                                as String? ??
                            widget.library.updates[book.path]?['latest']
                                as String? ??
                            '尚未检查更新',
                      ),
                      trailing: openingUpdate == book.path
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : IconButton(
                              tooltip: translate(
                                '标为已读',
                                Localizations.localeOf(context),
                              ),
                              onPressed: () =>
                                  widget.library.markUpdatesRead([book.path]),
                              icon: Icon(
                                widget.library.updates[book.path]?['changed'] ==
                                        true
                                    ? Icons.bookmark_added_outlined
                                    : Icons.done,
                              ),
                            ),
                      onTap: open,
                      onLongPress: () =>
                          showDiscoveryInterest(context, widget.library, book),
                    ),
                  ),
                if (widget.library.favorites.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 28),
                    child: LocalizedText(
                      '收藏喜欢的漫画后，在这里检查新章节。',
                      style: small(context),
                    ),
                  ),
              ],
            ],
          ),
        ),
        usesSourceBrowser
            ? SourceBrowser(
                source: widget.source,
                library: widget.library,
                web: widget.web,
                onOpen: widget.onOpen,
                sliver: true,
              )
            : ComicGrid(
                discoveryActions: true,
                books: explore.all,
                library: widget.library,
                web: widget.web,
                onOpen: widget.onOpen,
                sliver: true,
              ),
      ),
    );
  }

  bool get usesSourceBrowser =>
      widget.library.option<String>('source', 'dm5') == 'dm5' ||
      widget.source is SourceHub &&
          (widget.source as SourceHub).hasCatalogBrowser;

  void showRankings(Discovery snapshot) {
    if (snapshot.ranks.length == 1) {
      final entry = snapshot.ranks.entries.single;
      openCollection(
        entry.key,
        entry.value,
        path: snapshot.rankPaths[entry.key],
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const LocalizedText('完整榜单')),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final entry in snapshot.ranks.entries)
                ListTile(
                  title: Text(entry.key),
                  subtitle: LocalizedText(
                    '{count} 部漫画',
                    arguments: {'count': entry.value.length},
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openCollection(
                    entry.key,
                    entry.value,
                    path: snapshot.rankPaths[entry.key],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void showBooklists(Discovery snapshot) {
    final editorials = snapshot.sections.entries
        .where((e) => !e.key.contains('VIP'))
        .toList();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const LocalizedText('主题书单')),
          body: VisibleListenableBuilder(
            listenable: widget.library,
            builder: (c, _) => ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (final group in widget.library.groups.where(
                  (g) => g != '全部',
                ))
                  ListTile(
                    title: Text(group),
                    subtitle: const LocalizedText('我的主题书单'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openCollection(
                      group,
                      widget.library.favorites
                          .where(
                            (b) => widget.library.meta(b)['group'] == group,
                          )
                          .toList(),
                    ),
                  ),
                for (final entry in editorials)
                  ListTile(
                    title: Text(entry.key),
                    subtitle: LocalizedText(
                      '{count} 部漫画',
                      arguments: {'count': entry.value.length},
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => openCollection(
                      entry.key,
                      entry.value,
                      path: snapshot.sectionPaths[entry.key],
                    ),
                  ),
                if (editorials.isEmpty && widget.library.groups.length <= 1)
                  const EmptyState(
                    icon: Icons.collections_bookmark_outlined,
                    title: '还没有书单',
                    message: '在书库整理收藏，创建自己的主题书单。',
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> chooseTopic(List<String> topics) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: RoomMotion.sheet(context),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in topics)
                ActionChip(
                  label: Text(tag),
                  onPressed: () => Navigator.pop(c, tag),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && result != null) setState(() => topic = result);
  }

  Widget nicheRow(Comic book, String origin) => BookLink(
    comic: book,
    web: widget.web,
    onOpen: widget.onOpen,
    builder: (cover, open) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        onTap: open,
        onLongPress: () => showDiscoveryInterest(context, widget.library, book),
        borderRadius: BorderRadius.circular(14),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(width: 62, height: 84, child: cover),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    book.tags.isNotEmpty
                        ? book.tags.take(2).join(' · ')
                        : origin,
                    style: small(context),
                  ),
                  const SizedBox(height: 4),
                  LocalizedText('当前榜单之外，换个口味', style: small(context)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    ),
  );

  Widget _sectionTitle(
    String title,
    String subtitle,
    VoidCallback? more, {
    String actionLabel = '查看全部',
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LocalizedText(
                title,
                style: const TextStyle(
                  fontSize: 18.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              LocalizedText(subtitle, style: small(context)),
            ],
          ),
        ),
        if (more != null)
          TextButton(
            key: ValueKey('collection-$title'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 30),
            ),
            onPressed: more,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LocalizedText(
                  actionLabel,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.chevron_right_rounded, size: 15),
              ],
            ),
          ),
      ],
    ),
  );
  Future<void> checkUpdates({bool failedOnly = false}) async {
    if (checking) return;
    setState(() => checking = true);
    final failed = await FollowChecker.check(
      widget.library,
      widget.source,
      failedOnly: failedOnly,
      active: () => mounted,
    );
    if (mounted) {
      setState(() => checking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: LocalizedText(
            failed > 0 ? '检查完成，$failed 部漫画暂时无法连接' : '追更检查完成',
          ),
        ),
      );
    }
  }
}

class _SpotlightCarousel extends StatefulWidget {
  const _SpotlightCarousel({
    required this.books,
    required this.itemBuilder,
  });

  final List<Comic> books;
  final Widget Function(Comic comic, int index, int total) itemBuilder;

  @override
  State<_SpotlightCarousel> createState() => _SpotlightCarouselState();
}

class _SpotlightCarouselState extends State<_SpotlightCarousel> {
  int _index = 0;

  void _step(int delta) {
    if (widget.books.length <= 1) return;
    HapticFeedback.selectionClick();
    setState(() {
      _index = (_index + delta) % widget.books.length;
      if (_index < 0) _index += widget.books.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.books.length;
    if (total == 0) return const SizedBox.shrink();
    final safeIndex = _index.clamp(0, total - 1);
    final scheme = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onHorizontalDragEnd: total > 1
              ? (details) {
                  final v = details.primaryVelocity ?? 0;
                  if (v < -220) {
                    _step(1);
                  } else if (v > 220) {
                    _step(-1);
                  }
                }
              : null,
          child: AnimatedSwitcher(
            duration: reduced ? Duration.zero : RoomMotion.page,
            switchInCurve: RoomMotion.ease,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, anim) => FadeTransition(
              opacity: anim,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(.04, 0),
                  end: Offset.zero,
                ).animate(anim),
                child: child,
              ),
            ),
            child: KeyedSubtree(
              key: ValueKey('${widget.books[safeIndex].path}-$safeIndex'),
              child: widget.itemBuilder(
                widget.books[safeIndex],
                safeIndex,
                total,
              ),
            ),
          ),
        ),
        if (total > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < total; i++)
                GestureDetector(
                  onTap: () {
                    if (i != safeIndex) {
                      HapticFeedback.selectionClick();
                      setState(() => _index = i);
                    }
                  },
                  child: AnimatedContainer(
                    duration: reduced ? Duration.zero : RoomMotion.feedback,
                    curve: RoomMotion.ease,
                    margin: const EdgeInsets.symmetric(horizontal: 3.5),
                    width: i == safeIndex ? 22 : 7,
                    height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      color: i == safeIndex
                          ? scheme.primary
                          : scheme.onSurface.withValues(alpha: .18),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}


class _DiscoveryShimmerSkeleton extends StatefulWidget {
  const _DiscoveryShimmerSkeleton();

  @override
  State<_DiscoveryShimmerSkeleton> createState() =>
      _DiscoveryShimmerSkeletonState();
}

class _DiscoveryShimmerSkeletonState extends State<_DiscoveryShimmerSkeleton>
    with SingleTickerProviderStateMixin {
  int _sweeps = 0;
  late final AnimationController _wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted && _sweeps < 3) {
        _sweeps++;
        _wave.forward(from: 0);
      }
    });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _wave.stop();
      _wave.value = .45;
    } else if (!_wave.isAnimating && _sweeps == 0) {
      _sweeps = 1;
      _wave.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final base = dark ? const Color(0xff1C1E25) : const Color(0xffEAE9E4);
    final highlight = dark ? const Color(0xff292C36) : const Color(0xffF7F6F3);

    Widget shimmerBox({
      double? width,
      required double height,
      double radius = 14,
    }) => AnimatedBuilder(
      animation: _wave,
      builder: (_, _) {
        final slide = -1.2 + _wave.value * 2.4;
        return Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment(slide - .6, -.35),
              end: Alignment(slide + .6, .35),
              colors: [base, highlight, base],
              stops: const [0, .5, 1],
            ),
          ),
        );
      },
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Editorial hero card skeleton
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: dark ? const Color(0xff181A20) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: scheme.onSurface.withValues(alpha: dark ? .08 : .055),
              width: .8,
            ),
          ),
          child: Row(
            children: [
              shimmerBox(width: 100, height: 138, radius: 11),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    shimmerBox(width: 68, height: 14, radius: 999),
                    const SizedBox(height: 12),
                    shimmerBox(height: 20, radius: 8),
                    const SizedBox(height: 8),
                    shimmerBox(width: 130, height: 14, radius: 7),
                    const SizedBox(height: 18),
                    shimmerBox(width: 92, height: 30, radius: 999),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        shimmerBox(width: 110, height: 18, radius: 8),
        const SizedBox(height: 12),
        Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    shimmerBox(height: 152, radius: 13),
                    const SizedBox(height: 8),
                    shimmerBox(height: 13, radius: 6),
                    const SizedBox(height: 5),
                    shimmerBox(width: 56, height: 11, radius: 5),
                  ],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
