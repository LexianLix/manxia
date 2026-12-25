import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../data/comic.dart';
import '../data/dm5_source.dart';
import '../data/highlight_clips.dart';
import '../data/library.dart';
import 'comic_image.dart';
import 'localized_text.dart';
import 'reader_page.dart';
import 'room_design.dart';
import 'visible_listenable_builder.dart';

/// Visual gallery of captured manga highlight frames ("高光定格画廊")
/// with a built-in archival editorial Share Card studio.
class HighlightGalleryPage extends StatelessWidget {
  const HighlightGalleryPage({
    super.key,
    required this.library,
    required this.source,
    required this.web,
    this.store,
  });

  final Library library;
  final Dm5Source source;
  final bool web;
  final HighlightClipStore? store;

  HighlightClipStore get _store => store ?? HighlightClipStore.shared;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Scaffold(
      appBar: const RoomGlassBar(title: '高光定格画廊'),
      body: VisibleListenableBuilder(
        listenable: library,
        builder: (context, _) {
          final clips = HighlightClipStore.all(library);
          if (clips.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: .10),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.photo_filter_rounded,
                        size: 30,
                        color: scheme.primary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    const LocalizedText(
                      '还没有定格的名场面',
                      style: TextStyle(
                        fontFamily: 'ArchiveSerif',
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    LocalizedText(
                      '在阅读器底部点「定格」收藏神级分镜，\n可在这里随时回看或生成实体画册分享图卡。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 42),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 14,
              mainAxisSpacing: 16,
              childAspectRatio: 0.66,
            ),
            itemCount: clips.length,
            itemBuilder: (context, i) {
              final clip = clips[i];
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _HighlightCardStudio(
                        clip: clip,
                        library: library,
                        source: source,
                        web: web,
                        store: _store,
                      ),
                    ),
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xff181A20) : Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: scheme.onSurface.withValues(
                        alpha: dark ? .09 : .065,
                      ),
                      width: .7,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: dark ? .22 : .04),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Hero(
                              tag: 'highlight-clip-${clip.id}',
                              child: _ClipArtwork(
                                clip: clip,
                                web: web,
                                store: _store,
                              ),
                            ),
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: .62),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'P.${clip.page + 1}',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              clip.comicTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              clip.note.isNotEmpty
                                  ? clip.note
                                  : clip.chapterTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ClipArtwork extends StatefulWidget {
  const _ClipArtwork({
    required this.clip,
    required this.web,
    required this.store,
    this.fit = BoxFit.cover,
  });

  final HighlightClip clip;
  final bool web;
  final HighlightClipStore store;
  final BoxFit fit;

  @override
  State<_ClipArtwork> createState() => _ClipArtworkState();
}

class _ClipArtworkState extends State<_ClipArtwork> {
  late Future<Uint8List?> _bytes = widget.store.readImage(widget.clip.blobKey);

  @override
  void didUpdateWidget(_ClipArtwork old) {
    super.didUpdateWidget(old);
    if (old.clip.blobKey != widget.clip.blobKey) {
      _bytes = widget.store.readImage(widget.clip.blobKey);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snap) {
      final data = snap.data;
      if (data != null && data.isNotEmpty) {
        return Image.memory(data, fit: widget.fit, gaplessPlayback: true);
      }
      final fallbackUrl = widget.clip.imageUrl.isNotEmpty
          ? widget.clip.imageUrl
          : widget.clip.cover;
      if (fallbackUrl.isNotEmpty) {
        return ComicImage(fallbackUrl, web: widget.web, fit: widget.fit);
      }
      return ColoredBox(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .06),
        child: const Center(child: Icon(Icons.image_outlined, size: 28)),
      );
    },
  );
}

class _HighlightCardStudio extends StatefulWidget {
  const _HighlightCardStudio({
    required this.clip,
    required this.library,
    required this.source,
    required this.web,
    required this.store,
  });

  final HighlightClip clip;
  final Library library;
  final Dm5Source source;
  final bool web;
  final HighlightClipStore store;

  @override
  State<_HighlightCardStudio> createState() => _HighlightCardStudioState();
}

class _HighlightCardStudioState extends State<_HighlightCardStudio> {
  final _cardKey = GlobalKey();
  String _frameTheme = 'gallery'; // 'gallery' | 'paper' | 'obsidian'
  bool _exporting = false;

  Future<void> _exportShareCard() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) return;
      final safeName = widget.clip.comicTitle.replaceAll(
        RegExp(r'[^\p{L}\p{N}_-]+', unicode: true),
        '_',
      );
      await FilePicker.saveFile(
        fileName: 'manxia-$safeName-p${widget.clip.page + 1}.png',
        bytes: data.buffer.asUint8List(),
        mimeType: 'image/png',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: LocalizedText('画册分享图卡已导出')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导出失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _jumpToPage() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderPage(
          comic: widget.clip.comic,
          chapter: Chapter(widget.clip.chapterPath, widget.clip.chapterTitle),
          library: widget.library,
          source: widget.source,
          web: widget.web,
          initialPage: widget.clip.page,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (bg, ink, muted, border) = switch (_frameTheme) {
      'paper' => (
        const Color(0xffF4EFE4),
        const Color(0xff231E18),
        const Color(0xff786E60),
        const Color(0xffE0D6C4),
      ),
      'obsidian' => (
        const Color(0xff14151A),
        const Color(0xffF5F5F7),
        const Color(0xff9295A0),
        const Color(0xff2A2C35),
      ),
      _ => (
        const Color(0xffFFFFFF),
        const Color(0xff161618),
        const Color(0xff72727A),
        const Color(0xffEAEAE6),
      ),
    };

    return Scaffold(
      appBar: RoomGlassBar(
        title: '实体画册分享卡',
        actions: [
          IconButton(
            tooltip: '删除定格',
            onPressed: () async {
              await widget.store.deleteClip(widget.library, widget.clip);
              if (context.mounted) Navigator.pop(context);
            },
            icon: const Icon(Icons.delete_outline_rounded, size: 20),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
          child: Column(
            children: [
              RepaintBoundary(
                key: _cardKey,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 22),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: border, width: 1),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: .10),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 420),
                          child: Center(
                            child: Hero(
                              tag: 'highlight-clip-${widget.clip.id}',
                              child: _ClipArtwork(
                                clip: widget.clip,
                                web: widget.web,
                                store: widget.store,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (widget.clip.note.isNotEmpty) ...[
                        Text(
                          '“${widget.clip.note}”',
                          style: TextStyle(
                            fontFamily: 'ArchiveSerif',
                            fontSize: 16,
                            height: 1.5,
                            fontWeight: FontWeight.w600,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.clip.comicTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'ArchiveSerif',
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: ink,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${widget.clip.chapterTitle} · 第 ${widget.clip.page + 1} 页',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 11.5, color: muted),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            '漫匣 · MANXIA',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.6,
                              color: muted.withValues(alpha: .78),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const LocalizedText('纯白画廊'),
                    selected: _frameTheme == 'gallery',
                    onSelected: (_) => setState(() => _frameTheme = 'gallery'),
                  ),
                  ChoiceChip(
                    label: const LocalizedText('温润纸页'),
                    selected: _frameTheme == 'paper',
                    onSelected: (_) => setState(() => _frameTheme = 'paper'),
                  ),
                  ChoiceChip(
                    label: const LocalizedText('暗夜影院'),
                    selected: _frameTheme == 'obsidian',
                    onSelected: (_) => setState(() => _frameTheme = 'obsidian'),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: _jumpToPage,
                      icon: const Icon(Icons.menu_book_rounded, size: 18),
                      label: const LocalizedText('跳转原话原页'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xff161618),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: _exporting ? null : _exportShareCard,
                      icon: _exporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.ios_share_rounded, size: 18),
                      label: const LocalizedText('导出分享图卡'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
