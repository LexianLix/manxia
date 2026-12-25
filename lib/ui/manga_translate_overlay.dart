import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/manga_translator.dart';
import 'localized_text.dart';

/// Scopes per-page translation results directly into every PagePicture so
/// bubbles stay 1:1 locked to exact comic image rects in paged, vertical,
/// continuous strip, and zoomed views!
class PageTranslationScope extends InheritedWidget {
  const PageTranslationScope({
    super.key,
    required this.visible,
    required this.displayMode,
    required this.results,
    this.onInspect,
    required super.child,
  });

  final bool visible;
  final String displayMode; // 'bubble' | 'panel'
  final Map<String, MangaTranslationResult> results;
  final ValueChanged<TranslatedBubble>? onInspect;

  static PageTranslationScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageTranslationScope>();

  @override
  bool updateShouldNotify(PageTranslationScope old) =>
      old.visible != visible ||
      old.displayMode != displayMode ||
      old.results != results;
}

/// Samples the paper/fill color around each speech bubble from the decoded
/// comic image so translated bubbles blend naturally instead of looking pasted.
Future<List<Color>> sampleBubbleColors(
  ui.Image image,
  List<TranslatedBubble> bubbles,
) async {
  if (bubbles.isEmpty) return const [];
  try {
    final w = image.width;
    final h = image.height;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bytes == null) {
      return List<Color>.filled(bubbles.length, const Color(0xffFCFBF7));
    }
    final data = bytes.buffer.asUint8List();
    return [
      for (final b in bubbles) _sampleOne(data, w, h, b),
    ];
  } catch (_) {
    return List<Color>.filled(bubbles.length, const Color(0xffFCFBF7));
  }
}

Color _sampleOne(Uint8List rgba, int w, int h, TranslatedBubble b) {
  // Sample points near the inner perimeter of the speech bubble (avoids ink in center)
  final pts = [
    (b.xmin + b.width * 0.12, b.ymin + b.height * 0.15),
    (b.xmax - b.width * 0.12, b.ymin + b.height * 0.15),
    (b.xmin + b.width * 0.12, b.ymax - b.height * 0.15),
    (b.xmax - b.width * 0.12, b.ymax - b.height * 0.15),
    (b.xmin + b.width * 0.50, b.ymin + b.height * 0.10),
    (b.xmin + b.width * 0.50, b.ymax - b.height * 0.10),
  ];
  final samples = <({int r, int g, int b, int lum})>[];
  for (final (nx, ny) in pts) {
    final x = (nx * (w - 1)).round().clamp(0, w - 1);
    final y = (ny * (h - 1)).round().clamp(0, h - 1);
    final idx = (y * w + x) * 4;
    if (idx + 3 >= rgba.length) continue;
    final r = rgba[idx], g = rgba[idx + 1], bl = rgba[idx + 2];
    final lum = (r * 299 + g * 587 + bl * 114) ~/ 1000;
    samples.add((r: r, g: g, b: bl, lum: lum));
  }
  if (samples.isEmpty) return const Color(0xffFCFBF7);
  // Pick the median-brightest sample (paper background, ignoring dark border lines)
  samples.sort((a, b) => a.lum.compareTo(b.lum));
  final bright = samples.where((s) => s.lum >= 165).toList();
  if (bright.isNotEmpty) {
    final chosen = bright[bright.length ~/ 2];
    return Color.fromARGB(246, chosen.r, chosen.g, chosen.b);
  }
  // Dark narration box (white text on black panel)
  final dark = samples[samples.length ~/ 2];
  if (dark.lum < 65) {
    return Color.fromARGB(238, dark.r, dark.g, dark.b);
  }
  return const Color(0xffFCFBF7);
}

/// Renders 1:1 image-rect aligned speech bubbles directly over a single
/// PagePicture (supports Japanese vertical CJK columns + sampled bubble color).
class PageBubbleLayer extends StatelessWidget {
  const PageBubbleLayer({
    super.key,
    required this.imageRect,
    required this.result,
    this.bubbleColors = const [],
    this.onInspect,
  });

  final Rect imageRect;
  final MangaTranslationResult result;
  final List<Color> bubbleColors;
  final ValueChanged<TranslatedBubble>? onInspect;

  @override
  Widget build(BuildContext context) {
    if (result.bubbles.isEmpty || imageRect.isEmpty) {
      return const SizedBox.shrink();
    }
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < result.bubbles.length; i++)
          _bubbleBox(
            result.bubbles[i],
            i < bubbleColors.length ? bubbleColors[i] : const Color(0xffFCFBF7),
          ),
      ],
    );
  }

  Widget _bubbleBox(TranslatedBubble bubble, Color fill) {
    final w = imageRect.width;
    final h = imageRect.height;
    final bw = (bubble.width * w).clamp(34.0, w);
    final bh = (bubble.height * h).clamp(24.0, h);
    final left = (imageRect.left + bubble.xmin * w)
        .clamp(imageRect.left, math.max(imageRect.left, imageRect.right - bw))
        .toDouble();
    final top = (imageRect.top + bubble.ymin * h)
        .clamp(imageRect.top, math.max(imageRect.top, imageRect.bottom - bh))
        .toDouble();
    final isDarkFill = fill.computeLuminance() < 0.25;
    final textColor = isDarkFill ? Colors.white : const Color(0xff161618);
    final vertical = bubble.preferVertical && bh > bw * 1.35;

    return Positioned(
      left: left,
      top: top,
      width: bw,
      height: bh,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 200),
        curve: const Cubic(.16, 1, .3, 1),
        builder: (_, t, child) => Opacity(
          opacity: t,
          child: Transform.scale(scale: .94 + .06 * t, child: child),
        ),
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            onInspect?.call(bubble);
          },
          child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: vertical ? 4 : 6,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            color: fill.withValues(alpha: .95),
            borderRadius: BorderRadius.circular(math.min(bw, bh) * .28),
            boxShadow: [
              BoxShadow(
                color: fill.withValues(alpha: .65),
                blurRadius: 6,
                spreadRadius: 1,
              ),
            ],
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: vertical
                ? _VerticalMangaText(
                    text: bubble.translated,
                    color: textColor,
                    maxHeight: math.max(36, bh - 8),
                  )
                : ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: math.max(36, bw - 8)),
                    child: Text(
                      bubble.translated,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.24,
                        fontWeight: FontWeight.w700,
                        color: textColor,
                      ),
                    ),
                  ),
          ),
        ),
        ),
      ),
    );
  }
}

/// Traditional Japanese manga right-to-left vertical CJK typesetting for tall
/// narrow speech balloons.
class _VerticalMangaText extends StatelessWidget {
  const _VerticalMangaText({
    required this.text,
    required this.color,
    required this.maxHeight,
  });

  final String text;
  final Color color;
  final double maxHeight;

  static String _verticalPunct(String ch) => switch (ch) {
    '—' || '-' || '─' => '丨',
    '…' => '⋮',
    '（' || '(' => '︵',
    '）' || ')' => '︶',
    '「' => '﹁',
    '」' => '﹂',
    '《' => '︽',
    '》' => '︾',
    _ => ch,
  };

  @override
  Widget build(BuildContext context) {
    final chars = text.characters.map(_verticalPunct).toList();
    final perCol = math.max(3, (maxHeight / 15.0).floor()).clamp(3, 14);
    final cols = <List<String>>[];
    for (var i = 0; i < chars.length; i += perCol) {
      cols.add(chars.sublist(i, math.min(i + perCol, chars.length)));
    }
    // Right-to-left column order (classic Japanese manga reading order)
    final rtlCols = cols.reversed.toList();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var c = 0; c < rtlCols.length; c++) ...[
          if (c > 0) const SizedBox(width: 2.5),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final ch in rtlCols[c])
                Text(
                  ch,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.08,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Renders AI-translated speech bubbles directly aligned over the active comic
/// page, or as a compact readable side/bottom dialogue panel.
class MangaTranslationOverlay extends StatefulWidget {
  const MangaTranslationOverlay({
    super.key,
    required this.result,
    required this.displayMode,
    required this.onToggleDisplayMode,
    required this.onClose,
    this.inspectedBubble,
    this.onClearInspected,
    this.onEditBubble,
    this.onAddToGlossary,
  });

  final MangaTranslationResult result;
  final String displayMode; // 'bubble' | 'panel'
  final VoidCallback onToggleDisplayMode;
  final VoidCallback onClose;
  final TranslatedBubble? inspectedBubble;
  final VoidCallback? onClearInspected;
  final ValueChanged<TranslatedBubble>? onEditBubble;
  final ValueChanged<TranslatedBubble>? onAddToGlossary;

  @override
  State<MangaTranslationOverlay> createState() =>
      _MangaTranslationOverlayState();
}

class _MangaTranslationOverlayState extends State<MangaTranslationOverlay> {
  TranslatedBubble? _localInspected;

  TranslatedBubble? get _activeInspected =>
      widget.inspectedBubble ?? _localInspected;

  void _clearInspected() {
    if (widget.onClearInspected != null) {
      widget.onClearInspected!();
    } else {
      setState(() => _localInspected = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.result.bubbles.isEmpty) {
      return const SizedBox.shrink();
    }
    if (widget.displayMode == 'panel') {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 96),
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .36,
            maxWidth: 560,
          ),
          decoration: BoxDecoration(
            color: const Color(0xffFFFFFF).withValues(alpha: .94),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.black.withValues(alpha: .08),
              width: .8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .18),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
                child: Row(
                  children: [
                    const Icon(
                      Icons.translate_rounded,
                      size: 16,
                      color: Color(0xffE5483F),
                    ),
                    const SizedBox(width: 6),
                    LocalizedText(
                      '本页 AI 译文（{count} 处气泡）',
                      arguments: {'count': widget.result.bubbles.length},
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xff161618),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: widget.onToggleDisplayMode,
                      child: const LocalizedText('气泡嵌字'),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onClose,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: Color(0xff55555C),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  itemCount: widget.result.bubbles.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final b = widget.result.bubbles[i];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${i + 1}. ${b.translated}',
                          style: const TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                            color: Color(0xff161618),
                          ),
                        ),
                        if (b.original.isNotEmpty)
                          Text(
                            b.original,
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xff72727A),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Standalone bubble overlay fallback (when not rendered inside PagePicture)
    // or inspection toast when a bubble inside PagePicture is tapped.
    final inspected = _activeInspected;
    if (widget.inspectedBubble != null) {
      return Stack(
        children: [
          Positioned(
            left: 16,
            right: 16,
            bottom: 92,
            child: _inspectToast(inspected!),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          PageBubbleLayer(
            imageRect: Offset.zero & constraints.biggest,
            result: widget.result,
            onInspect: (b) => setState(
              () => _localInspected = _localInspected == b ? null : b,
            ),
          ),
          if (inspected != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 92,
              child: _inspectToast(inspected),
            ),
        ],
      ),
    );
  }

  Widget _inspectToast(TranslatedBubble bubble) => Material(
    color: const Color(0xff161618).withValues(alpha: .92),
    borderRadius: BorderRadius.circular(16),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  bubble.translated,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (bubble.original.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    bubble.original,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .72),
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.onEditBubble != null)
            IconButton(
              tooltip: translate('编辑译文', Localizations.localeOf(context)),
              visualDensity: VisualDensity.compact,
              onPressed: () => widget.onEditBubble!(bubble),
              icon: const Icon(
                Icons.edit_outlined,
                size: 17,
                color: Colors.white70,
              ),
            ),
          if (widget.onAddToGlossary != null && bubble.original.isNotEmpty)
            IconButton(
              tooltip: translate('加入本书术语表', Localizations.localeOf(context)),
              visualDensity: VisualDensity.compact,
              onPressed: () => widget.onAddToGlossary!(bubble),
              icon: const Icon(
                Icons.menu_book_outlined,
                size: 17,
                color: Color(0xff93C5FD),
              ),
            ),
          IconButton(
            onPressed: _clearInspected,
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    ),
  );
}

/// Clean 1-screen setup sheet for AI Comic Translation (Gemini / OpenAI-compatible).
class MangaTranslatorConfigSheet extends StatefulWidget {
  const MangaTranslatorConfigSheet({
    super.key,
    required this.initial,
    required this.onSave,
    this.glossaryCount = 0,
    this.onOpenGlossary,
    this.onBatchTranslate,
  });

  final MangaTranslatorConfig initial;
  final ValueChanged<MangaTranslatorConfig> onSave;
  final int glossaryCount;
  final VoidCallback? onOpenGlossary;
  final VoidCallback? onBatchTranslate;

  @override
  State<MangaTranslatorConfigSheet> createState() =>
      _MangaTranslatorConfigSheetState();
}

class _MangaTranslatorConfigSheetState
    extends State<MangaTranslatorConfigSheet> {
  late String provider = widget.initial.provider;
  late String targetLang = widget.initial.targetLang;
  late String displayMode = widget.initial.displayMode;
  late bool autoTranslate = widget.initial.autoTranslate;
  late final apiKeyCtrl = TextEditingController(text: widget.initial.apiKey);
  late final endpointCtrl = TextEditingController(
    text: widget.initial.endpoint,
  );
  late final modelCtrl = TextEditingController(text: widget.initial.model);
  bool obscureKey = true;

  @override
  void dispose() {
    apiKeyCtrl.dispose();
    endpointCtrl.dispose();
    modelCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(String id) {
    setState(() {
      if (id == 'gemini') {
        provider = 'gemini';
        endpointCtrl.text = 'https://generativelanguage.googleapis.com/v1beta';
        modelCtrl.text = 'gemini-2.5-flash';
      } else if (id == 'siliconflow') {
        provider = 'openai';
        endpointCtrl.text = 'https://api.siliconflow.cn/v1/chat/completions';
        modelCtrl.text = 'Qwen/Qwen2.5-VL-72B-Instruct';
      } else if (id == 'openai') {
        provider = 'openai';
        endpointCtrl.text = 'https://api.openai.com/v1/chat/completions';
        modelCtrl.text = 'gpt-4o-mini';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          22,
          8,
          22,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(
                  Icons.translate_rounded,
                  color: Color(0xffE5483F),
                  size: 22,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: LocalizedText(
                    '外国漫画 AI 实时翻译',
                    style: TextStyle(
                      fontFamily: 'ArchiveSerif',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            LocalizedText(
              '支持日漫竖排气泡、原气泡吸色融合、条漫 1:1 贴合与离线持久化缓存，开启自动翻译后会自动后台预译下一页。',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Gemini 2.5 Flash（推荐）'),
                  selected: provider == 'gemini',
                  onSelected: (_) => _applyPreset('gemini'),
                ),
                ChoiceChip(
                  label: const Text('硅基流动 Qwen-VL'),
                  selected:
                      provider == 'openai' &&
                      endpointCtrl.text.contains('siliconflow'),
                  onSelected: (_) => _applyPreset('siliconflow'),
                ),
                ChoiceChip(
                  label: const Text('OpenAI / 兼容接口'),
                  selected:
                      provider == 'openai' &&
                      !endpointCtrl.text.contains('siliconflow'),
                  onSelected: (_) => _applyPreset('openai'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: apiKeyCtrl,
              obscureText: obscureKey,
              decoration: InputDecoration(
                labelText: 'API Key',
                hintText: provider == 'gemini' ? 'AIza...' : 'sk-...',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                suffixIcon: IconButton(
                  onPressed: () => setState(() => obscureKey = !obscureKey),
                  icon: Icon(
                    obscureKey
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: modelCtrl,
                    decoration: InputDecoration(
                      labelText: '视觉模型名称',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                DropdownButton<String>(
                  value: targetLang,
                  items: const [
                    DropdownMenuItem(value: '简体中文', child: Text('简体中文')),
                    DropdownMenuItem(value: '繁體中文', child: Text('繁體中文')),
                    DropdownMenuItem(value: 'English', child: Text('English')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => targetLang = v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: endpointCtrl,
              decoration: InputDecoration(
                labelText: '接口地址（可留空使用默认）',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                const LocalizedText(
                  '译文显示方式',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
                const Spacer(),
                ChoiceChip(
                  label: const LocalizedText('气泡嵌字'),
                  selected: displayMode == 'bubble',
                  onSelected: (_) => setState(() => displayMode = 'bubble'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const LocalizedText('对照浮窗'),
                  selected: displayMode == 'panel',
                  onSelected: (_) => setState(() => displayMode = 'panel'),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const LocalizedText(
                '翻页自动实时翻译 + 预译下一页',
                style: TextStyle(fontSize: 13.5),
              ),
              subtitle: const LocalizedText(
                '翻页后自动译出当前页并在后台预译下一页，无缝连读',
                style: TextStyle(fontSize: 11.5),
              ),
              value: autoTranslate,
              onChanged: (v) => setState(() => autoTranslate = v),
            ),
            if (widget.onOpenGlossary != null ||
                widget.onBatchTranslate != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (widget.onOpenGlossary != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onOpenGlossary!();
                        },
                        icon: const Icon(Icons.menu_book_outlined, size: 17),
                        label: LocalizedText(
                          widget.glossaryCount > 0
                              ? '术语表 (${widget.glossaryCount})'
                              : '本书术语表',
                        ),
                      ),
                    ),
                  if (widget.onOpenGlossary != null &&
                      widget.onBatchTranslate != null)
                    const SizedBox(width: 8),
                  if (widget.onBatchTranslate != null)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onBatchTranslate!();
                        },
                        icon: const Icon(Icons.auto_awesome_outlined, size: 17),
                        label: const LocalizedText('整话后台预译'),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: const StadiumBorder(),
                ),
                onPressed: () {
                  final next = MangaTranslatorConfig(
                    provider: provider,
                    apiKey: apiKeyCtrl.text.trim(),
                    endpoint: endpointCtrl.text.trim(),
                    model: modelCtrl.text.trim(),
                    targetLang: targetLang,
                    autoTranslate: autoTranslate,
                    displayMode: displayMode,
                  );
                  widget.onSave(next);
                  Navigator.pop(context, next);
                },
                child: const LocalizedText('保存并启用实时翻译'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Per-series character name & term glossary editor so AI translation keeps
/// 100% consistent names across long-running manga chapters.
class MangaGlossarySheet extends StatefulWidget {
  const MangaGlossarySheet({
    super.key,
    required this.seriesKey,
    required this.seriesTitle,
    this.initialSource = '',
    this.initialTarget = '',
  });

  final String seriesKey;
  final String seriesTitle;
  final String initialSource;
  final String initialTarget;

  @override
  State<MangaGlossarySheet> createState() => _MangaGlossarySheetState();
}

class _MangaGlossarySheetState extends State<MangaGlossarySheet> {
  late final _srcCtrl = TextEditingController(text: widget.initialSource);
  late final _dstCtrl = TextEditingController(text: widget.initialTarget);

  @override
  void dispose() {
    _srcCtrl.dispose();
    _dstCtrl.dispose();
    super.dispose();
  }

  Future<void> _addTerm() async {
    final s = _srcCtrl.text.trim();
    final t = _dstCtrl.text.trim();
    if (s.isEmpty || t.isEmpty) return;
    await MangaTranslatorService.instance.putGlossaryTerm(
      widget.seriesKey,
      s,
      t,
    );
    _srcCtrl.clear();
    _dstCtrl.clear();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final terms = MangaTranslatorService.instance.glossaryForSeries(
      widget.seriesKey,
    );
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          22,
          8,
          22,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.menu_book_rounded, color: scheme.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: LocalizedText(
                    '本书术语与人名词典',
                    style: const TextStyle(
                      fontFamily: 'ArchiveSerif',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (terms.isNotEmpty)
                  TextButton(
                    onPressed: () async {
                      await MangaTranslatorService.instance.clearGlossary(
                        widget.seriesKey,
                      );
                      if (mounted) setState(() {});
                    },
                    child: const LocalizedText('清空'),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.seriesTitle} · 翻页及整话预译时自动注入 Prompt，保证长篇角色名与招式译名统一。',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _srcCtrl,
                    decoration: InputDecoration(
                      labelText: '原文术语（如 五条悟）',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(Icons.arrow_forward_rounded, size: 16),
                ),
                Expanded(
                  child: TextField(
                    controller: _dstCtrl,
                    onSubmitted: (_) => _addTerm(),
                    decoration: InputDecoration(
                      labelText: '固定译名',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _addTerm,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const LocalizedText('添加'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (terms.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: LocalizedText(
                  '暂无自定义术语。阅读时点击任意翻译气泡，也可以一键将人名收入词典。',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in terms.entries)
                    InputChip(
                      label: Text('${entry.key} → ${entry.value}'),
                      onDeleted: () async {
                        await MangaTranslatorService.instance
                            .removeGlossaryTerm(widget.seriesKey, entry.key);
                        if (mounted) setState(() {});
                      },
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
