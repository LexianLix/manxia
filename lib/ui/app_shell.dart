import 'room_design.dart';
import 'companion.dart';
import 'browse_chrome.dart';
import 'character_settings_page.dart';
import 'visible_listenable_builder.dart';
import 'localized_text.dart';
import 'room_motion.dart';
import 'dart:math' as math;
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/comic.dart';
import '../data/dm5_source.dart';
import '../data/source_hub.dart';
import '../data/shared_comic_link.dart';
import 'settings_page.dart';
import 'search_page.dart';
import 'scroll_arrival.dart';
import 'history_page.dart';
import '../data/follow_updates.dart';
import '../data/library.dart';
import '../data/reading_progress.dart';
import 'reader_page.dart';
import 'living_shelf.dart';
import 'discovery_page.dart';
import 'discovery_preferences_page.dart';
import 'glass_navigation.dart';
import 'retained_pages.dart';
import 'offline_page.dart';
import 'library_manager.dart';
import 'plugins_page.dart';
import 'personalization_settings.dart';
import 'book_link.dart';
import 'book_object.dart' show ComicCover;
import 'book_navigation.dart';
import 'detail_page.dart';
import 'collection_target.dart';
import 'content_handoff.dart';
import 'android_reading_widget.dart';
import 'reading_queue_page.dart';
import 'reading_stats_page.dart';
import 'room_home.dart';
import 'source_browser.dart';
import 'cabinet_shelf.dart';
import 'sliver_handoff.dart';
import 'materials.dart';
import 'manxia_motion_kit.dart';
import 'package:package_info_plus/package_info_plus.dart';

Color quiet(BuildContext c) =>
    Theme.of(c).colorScheme.onSurface.withValues(alpha: .65);
TextStyle small(BuildContext c) =>
    TextStyle(fontSize: 11, color: quiet(c), letterSpacing: .5);

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.library, required this.web});
  final Library library;
  final bool web;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  late int tab = widget.library
      .option<int>('startTab', defaultStartTab(widget.library))
      .clamp(0, roomDestinations.length - 1);
  String? shelfGroup;
  String shelfFilter = 'all';
  final shelfQuery = TextEditingController();
  final shelfScroll = ScrollController();
  bool shelfSearch = false;
  final browseChrome = BrowseChrome();
  bool opening = false;
  bool openingLicenses = false;
  ModalRoute<dynamic>? shelfPopupRoute;
  Timer? followTimer;
  bool foreground = true;
  static const sharedComics = MethodChannel('io.manxia/shared-comic');
  bool get receivesShares =>
      !widget.web && !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  Route<void>? sharedRoute;
  String? sharedPath;
  AndroidReadingWidget? readingWidget;
  Route<void>? continueRoute;
  String? continuingPath;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (receivesShares) {
      readingWidget = AndroidReadingWidget(
        widget.library,
        () => continueRecord,
        resumeFromWidget,
      );
      sharedComics.setMethodCallHandler((call) async {
        if (call.method == 'available') await openSharedComic();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          readingWidget?.start();
          unawaited(openSharedComic());
        }
      });
    }
  }

  Future<void> openSharedComic() async {
    String? text;
    try {
      text = await sharedComics.invokeMethod<String>('take');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    if (!mounted || text == null) return;
    final link = comicFromSharedText(text);
    if (link == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: LocalizedText('请分享动漫屋、Mangabz 或咚漫的漫画详情链接。')),
      );
      return;
    }
    if (sharedPath == link.path && sharedRoute?.isCurrent == true) return;
    final comic =
        widget.library.favorites
            .where((book) => book.path == link.path)
            .firstOrNull ??
        widget.library.record(link)?.comic ??
        link;
    final route = MaterialPageRoute<void>(
      builder: (_) => DetailPage(
        comic: comic,
        library: widget.library,
        source: source,
        web: widget.web,
      ),
    );
    sharedPath = comic.path;
    sharedRoute = route;
    updateRequest++;
    unawaited(Navigator.of(context).push<void>(route));
  }

  bool get canCheckUpdates =>
      mounted && foreground && (ModalRoute.of(context)?.isCurrent ?? true);
  void queueUpdates() {
    followTimer?.cancel();
    if (!canCheckUpdates ||
        widget.library.favorites.every((b) => b.sourceId == 'local')) {
      return;
    }
    followTimer = Timer(const Duration(milliseconds: 700), () {
      if (!canCheckUpdates) return;
      unawaited(
        FollowChecker.check(
          widget.library,
          source,
          onlyDue: true,
          active: () => canCheckUpdates,
        ).catchError((Object _) => 0),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    queueUpdates();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground) readingWidget?.refresh();
    queueUpdates();
  }

  Future<void> licenses() async {
    if (openingLicenses) return;
    openingLicenses = true;
    String? version;
    try {
      version = (await PackageInfo.fromPlatform().timeout(
        const Duration(seconds: 2),
      )).version;
    } catch (_) {
      // An unavailable metadata plugin must not prevent access to licenses.
    } finally {
      openingLicenses = false;
    }
    if (!mounted) return;
    showLicensePage(
      context: context,
      applicationName: '漫匣',
      applicationVersion: version,
    );
  }

  (String, Rect)? openingOrigin;
  final discoveryRequest = ValueNotifier<String?>(null);
  final atmosphere = ValueNotifier<Color>(const Color(0xffa9acb4));
  late final source = SourceHub(
    widget.library,
    gateway: widget.web ? Uri.base : null,
  );
  @override
  void dispose() {
    shelfQuery.dispose();
    shelfScroll.dispose();
    readingWidget?.dispose();
    if (receivesShares) sharedComics.setMethodCallHandler(null);
    followTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    browseChrome.dispose();
    atmosphere.dispose();
    discoveryRequest.dispose();
    source.close();
    super.dispose();
  }

  void navigate(int i) {
    if (tab == i) return;
    updateRequest++;
    browseChrome.expand();
    setState(() {
      tab = i;
    });
  }

  void showUpdates() {
    discoveryRequest.value = '更新';
    navigate(1);
  }

  Future<void> companionActions() async {
    ModalRoute<dynamic>? sheetRoute;
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: RoomMotion.sheet(context),
      builder: (c) {
        sheetRoute = ModalRoute.of(c);
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(c).height * .9,
          ),
          child: SingleChildScrollView(
            child: SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 16),
                  const CompanionPortrait(size: 88, expression: 'happy'),
                  for (final item in [
                    if (continueRecord != null)
                      ('continue', '继续阅读', Icons.menu_book_outlined),
                    ('discover', '去发现漫画', Icons.explore_outlined),
                    ('updates', '查看更新', Icons.notifications_none),
                    ('settings', '小夏与阅读伙伴', Icons.tune),
                  ])
                    ListTile(
                      leading: Icon(item.$3),
                      title: LocalizedText(item.$2),
                      onTap: () => Navigator.pop(c, item.$1),
                    ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        );
      },
    );
    // Wait for the sheet's reverse transition before opening another route.
    await sheetRoute?.completed;
    if (!mounted || action == null) return;
    switch (action) {
      case 'discover':
        navigate(1);
      case 'updates':
        showUpdates();
      case 'history':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(),
              body: BrowseEdges(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: _history(),
                ),
              ),
            ),
          ),
        );
      case 'settings':
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CharacterSettingsPage(library: widget.library),
          ),
        );
      case 'continue':
        final record = continueRecord;
        if (record != null) {
          await continueBook(record.comic);
        }
    }
  }

  Future<void> open(Comic c) async {
    final flightTag = BookLink.takeTag(context, c);
    if (opening) return;
    updateRequest++;
    opening = true;
    final origin = openingOrigin?.$1 == c.path ? openingOrigin?.$2 : null;
    openingOrigin = null;
    try {
      final route = comicDetailRoute(
        context,
        comic: c,
        library: widget.library,
        source: source,
        web: widget.web,
        flightTag: flightTag,
        origin: origin,
      );
      await Navigator.of(context).push(route);
      await route.completed;
    } finally {
      opening = false;
    }
  }

  Future<void> continueBook(Comic comic) async {
    if (opening) return;
    updateRequest++;
    final record = widget.library.shelfRecord(comic);
    if (record == null) return open(comic);
    final origin = openingOrigin?.$1 == comic.path ? openingOrigin?.$2 : null;
    openingOrigin = null;
    opening = true;
    try {
      await openReadingRecord(record, cover: comic, origin: origin);
    } finally {
      opening = false;
    }
  }

  void resumeFromWidget(String key) {
    final record = resumableRecords
        .where((entry) => AndroidReadingWidget.bookKey(entry.comic) == key)
        .firstOrNull;
    if (record == null ||
        (continuingPath == record.comic.path &&
            continueRoute?.isCurrent == true)) {
      return;
    }
    updateRequest++;
    unawaited(openReadingRecord(record));
  }

  Future<void> openReadingRecord(
    ReadingRecord record, {
    Comic? cover,
    Rect? origin,
  }) async {
    final route = comicResumeRoute(
      context,
      cover: cover ?? record.comic,
      origin: origin,
      library: widget.library,
      web: widget.web,
      reader: (_) => ReaderPage(
        comic: record.comic,
        chapter: Chapter(record.chapterPath, record.chapterTitle),
        library: widget.library,
        source: source,
        web: widget.web,
        initialPage: record.page,
        initialPosition: record.position,
      ),
    );
    continueRoute = route;
    continuingPath = record.comic.path;
    try {
      await Navigator.of(context).push<void>(route);
      await route.completed;
    } finally {
      if (identical(route, continueRoute)) {
        continueRoute = null;
        continuingPath = null;
      }
    }
  }

  int updateRequest = 0;
  Future<void> readUpdates(Comic comic) async {
    if (opening) return;
    final request = ++updateRequest;
    try {
      final detail = await source.detail(comic);
      if (!mounted || tab != 1 || request != updateRequest || opening) return;
      final unread = widget.library.unreadFollowChapters(detail);
      if (unread.isEmpty) {
        await open(comic);
        return;
      }
      opening = true;
      try {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ReaderPage(
              comic: detail.comic,
              chapter: unread.first,
              chapters: detail.chapters.reversed.toList(),
              initialPage: 0,
              library: widget.library,
              source: source,
              web: widget.web,
            ),
          ),
        );
      } finally {
        opening = false;
      }
    } catch (error) {
      if (mounted && tab == 1 && request == updateRequest && !opening) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: LocalizedText(friendlyError(error))));
        await open(comic);
      }
    }
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: widget.library,
    builder: (context, _) => LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1000;
        final compact = box.maxWidth < 600;
        final ids = navigationIds(widget.library);
        // Retain legacy/plugin start destinations without changing saved
        // navigation preferences. They leave the dock when the user switches.
        if (!ids.contains(tab)) ids.add(tab);
        return Scaffold(
          extendBody: true,
          body: Stack(
            children: [
              SafeArea(
                bottom: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1600),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (wide) _sidebar(ids),
                        Expanded(
                          child: Column(
                            children: [
                              Expanded(
                                child: NotificationListener<ScrollNotification>(
                                  onNotification: browseChrome.observe,
                                  child: RetainedPages(
                                    index: tab,
                                    order: ids,
                                    onSelected: navigate,
                                    animate: widget.library.motion,
                                    builder: (page) => page == 5
                                        ? PluginsPage(library: widget.library)
                                        : page == 7
                                        ? ReadingStatsPage(
                                            library: widget.library,
                                            source: source,
                                            web: widget.web,
                                          )
                                        : page == 4
                                        ? OfflinePage(
                                            library: widget.library,
                                            source: source,
                                            web: widget.web,
                                          )
                                        : page == 3
                                        ? SettingsPage(
                                            library: widget.library,
                                            source: source,
                                            web: widget.web,
                                          )
                                        : page == 1
                                        ? BrowseEdges(
                                            child: DiscoveryPage(
                                              key: ValueKey(
                                                widget.library.option<String>(
                                                  'source',
                                                  'dm5',
                                                ),
                                              ),
                                              library: widget.library,
                                              source: source,
                                              web: widget.web,
                                              scrollable: true,
                                              navigationRequest:
                                                  discoveryRequest,
                                              onOpen: open,
                                              onReadUpdate: readUpdates,
                                            ),
                                          )
                                        : page == 6 || page == 0
                                        ? _libraryScroll(compact, wide)
                                        : BrowseEdges(
                                            child: SingleChildScrollView(
                                              key: PageStorageKey(
                                                'reading-room-$page',
                                              ),
                                              padding: EdgeInsets.fromLTRB(
                                                compact ? 20 : 36,
                                                compact ? 12 : 24,
                                                compact ? 18 : 36,
                                                wide
                                                    ? 32
                                                    : 112 +
                                                          MediaQuery.viewPaddingOf(
                                                            context,
                                                          ).bottom,
                                              ),
                                              child: Center(
                                                child: ConstrainedBox(
                                                  constraints:
                                                      const BoxConstraints(
                                                        maxWidth: 1100,
                                                      ),
                                                  child: switch (page) {
                                                    0 => _shelf(compact),
                                                    2 => _history(),
                                                    _ =>
                                                      const SizedBox.shrink(),
                                                  },
                                                ),
                                              ),
                                            ),
                                          ),
                                  ),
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
            ],
          ),
          bottomNavigationBar: wide ? null : _dock(ids),
        );
      },
    ),
  );

  Widget _dock(List<int> ids) {
    final quality = widget.library.option<String>('quality', 'high') == 'high';
    final surface = Theme.of(context).colorScheme.surface;
    final dock = BrowseNavigation(
      chrome: browseChrome,
      anchors: {0: shelfAnchor(widget.library)},
      selectedIndex: math.max(0, ids.indexOf(tab)),
      destinations: ids
          .map((id) => roomDestinations[id])
          .toList(),
      onSelected: (index) => navigate(ids[index]),
      liquid: widget.library.option<bool>('liquidNavigation', true),
      highQuality: quality,
      haptics: widget.library.option<bool>('haptics', true),
      motion: widget.library.motion,
    );
    return Stack(
      alignment: Alignment.bottomCenter,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 88 + MediaQuery.viewPaddingOf(context).bottom,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    surface.withValues(alpha: 0),
                    surface.withValues(alpha: .72),
                    surface.withValues(alpha: .94),
                  ],
                  stops: const [0, .52, 1],
                ),
              ),
            ),
          ),
        ),
        dock,
      ],
    );
  }

  void openQueue() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => ReadingQueuePage(
        library: widget.library,
        web: widget.web,
        onOpen: open,
      ),
    ),
  );

  Widget homeCatalog() {
    final sourceId = source.selectedId;
    return BrowseEdges(
      child: LayoutBuilder(
        builder: (context, box) {
          final inset = box.maxWidth > 1172
              ? (box.maxWidth - 1100) / 2
              : box.maxWidth < 600
              ? 20.0
              : 36.0;
          return CustomScrollView(
            key: PageStorageKey('home-catalog-$sourceId'),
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
                        children: [
                          RoomHome(
                            library: widget.library,
                            web: widget.web,
                            resume: continueRecord,
                            onRead: continueBook,
                            onOpen: open,
                            onSettings: () => navigate(3),
                            onQueue: openQueue,
                            onUpdates: showUpdates,
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 26),
                            child: LocalizedText(
                              '全部漫画',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SourceBrowser(
                      key: ValueKey(sourceId),
                      cacheNamespace: 'home.$sourceId',
                      initialPath: sourceId == 'dm5' ? '/manhua-list/' : '/',
                      showFilters: false,
                      source: source,
                      library: widget.library,
                      web: widget.web,
                      onOpen: open,
                      sliver: true,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _sidebar(List<int> ids) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(right: BorderSide(color: Theme.of(context).dividerColor)),
    ),
    child: Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(0, 20, 0, 12),
          child: LocalizedText(
            '匣',
            style: TextStyle(fontFamily: 'ArchiveSerif', fontSize: 28),
          ),
        ),
        Expanded(
          child: NavigationRail(
            minWidth: 84,
            scrollable: true,
            backgroundColor: Colors.transparent,
            labelType: NavigationRailLabelType.all,
            selectedIndex: ids.indexOf(tab),
            onDestinationSelected: (index) => navigate(ids[index]),
            destinations: [
              for (final id in ids)
                NavigationRailDestination(
                  icon: Icon(
                    roomDestinations[id].icon,
                    key: id == 0 ? shelfAnchor(widget.library) : null,
                  ),
                  selectedIcon: Icon(
                    roomDestinations[id].activeIcon,
                    key: id == 0 ? shelfAnchor(widget.library) : null,
                  ),
                  label: LocalizedText(
                    id == 0 && ids.contains(6)
                        ? '书库'
                        : roomDestinations[id].label,
                  ),
                ),
            ],
          ),
        ),
        if (!ids.contains(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: IconButton(
              tooltip: translate('设置', Localizations.localeOf(context)),
              onPressed: () => navigate(3),
              icon: const Icon(Icons.settings_outlined, size: 21),
            ),
          ),
      ],
    ),
  );

  Future<void> manageShelf([Comic? selected]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => LibraryManager(
            library: widget.library,
            web: widget.web,
            onOpen: open,
            initialSelection: selected?.path,
          ),
        ),
      );

  Widget _shelf(bool compact) {
    final archived = widget.library.option<bool>('showArchived', false);
    final books = widget.library.books
        .where((b) => widget.library.archived(b) == archived)
        .toList();
    final resume = archived ? null : continueRecord;
    final updates = books
        .where((book) => widget.library.updates[book.path]?['changed'] == true)
        .length;
    return Column(
      key: const ValueKey('shelf-home'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RoomPageHeading(
          title: archived ? '归档书架' : '书架',
          actions: [
            IconButton(
              tooltip: translate('搜索漫画', Localizations.localeOf(context)),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ComicSearchPage(
                    library: widget.library,
                    source: source,
                    web: widget.web,
                    onOpen: open,
                  ),
                ),
              ),
              icon: const Icon(Icons.search, size: 21),
            ),
            PopupMenuButton<String>(
              popUpAnimationStyle: RoomMotion.sheet(context),
              tooltip: translate('整理书架', Localizations.localeOf(context)),
              icon: const Icon(Icons.more_horiz, size: 21),
              onSelected: (value) async {
                await shelfPopupRoute?.completed;
                if (!mounted) return;
                switch (value) {
                  case 'manage':
                    manageShelf();
                  case 'grid':
                    widget.library.setting('grid', !widget.library.grid);
                  case 'cabinet':
                    widget.library.setOption('shelfPresentation', 'cabinet');
                  case 'archive':
                    widget.library.setOption('showArchived', !archived);
                  case 'updates':
                    showUpdates();
                  case 'history':
                    Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: const RoomGlassBar(title: '阅读足迹'),
                          body: BrowseEdges(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(20),
                              child: _history(),
                            ),
                          ),
                        ),
                      ),
                    );
                  case 'companion':
                    companionActions();
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'manage',
                  child: Builder(
                    builder: (c) {
                      shelfPopupRoute = ModalRoute.of(c);
                      return const LocalizedText('整理收藏');
                    },
                  ),
                ),
                PopupMenuItem(
                  value: 'grid',
                  child: LocalizedText(
                    widget.library.grid ? '切换立体书架' : '切换封面网格',
                  ),
                ),
                const PopupMenuItem(
                  value: 'cabinet',
                  child: LocalizedText('3D 书柜'),
                ),
                PopupMenuItem(
                  value: 'archive',
                  child: LocalizedText(archived ? '返回未归档收藏' : '查看已归档'),
                ),
                const PopupMenuItem(
                  value: 'updates',
                  child: LocalizedText('查看更新'),
                ),
                const PopupMenuItem(
                  value: 'history',
                  child: LocalizedText('阅读足迹'),
                ),
                if (CompanionScope.maybeOf(context)?.active == true)
                  const PopupMenuItem(
                    value: 'companion',
                    child: LocalizedText('小夏与阅读伙伴'),
                  ),
              ],
            ),
          ],
        ),
        if (!archived) _readingDesk(resume),
        if (books.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 21, bottom: 6),
            child: Row(
              children: [
                Expanded(
                  child: LocalizedText(
                    '收藏',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (updates > 0)
                  TextButton(
                    onPressed: showUpdates,
                    child: LocalizedText(
                      '有更新 {count}',
                      arguments: {'count': updates},
                    ),
                  ),
              ],
            ),
          )
        else
          const SizedBox(height: 16),
        ContentHandoff(
          child: books.isEmpty
              ? Padding(
                  key: const ValueKey('empty-shelf'),
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: EmptyState(
                    icon: Icons.auto_stories_outlined,
                    title: archived
                        ? '归档书架暂时没有漫画'
                        : widget.library.favorites.isNotEmpty
                        ? '故事已收进归档书架'
                        : '书架，等你放上第一本漫画',
                    message: archived || widget.library.favorites.isNotEmpty
                        ? '在整理菜单切换书架，或恢复已归档收藏。'
                        : '搜索喜欢的漫画，加入收藏后在这里继续阅读。',
                    action: archived || widget.library.favorites.isNotEmpty
                        ? () => widget.library.setOption(
                            'showArchived',
                            !archived,
                          )
                        : () => navigate(1),
                    actionLabel: archived || widget.library.favorites.isNotEmpty
                        ? '切换书架'
                        : '发现漫画',
                  ),
                )
              : widget.library.grid
              ? ComicGrid(
                  key: const ValueKey('grid-shelf'),
                  books: books,
                  library: widget.library,
                  web: widget.web,
                  onOpen: open,
                  onManage: manageShelf,
                )
              : LivingShelf(
                  key: const ValueKey('living-shelf'),
                  books: books,
                  library: widget.library,
                  web: widget.web,
                  onOpen: open,
                  onManage: manageShelf,
                  showOpenAction: false,
                  showCollectionAction: false,
                  compactOrbit: compact && resume != null,
                  onAmbientColor: (color) {
                    if (mounted) atmosphere.value = color;
                  },
                  onBookOrigin: (comic, rect) =>
                      openingOrigin = (comic.path, rect),
                ),
        ),
      ],
    );
  }

  Widget _libraryScroll(bool compact, bool wide) => BrowseEdges(
    child: LayoutBuilder(
      builder: (context, box) {
        final inset = math.max(
          compact ? 18.0 : 36.0,
          (box.maxWidth - 1180) / 2,
        );
        return CustomScrollView(
          key: const PageStorageKey('spine-library'),
          controller: shelfScroll,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                inset,
                compact ? 12 : 22,
                inset,
                wide ? 26 : 84 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              sliver: _libraryView(box.maxWidth - inset * 2),
            ),
          ],
        );
      },
    ),
  );

  Widget _freshReleasesStrip(List<Comic> books) {
    if (books.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final library = widget.library;
    final updated = books
        .where((b) => library.updates[b.path]?['changed'] == true)
        .toList();
    final recent = books
        .where((b) => library.updates[b.path]?['changed'] != true)
        .take(math.max(0, 8 - updated.length))
        .toList();
    final items = [...updated, ...recent];
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              LocalizedText(
                updated.isNotEmpty ? '追更速递' : '最近常看',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                  letterSpacing: .3,
                ),
              ),
              if (updated.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${updated.length} 话更新',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(
          key: const ValueKey('fresh-releases-strip'),
          height: 86,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, i) {
              final book = items[i];
              final isNew = library.updates[book.path]?['changed'] == true;
              return Builder(
                builder: (itemContext) => GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    final box = itemContext.findRenderObject() as RenderBox?;
                    if (box != null && box.hasSize) {
                      openingOrigin = (
                        book.path,
                        box.localToGlobal(Offset.zero) & box.size,
                      );
                    }
                    if (isNew) {
                      open(book);
                    } else {
                      continueBook(book);
                    }
                  },
                  onLongPress: () => open(book),
                  child: SizedBox(
                  width: 64,
                  child: Column(
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: isNew
                                  ? const LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        Color(0xffFF6B57),
                                        Color(0xffE5483F),
                                        Color(0xffC62828),
                                      ],
                                    )
                                  : null,
                              border: isNew
                                  ? null
                                  : Border.all(
                                      color: scheme.onSurface.withValues(
                                        alpha: dark ? .16 : .12,
                                      ),
                                      width: 1.2,
                                    ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: scheme.surface,
                              ),
                              child: ClipOval(
                                child: ComicCover(
                                  book,
                                  web: widget.web,
                                  cacheWidth: 160,
                                ),
                              ),
                            ),
                          ),
                          if (isNew)
                            Positioned(
                              right: -2,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: scheme.surface,
                                    width: 1.6,
                                  ),
                                ),
                                child: const LocalizedText(
                                  '新',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        book.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isNew ? FontWeight.w700 : FontWeight.w500,
                          color: scheme.onSurface.withValues(
                            alpha: isNew ? 1 : .78,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _libraryView(double width) {
    final library = widget.library;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final books = library.books.where((b) => !library.archived(b)).toList();
    final savedLayout = library.option<String>('shelfPresentation', 'grid');
    final layout = savedLayout == 'cabinet' ? 'cabinet' : 'grid';
    final query = shelfQuery.text.trim().toLowerCase();
    final visible = query.isEmpty
        ? books
        : books
              .where(
                (book) =>
                    '${book.title} ${book.author}'.toLowerCase().contains(query),
              )
              .toList();

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: LocalizedText(
                      '漫匣',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineLarge?.copyWith(
                        fontFamily: 'ArchiveSerif',
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.5,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: translate(
                      '搜索漫画',
                      Localizations.localeOf(context),
                    ),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ComicSearchPage(
                          library: library,
                          source: source,
                          web: widget.web,
                          onOpen: open,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.search_rounded, size: 23),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _freshReleasesStrip(books),
              RoomHome(
                library: library,
                web: widget.web,
                resume: continueRecord,
                onRead: continueBook,
                onOpen: open,
                onSettings: () => navigate(3),
                onQueue: openQueue,
                onUpdates: showUpdates,
                onDiscover: () => navigate(1),
                onBookOrigin: (comic, rect) =>
                    openingOrigin = (comic.path, rect),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  LocalizedText(
                    '我的藏书',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 19,
                    ),
                  ),
                  if (books.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.onSurface.withValues(
                          alpha: dark ? .10 : .06,
                        ),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: ManxiaOdometerText(
                        '${books.length}',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  if (books.isNotEmpty) ...[
                    SizedBox(
                      width: 146,
                      child: ManxiaLensTabs<String>(
                        key: const ValueKey('shelf-view-switch'),
                        expand: true,
                        value: layout,
                        labels: const {'grid': '大封面', 'cabinet': '3D 书脊'},
                        onChanged: (next) =>
                            library.setOption('shelfPresentation', next),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: translate(
                        '在书架中搜索',
                        Localizations.localeOf(context),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() {
                        shelfSearch = !shelfSearch;
                        if (!shelfSearch) shelfQuery.clear();
                      }),
                      icon: Icon(
                        shelfSearch
                            ? Icons.close_rounded
                            : Icons.filter_alt_outlined,
                        size: 20,
                      ),
                    ),
                  ],
                ],
              ),
              if (shelfSearch)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextField(
                    controller: shelfQuery,
                    autofocus: true,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: dark ? const Color(0xff181A20) : Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(
                          color: scheme.onSurface.withValues(alpha: .10),
                        ),
                      ),
                      prefixIcon: const Icon(Icons.search, size: 19),
                      hint: const LocalizedText('在书架中搜索'),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
            ],
          ),
        ),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 42),
              child: EmptyState(
                icon: Icons.auto_stories_outlined,
                title: books.isEmpty ? '书库暂无漫画' : '没有符合条件的漫画',
                message: books.isEmpty
                    ? '去「发现」挑一本心仪的作品，收藏后会安静陈列在这里。'
                    : '',
                action: books.isEmpty
                    ? () => navigate(1)
                    : () => setState(() {
                        shelfQuery.clear();
                        shelfSearch = false;
                      }),
                actionLabel: books.isEmpty ? '发现漫画' : '清除筛选',
              ),
            ),
          )
        else
          SliverHandoff(
            identity: layout,
            animate: widget.library.motion,
            sliver: layout == 'cabinet'
                ? CabinetShelf(
                    key: const ValueKey('cabinet-shelf'),
                    width: width,
                    books: visible,
                    library: library,
                    web: widget.web,
                    onOpen: open,
                  )
                : ComicGrid(
                    key: const ValueKey('grid-shelf'),
                    sliver: true,
                    books: visible,
                    library: library,
                    web: widget.web,
                    onOpen: open,
                    onManage: showCoverActions,
                    minItemWidth: 108,
                  ),
          ),
      ],
    );
  }

  Future<void> showCoverActions(Comic comic) async {
    ModalRoute<dynamic>? sheet;
    final action = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      sheetAnimationStyle: RoomMotion.sheet(context),
      builder: (context) {
        sheet = ModalRoute.of(context);
        return SafeArea(
          top: false,
          child: MilkGlass(
            radius: 26,
            role: GlassRole.floating,
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(
                    comic.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (widget.library.record(comic) != null)
                  ListTile(
                    leading: const Icon(Icons.play_arrow),
                    title: const LocalizedText('继续阅读'),
                    onTap: () => Navigator.pop(context, 0),
                  ),
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const LocalizedText('漫画详情'),
                  onTap: () => Navigator.pop(context, 1),
                ),
                ListTile(
                  leading: const Icon(Icons.bookmark_remove_outlined),
                  title: const LocalizedText('移出书架'),
                  onTap: () => Navigator.pop(context, 2),
                ),
              ],
            ),
          ),
        );
      },
    );
    await sheet?.completed;
    if (!mounted) return;
    switch (action) {
      case 0:
        continueBook(comic);
      case 1:
        open(comic);
      case 2:
        await widget.library.toggle(comic);
    }
  }

  Widget _readingDesk(ReadingRecord? resume) {
    final queue = widget.library.readingQueue.books;
    final next = queue.firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        children: [
          if (resume != null) ...[
            _resumeCard(resume),
            const SizedBox(height: 10),
          ],
          RoomGroupedSection(
            children: [
              ListTile(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                leading: const Icon(Icons.playlist_play_rounded, size: 22),
                title: const LocalizedText('待读队列'),
                subtitle: next == null
                    ? null
                    : Text(
                        next.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (queue.isNotEmpty) Text('${queue.length}'),
                    const Icon(Icons.chevron_right, size: 20),
                  ],
                ),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ReadingQueuePage(
                      library: widget.library,
                      web: widget.web,
                      onOpen: open,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _resumeCard(ReadingRecord record) {
    return RoomCoverPanel(
      key: const ValueKey('shelf-resume'),
      onTap: () => continueBook(record.comic),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SizedBox(
              width: 59,
              height: 80,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: ComicCover(
                  record.comic,
                  web: widget.web,
                  cacheWidth: 160,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LocalizedText(
                    '继续阅读',
                    style: small(
                      context,
                    ).copyWith(color: Theme.of(context).colorScheme.primary),
                  ),
                  Text(
                    record.comic.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  LocalizedText(
                    record.total > 0
                        ? '{chapter} · 第 {page} / {total} 页'
                        : record.chapterTitle,
                    arguments: {
                      'chapter': record.chapterTitle,
                      'page': record.page + 1,
                      'total': record.total,
                    },
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small(context),
                  ),
                  if (record.total > 0) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: ExcludeSemantics(
                        child: LinearProgressIndicator(
                          value: ((record.page + 1) / record.total).clamp(
                            0.0,
                            1.0,
                          ),
                          minHeight: 3,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(Icons.arrow_forward, size: 19),
            ),
          ],
        ),
      ),
    );
  }

  Iterable<ReadingRecord> get resumableRecords => widget.library.history.where(
    (r) =>
        !widget.library.archived(r.comic) &&
        widget.library.meta(r.comic)['status'] != '已读',
  );
  ReadingRecord? get continueRecord => resumableRecords.firstOrNull;
  Widget _history() =>
      HistoryPage(library: widget.library, source: source, web: widget.web);
}

String friendlyError(Object? error) {
  if (error is SourceException) return error.message;
  return '网络连接暂时不可用，请检查网络后重试。';
}

class ComicGrid extends StatelessWidget {
  const ComicGrid({
    super.key,
    required this.books,
    required this.web,
    required this.onOpen,
    this.minItemWidth = 104,
    this.sliver = false,
    this.itemArrival,
    this.arrivingFrom = 0,
    this.library,
    this.discoveryActions = false,
    this.sourceLabels = const {},
    this.onManage,
    this.horizontal = false,
  });
  final Map<String, String> sourceLabels;
  final bool discoveryActions;
  final List<Comic> books;
  final Library? library;
  final bool web, sliver, horizontal;
  final double minItemWidth;
  final Animation<double>? itemArrival;
  final int arrivingFrom;
  final ValueChanged<Comic> onOpen;
  final ValueChanged<Comic>? onManage;
  SliverGridDelegateWithFixedCrossAxisCount delegate(
    BuildContext context,
    double width,
  ) {
    final columns = math.max(2, (width / minItemWidth).floor());
    final itemWidth = (width - 12 * (columns - 1)) / columns;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      mainAxisSpacing: 18,
      crossAxisSpacing: 12,
      mainAxisExtent: itemWidth * 1.4 + labelHeight(context),
    );
  }

  double labelHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(13) * 2.8 + 16;
  @override
  Widget build(BuildContext context) => horizontal
      ? LayoutBuilder(
          builder: (context, box) {
            final width = (box.maxWidth * .36).clamp(116.0, 158.0);
            return SizedBox(
              height: width * 1.4 + labelHeight(context) + 5,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(bottom: 5),
                itemCount: books.length,
                separatorBuilder: (_, _) => const SizedBox(width: 16),
                itemBuilder: (context, i) =>
                    SizedBox(width: width, child: item(context, i)),
              ),
            );
          },
        )
      : sliver
      ? SliverLayoutBuilder(
          builder: (context, constraints) => SliverGrid(
            delegate: SliverChildBuilderDelegate(
              item,
              childCount: books.length,
            ),
            gridDelegate: delegate(context, constraints.crossAxisExtent),
          ),
        )
      : LayoutBuilder(
          builder: (context, box) => GridView.builder(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: books.length,
            gridDelegate: delegate(context, box.maxWidth),
            itemBuilder: item,
          ),
        );
  Widget item(BuildContext context, int i) {
    final comic = books[i];
    final child = BookLink(
      key: ValueKey('${comic.sourceId}/${comic.path}/$i'),
      comic: comic,
      web: web,
      onOpen: onOpen,
      builder: (cover, open) => InkWell(
        onTap: open,
        onLongPress: onManage != null
            ? () => onManage!(comic)
            : discoveryActions && library != null
            ? () => showDiscoveryInterest(context, library!, comic)
            : null,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Builder(
                builder: (context) {
                  final scheme = Theme.of(context).colorScheme;
                  final dark = scheme.brightness == Brightness.dark;
                  final rec = library?.record(comic);
                  final progress = rec != null && rec.total > 0
                      ? ((rec.page + 1) / rec.total).clamp(0.0, 1.0)
                      : 0.0;
                  final hasUpdate =
                      library?.updates[comic.path]?['changed'] == true;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: scheme.onSurface.withValues(
                          alpha: dark ? .10 : .07,
                        ),
                        width: .6,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(11),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          cover,
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: 8,
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.black.withValues(alpha: .22),
                                      Colors.white.withValues(alpha: .08),
                                      Colors.transparent,
                                    ],
                                    stops: const [0, .35, 1],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (hasUpdate)
                            Positioned(
                              top: 8,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(999),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: .25,
                                      ),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                                child: const LocalizedText(
                                  '新',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          if (progress > 0)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 3,
                                color: scheme.primary,
                                backgroundColor: Colors.black.withValues(
                                  alpha: .28,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            LocalizedText(
              comic.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 5),
            LocalizedText(
              sourceLabels[comic.sourceId] ??
                  (library?.sourceStatus(comic)?['kind'] == 'copyright'
                      ? '当前源无版权'
                      : library?.sourceStatus(comic)?['kind'] == 'missing'
                      ? '入口已失效'
                      : library?.updates[comic.path]?['changed'] == true
                      ? '有更新 · {chapter}'
                      : library?.chapterCount(comic) != null
                      ? '{read} / {count} 章已读'
                      : comic.latest.isEmpty && comic.author.isNotEmpty
                      ? comic.author
                      : comic.latest.isEmpty
                      ? comic.sourceId == 'dm5'
                            ? '动漫屋'
                            : comic.sourceId == 'local'
                            ? '本地漫画'
                            : '漫画'
                      : comic.latest),
              arguments: {
                'read': library?.readChapterCount(comic) ?? 0,
                'count': library?.chapterCount(comic) ?? 0,
                'chapter':
                    library?.updates[comic.path]?['latest'] as String? ??
                    comic.latest,
              },
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: small(context),
            ),
          ],
        ),
      ),
    );
    final arrival = itemArrival;
    if (arrival == null) {
      return ScrollArrival(
        identity: '${comic.sourceId}/${comic.path}',
        child: child,
      );
    }
    return AnimatedBuilder(
      animation: arrival,
      child: child,
      builder: (context, child) {
        final t = i < arrivingFrom || MediaQuery.disableAnimationsOf(context)
            ? 1.0
            : Interval(
                ((i - arrivingFrom) % 4) * .055,
                1,
                curve: RoomMotion.ease,
              ).transform(arrival.value);
        return IgnorePointer(
          ignoring: t < .5,
          child: ExcludeSemantics(
            excluding: t < .5,
            child: Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, 10 * (1 - t)),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.actionLabel = '重试',
    this.expression = 'idle',
  });
  final IconData icon;
  final String title, message, actionLabel, expression;
  final VoidCallback? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      child: Column(
        children: [
          if (CompanionScope.maybeOf(context)?.active == true)
            CompanionPortrait(
              expression: expression,
              size: CompanionScope.maybeOf(context)!.preferences.portraitSize,
            )
          else
            Icon(icon, size: 30, color: quiet(context)),
          const SizedBox(height: 16),
          LocalizedText(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: LocalizedText(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.8,
                color: quiet(context),
              ),
            ),
          ),
          if (action != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: action,
              child: LocalizedText(actionLabel),
            ),
          ],
        ],
      ),
    ),
  );
}
