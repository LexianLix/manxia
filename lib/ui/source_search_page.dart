import 'package:flutter/material.dart';
import '../data/comic.dart';
import '../data/library.dart';
import '../data/source_hub.dart';
import 'advanced_settings.dart';
import 'app_shell.dart' show ComicGrid, EmptyState, friendlyError, small;
import 'content_handoff.dart';
import 'book_navigation.dart';
import 'book_link.dart';
import 'localized_text.dart';
import 'reader_page.dart';
import 'chapter_match_page.dart';
import '../data/chapter_matching.dart';

Future<void> showSourceRecovery(
  BuildContext context, {
  required Comic comic,
  required Library library,
  required SourceHub source,
  required bool web,
  ReadingRecord? resumeFrom,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (searchContext) => SourceSearchPage(
      comic: comic,
      library: library,
      source: source,
      web: web,
      resumeFrom: resumeFrom,
      searchAllOnEntry: true,
      onOpen: (book) async {
        await Navigator.of(searchContext).push(
          comicDetailRoute(
            searchContext,
            comic: book,
            library: library,
            source: source,
            web: web,
            flightTag: BookLink.takeTag(searchContext, book),
          ),
        );
      },
      onResume: (detail, chapter) async {
        BookLink.takeTag(searchContext, detail.comic);
        await Navigator.of(searchContext).push<void>(
          MaterialPageRoute(
            builder: (_) => ReaderPage(
              comic: detail.comic,
              chapter: chapter,
              chapters: detail.chapters,
              library: library,
              source: source,
              web: web,
              initialPage: 0,
            ),
          ),
        );
      },
    ),
  ),
);

Future<void> showLinkedSources(
  BuildContext context, {
  required Comic comic,
  required Library library,
  required SourceHub source,
  required bool web,
  ReadingRecord? resumeFrom,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => _LinkedSourcesPage(
      comic: comic,
      library: library,
      source: source,
      web: web,
      resumeFrom: resumeFrom,
    ),
  ),
);

/// User-selected lookups preserve source identities. No automatic replacement
/// of a favorite or its reading record, and no unconfigured remote sources.
class SourceSearchPage extends StatefulWidget {
  const SourceSearchPage({
    super.key,
    required this.comic,
    required this.library,
    required this.source,
    required this.web,
    required this.onOpen,
    this.resumeFrom,
    this.onResume,
    this.searchAllOnEntry = false,
    this.onLink,
  });
  final Comic comic;
  final Library library;
  final SourceHub source;
  final bool web;
  final Future<void> Function(Comic) onOpen;
  final ReadingRecord? resumeFrom;
  final Future<void> Function(ComicDetail, Chapter)? onResume;
  final bool searchAllOnEntry;
  final Future<void> Function(Comic)? onLink;
  @override
  State<SourceSearchPage> createState() => _SourceSearchPageState();
}

class _SourceSearchPageState extends State<SourceSearchPage> {
  late final input = TextEditingController(text: widget.comic.title);
  String? selected, error;
  String resultSource = '', resultQuery = '';
  String? resultId;
  bool allSources = false;
  List<String> failedSources = [];
  List<Comic>? results;
  bool busy = false, opening = false, configuring = false;
  int request = 0, revision = 0;
  Map<String, String> get sources => {
    for (final source in widget.source.sourceNames.entries)
      if (source.key != widget.comic.sourceId) source.key: source.value,
  };
  String? get active =>
      sources.containsKey(selected) ? selected : sources.keys.firstOrNull;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && active != null) {
        search(acrossSources: widget.searchAllOnEntry && sources.length > 1);
      }
    });
  }

  Future<void> search({bool? acrossSources}) async {
    if (opening) return;
    final id = active, query = input.text.trim();
    if (id == null || query.isEmpty) return;
    final available = sources;
    final all = acrossSources ?? allSources;
    final ids = all ? available.keys.toList() : [id];
    final generation = ++request;
    setState(() {
      busy = true;
      error = null;
      failedSources = [];
      allSources = all;
    });
    var received = false;
    void accept(SourceSearchResult batch) {
      if (!mounted || generation != request) return;
      final failures = batch.failures;
      final stillEnabled = sources;
      final unique = <String, Comic>{
        for (final book in batch.books)
          if (stillEnabled.containsKey(book.sourceId))
            '${book.sourceId}/${book.path}': book,
      }.values.toList();
      if (all) {
        final title = chapterName(query),
            author = chapterName(widget.comic.author);
        int score(Comic book) {
          final name = chapterName(book.title);
          return (name == title
                  ? 100
                  : name.contains(title)
                  ? 60
                  : 0) +
              (author.isNotEmpty && chapterName(book.author) == author
                  ? 15
                  : 0);
        }

        unique.sort((a, b) {
          final byMatch = score(b).compareTo(score(a));
          if (byMatch != 0) return byMatch;
          final byTitle = a.title.compareTo(b.title);
          return byTitle == 0 ? a.sourceId.compareTo(b.sourceId) : byTitle;
        });
      }
      setState(() {
        if (received) {
          final byId = {
            for (final comic in unique)
              '${comic.sourceId}/${comic.path}': comic,
          };
          results = [
            for (final comic in results ?? <Comic>[])
              if (byId.containsKey('${comic.sourceId}/${comic.path}'))
                byId.remove('${comic.sourceId}/${comic.path}')!,
            ...byId.values,
          ].take(80).toList();
        } else {
          results = unique.take(80).toList();
          revision++;
        }
        received = true;
        resultQuery = query;
        resultSource = all ? '所有已启用书源' : available[id]!;
        resultId = all ? null : id;
        failedSources = failures.keys.map((key) => available[key]!).toList();
        if (failures.length == ids.length) {
          error = friendlyError(failures.values.first);
        }
      });
    }

    try {
      final batch = await widget.source.searchAcross(
        ids,
        query,
        isCurrent: () => mounted && generation == request,
        onProgress: accept,
      );
      accept(batch);
    } catch (e) {
      if (mounted && generation == request) {
        setState(() => error = friendlyError(e));
      }
    } finally {
      if (mounted && generation == request) setState(() => busy = false);
    }
  }

  Future<void> configure() async {
    if (configuring) return;
    configuring = true;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const LocalizedText('漫画源设置')),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: AdvancedSettings(
                  library: widget.library,
                  source: widget.source,
                  web: widget.web,
                  sourceOnly: true,
                ),
              ),
            ),
          ),
        ),
      );
    } finally {
      configuring = false;
    }
  }

  Future<void> open(Comic comic) async {
    if (opening) return;
    setState(() {
      opening = true;
      error = null;
    });
    try {
      final link = widget.onLink;
      if (link != null) {
        BookLink.takeTag(context, comic);
        await link(comic);
        return;
      }
      final prior = widget.resumeFrom ?? widget.library.record(widget.comic);
      if (prior != null) {
        final detail = await widget.source.detail(comic);
        if (!mounted) return;
        final choice = await Navigator.push<Object>(
          context,
          MaterialPageRoute(
            builder: (_) => ChapterMatchPage(record: prior, detail: detail),
          ),
        );
        if (choice == null || !mounted) return;
        if (choice is Chapter) {
          final resume = widget.onResume;
          if (resume != null) {
            await resume(detail, choice);
            return;
          }
          await widget.library.save(
            ReadingRecord(
              comic: comic,
              chapterPath: choice.path,
              chapterTitle: choice.title,
              page: 0,
              total: 0,
              updatedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
        }
      }
      await widget.onOpen(comic);
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  void dispose() {
    request++;
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: LocalizedText(widget.onLink == null ? '换源查找' : '查找关联书源'),
      actions: [
        IconButton(
          tooltip: '漫画源设置',
          onPressed: configure,
          icon: const Icon(Icons.tune),
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final choices = sources;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(26, 16, 26, 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LocalizedText(
                      '在其他书源中寻找',
                      style: TextStyle(fontSize: 22),
                    ),
                    const SizedBox(height: 10),
                    LocalizedText(
                      '按漫画名搜索，确认版本后再打开。原来的收藏与阅读位置会保留。',
                      style: small(context),
                    ),
                    const SizedBox(height: 24),
                    TextField(
                      enabled: !opening,
                      controller: input,
                      onSubmitted: (_) => search(),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        label: const LocalizedText('漫画名'),
                        suffixIcon: IconButton(
                          tooltip: '搜索这个书源',
                          onPressed: active == null || opening ? null : search,
                          icon: const Icon(Icons.search),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (choices.isEmpty)
                      EmptyState(
                        icon: Icons.extension_outlined,
                        title: '还没有其他漫画源',
                        message: '添加你自己的漫画源，或在插件页启用书源扩展。也可以从离线页导入本地漫画。',
                        action: configure,
                        actionLabel: '配置漫画源',
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final choice in choices.entries)
                            ChoiceChip(
                              label: Text(choice.value),
                              selected: !allSources && active == choice.key,
                              onSelected: opening
                                  ? null
                                  : (_) {
                                      setState(() => selected = choice.key);
                                      search(acrossSources: false);
                                    },
                            ),
                          if (choices.length > 1)
                            ActionChip(
                              avatar: const Icon(
                                Icons.travel_explore,
                                size: 17,
                              ),
                              label: const LocalizedText('搜索全部书源'),
                              onPressed: opening || busy
                                  ? null
                                  : () => search(acrossSources: true),
                            ),
                        ],
                      ),
                    ContentHandoff(
                      child: busy || opening
                          ? const Padding(
                              key: ValueKey('source-search-busy'),
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: LinearProgressIndicator(minHeight: 2),
                            )
                          : const SizedBox.shrink(
                              key: ValueKey('source-search-idle'),
                            ),
                    ),
                    ContentHandoff(
                      child: error == null
                          ? const SizedBox.shrink(
                              key: ValueKey('no-search-error'),
                            )
                          : Padding(
                              key: const ValueKey('source-search-error'),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  LocalizedText(error!, style: small(context)),
                                  TextButton.icon(
                                    onPressed: busy ? null : search,
                                    icon: const Icon(Icons.refresh, size: 16),
                                    label: const LocalizedText('重试搜索'),
                                  ),
                                ],
                              ),
                            ),
                    ),
                    if (failedSources.isNotEmpty && error == null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: LocalizedText(
                          '部分书源失败：{sources}',
                          arguments: {'sources': failedSources.join('、')},
                          style: small(context),
                        ),
                      ),
                    if (results != null &&
                        (resultId == null ||
                            choices.containsKey(resultId))) ...[
                      const SizedBox(height: 16),
                      LocalizedText(
                        '{source} · {count} 部',
                        arguments: {
                          'source': translate(
                            resultSource,
                            Localizations.localeOf(context),
                          ),
                          'count': results!.length,
                        },
                        style: small(context),
                      ),
                      const SizedBox(height: 16),
                      IgnorePointer(
                        ignoring:
                            opening || busy && resultQuery != input.text.trim(),
                        child: AnimatedOpacity(
                          opacity:
                              opening ||
                                  busy && resultQuery != input.text.trim()
                              ? .55
                              : 1,
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 180),
                          child: ContentHandoff(
                            child: results!.isEmpty && busy
                                ? const SizedBox.shrink(
                                    key: ValueKey('source-search-pending'),
                                  )
                                : results!.isEmpty
                                ? const EmptyState(
                                    key: ValueKey('no-source-matches'),
                                    icon: Icons.search_off,
                                    title: '这个书源没有找到匹配漫画',
                                    message: '试试别名，或选择其他书源。',
                                  )
                                : ComicGrid(
                                    key: ValueKey(revision),
                                    books: results!
                                        .where(
                                          (comic) => choices.containsKey(
                                            comic.sourceId,
                                          ),
                                        )
                                        .toList(),
                                    web: widget.web,
                                    onOpen: open,
                                    sourceLabels: choices,
                                  ),
                          ),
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
    ),
  );
}

class _LinkedSourcesPage extends StatefulWidget {
  const _LinkedSourcesPage({
    required this.comic,
    required this.library,
    required this.source,
    required this.web,
    this.resumeFrom,
  });
  final Comic comic;
  final Library library;
  final SourceHub source;
  final bool web;
  final ReadingRecord? resumeFrom;

  @override
  State<_LinkedSourcesPage> createState() => _LinkedSourcesPageState();
}

class _LinkedSourcesPageState extends State<_LinkedSourcesPage> {
  final errors = <String, String>{};
  String? checking;
  String name(Comic book) =>
      widget.source.sourceNames[book.sourceId] ??
      (book.sourceId == 'local' ? '本地漫画' : book.sourceId);

  Future<void> add() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (searchContext) => SourceSearchPage(
        comic: widget.comic,
        library: widget.library,
        source: widget.source,
        web: widget.web,
        searchAllOnEntry: true,
        onOpen: (_) async {},
        onLink: (book) async {
          final confirm = await showDialog<bool>(
            context: searchContext,
            builder: (dialog) => AlertDialog(
              title: const LocalizedText('关联为同一部漫画？'),
              content: Text(
                '${widget.comic.title}\n${book.title} · ${name(book)}',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialog, false),
                  child: const LocalizedText('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const LocalizedText('关联书源'),
                ),
              ],
            ),
          );
          if (confirm != true || !searchContext.mounted) return;
          if (book.path == widget.comic.path ||
              !await widget.library.linkEdition(widget.comic, book)) {
            if (searchContext.mounted) {
              ScaffoldMessenger.of(searchContext).showSnackBar(
                const SnackBar(content: LocalizedText('无法关联，请检查作品是否已属于其他来源组。')),
              );
            }
            return;
          }
          if (searchContext.mounted) Navigator.pop(searchContext);
        },
      ),
    ),
  );

  Future<void> open(Comic book, {bool matchCurrent = false}) async {
    if (checking != null) return;
    setState(() {
      checking = book.path;
      errors.remove(book.path);
    });
    try {
      final detail = await widget.source.detail(book);
      if (!mounted) return;
      if (detail.chapters.isEmpty) {
        setState(() => errors[book.path] = '暂无章节');
        return;
      }
      final saved = widget.library.record(book);
      final chapter = saved == null || matchCurrent
          ? null
          : detail.chapters
                .where((chapter) => chapter.path == saved.chapterPath)
                .firstOrNull;
      Chapter? target = chapter;
      final prior =
          widget.resumeFrom ?? widget.library.record(widget.comic) ?? saved;
      if (target == null && prior != null) {
        final confirmed = await Navigator.of(context).push<Object>(
          MaterialPageRoute(
            builder: (_) => ChapterMatchPage(record: prior, detail: detail),
          ),
        );
        if (!mounted || confirmed == null) return;
        if (confirmed is Chapter) target = confirmed;
      }
      if (target == null) {
        await Navigator.of(context).push(
          comicDetailRoute(
            context,
            comic: detail.comic,
            library: widget.library,
            source: widget.source,
            web: widget.web,
          ),
        );
      } else {
        final selected = target;
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ReaderPage(
              comic: detail.comic,
              chapter: selected,
              chapters: detail.chapters,
              initialPage: chapter == null ? 0 : saved?.page,
              initialPosition: chapter == null ? 0 : (saved?.position ?? 0),
              library: widget.library,
              source: widget.source,
              web: widget.web,
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) setState(() => errors[book.path] = friendlyError(error));
    } finally {
      if (mounted) setState(() => checking = null);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const LocalizedText('关联书源')),
    body: ListenableBuilder(
      listenable: widget.library,
      builder: (context, _) {
        final books = widget.library
            .editionsOf(widget.comic)
            .where((book) => book.path != widget.comic.path)
            .toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
          children: [
            Text(
              widget.comic.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            for (final book in books)
              ListTile(
                title: Text(book.title),
                subtitle: errors.containsKey(book.path)
                    ? LocalizedText(errors[book.path]!)
                    : checking == book.path
                    ? const LocalizedText('正在读取目录')
                    : LocalizedText(name(book)),
                onTap: checking == null ? () => open(book) : null,
                leading: const Icon(Icons.menu_book_outlined),
                trailing: PopupMenuButton<int>(
                  enabled: checking == null,
                  onSelected: (value) => value == 0
                      ? open(book, matchCurrent: true)
                      : widget.library.unlinkEdition(widget.comic, book),
                  itemBuilder: (_) => [
                    if (widget.resumeFrom != null ||
                        widget.library.record(widget.comic) != null)
                      const PopupMenuItem(
                        value: 0,
                        child: LocalizedText('匹配当前章节'),
                      ),
                    const PopupMenuItem(value: 1, child: LocalizedText('取消关联')),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.icon(
                onPressed: checking == null ? add : null,
                icon: const Icon(Icons.add_link),
                label: const LocalizedText('查找关联书源'),
              ),
            ),
          ],
        );
      },
    ),
  );
}
