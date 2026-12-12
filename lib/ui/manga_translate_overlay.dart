import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data/manga_translator.dart';
import 'localized_text.dart';

/// Renders AI-translated speech bubbles directly aligned over the active comic
/// page, or as a compact readable side/bottom dialogue panel.
class MangaTranslationOverlay extends StatefulWidget {
  const MangaTranslationOverlay({
    super.key,
    required this.result,
    required this.displayMode,
    required this.onToggleDisplayMode,
    required this.onClose,
  });

  final MangaTranslationResult result;
  final String displayMode; // 'bubble' | 'panel'
  final VoidCallback onToggleDisplayMode;
  final VoidCallback onClose;

  @override
  State<MangaTranslationOverlay> createState() =>
      _MangaTranslationOverlayState();
}

class _MangaTranslationOverlayState extends State<MangaTranslationOverlay> {
  TranslatedBubble? _inspected;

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

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return Stack(
          children: [
            for (final bubble in widget.result.bubbles)
              Positioned(
                left: (bubble.xmin * w).clamp(4.0, math.max(4.0, w - 56)),
                top: (bubble.ymin * h).clamp(4.0, math.max(4.0, h - 32)),
                width: (bubble.width * w).clamp(52.0, w - 12),
                height: (bubble.height * h).clamp(28.0, h - 12),
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(
                      () => _inspected = _inspected == bubble ? null : bubble,
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xffFCFBF7).withValues(alpha: .94),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xff161618).withValues(alpha: .18),
                        width: .8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .16),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.max(44, bubble.width * w - 10),
                        ),
                        child: Text(
                          bubble.translated,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                            color: Color(0xff161618),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_inspected != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 92,
                child: Material(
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
                                _inspected!.translated,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (_inspected!.original.isNotEmpty) ...[
                                const SizedBox(height: 3),
                                Text(
                                  _inspected!.original,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: .72),
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(() => _inspected = null),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Clean 1-screen setup sheet for AI Comic Translation (Gemini / OpenAI-compatible).
class MangaTranslatorConfigSheet extends StatefulWidget {
  const MangaTranslatorConfigSheet({
    super.key,
    required this.initial,
    required this.onSave,
  });

  final MangaTranslatorConfig initial;
  final ValueChanged<MangaTranslatorConfig> onSave;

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
            Row(
              children: [
                const Icon(
                  Icons.translate_rounded,
                  color: Color(0xffE5483F),
                  size: 22,
                ),
                const SizedBox(width: 8),
                const Expanded(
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
              '支持日漫、韩漫、美漫一键识别气泡并自动嵌字翻译，译文会本地缓存不重复消耗额度。',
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
                '翻页自动实时翻译',
                style: TextStyle(fontSize: 13.5),
              ),
              subtitle: const LocalizedText(
                '开启后切换下一页时自动翻译并叠绘气泡',
                style: TextStyle(fontSize: 11.5),
              ),
              value: autoTranslate,
              onChanged: (v) => setState(() => autoTranslate = v),
            ),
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
