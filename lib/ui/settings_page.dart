import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../data/dm5_source.dart';
import '../data/highlight_clips.dart';
import '../data/library.dart';
import '../data/manga_translator.dart';
import '../data/reading_journal.dart';
import 'advanced_settings.dart';
import 'ai_super_resolution.dart';
import 'appearance_settings.dart';
import 'browse_chrome.dart';
import 'highlight_gallery_page.dart';
import 'history_page.dart';
import 'localized_text.dart';
import 'manga_translate_overlay.dart';
import 'manxia_motion_kit.dart';
import 'offline_page.dart';
import 'room_design.dart';
import 'visible_listenable_builder.dart';
import 'wifi_drop_page.dart';

/// Minimalist personal hub ("我的"): history & bookmarks, quick dark mode,
/// sources/offline, reading preferences, and updates — zero engineering clutter.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.library,
    required this.source,
    required this.web,
  });

  final Library library;
  final Dm5Source source;
  final bool web;

  void _openSection(BuildContext context, String section, String title) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => SettingsSection(
            library: library,
            source: source,
            web: web,
            section: section,
            title: title,
          ),
        ),
      );

  void _openHistory(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: const RoomGlassBar(title: '阅读足迹与书签'),
        body: BrowseEdges(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 48),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: HistoryPage(library: library, source: source, web: web),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  void _openOffline(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: const RoomGlassBar(title: '离线与本地导入'),
        body: OfflinePage(library: library, source: source, web: web),
      ),
    ),
  );

  void _openHighlights(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => HighlightGalleryPage(
        library: library,
        source: source,
        web: web,
      ),
    ),
  );

  void _openWifiDrop(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => WifiDropAndOpdsPage(library: library),
    ),
  );

  void _openAiTools(BuildContext context) {
    final currentConfig = MangaTranslatorConfig.fromOptions(library.options);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MangaTranslatorConfigSheet(
        initial: currentConfig,
        onSave: (next) => library.setOption('translator', next.toJson()),
      ),
    );
  }

  void _openSuperResSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: StatefulBuilder(
          builder: (c, update) {
            final active = SuperResMode.fromId(
              library.option<String>('superResMode', 'anime4k'),
            );
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LocalizedText(
                    'AI 超分超清画质',
                    style: TextStyle(
                      fontFamily: 'ArchiveSerif',
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  LocalizedText(
                    '基于 GPU 着色器实时 120Hz 超分锐化，无需联网即可拯救糊图漫画。',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(c).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  for (final mode in SuperResMode.values)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      selected: active == mode,
                      leading: Icon(
                        active == mode
                            ? Icons.check_circle_rounded
                            : Icons.auto_fix_high_outlined,
                      ),
                      title: LocalizedText(mode.label),
                      subtitle: LocalizedText(
                        mode.description,
                        style: const TextStyle(fontSize: 12),
                      ),
                      onTap: () {
                        library.setOption('superResMode', mode.id);
                        update(() {});
                      },
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _entry(
    BuildContext context, {
    required String title,
    String? subtitle,
    required IconData icon,
    Color? accent,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      minLeadingWidth: 34,
      leading: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: accent != null
              ? accent.withValues(alpha: dark ? .18 : .10)
              : (dark
                    ? Colors.white.withValues(alpha: .07)
                    : const Color(0xffF1F0EC)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: (accent ?? scheme.onSurface).withValues(
              alpha: dark ? .10 : .06,
            ),
            width: .6,
          ),
        ),
        child: Icon(
          icon,
          size: 18,
          color: accent ?? scheme.onSurface.withValues(alpha: .82),
        ),
      ),
      title: LocalizedText(
        title,
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
      ),
      subtitle: subtitle == null
          ? null
          : LocalizedText(
              subtitle,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
      trailing: Icon(
        CupertinoIcons.chevron_right,
        size: 14,
        color: scheme.onSurface.withValues(alpha: .32),
      ),
      onTap: onTap,
    );
  }

  @override
  Widget build(BuildContext context) => VisibleListenableBuilder(
    listenable: library,
    builder: (context, _) {
      final scheme = Theme.of(context).colorScheme;
      final dark = scheme.brightness == Brightness.dark;
      final bookCount = library.books.length;
      final historyCount = library.history.length;
      final bookmarkCount = library.bookmarks.length;

      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: BrowseEdges(
            child: ListView(
              key: const PageStorageKey('settings-home-scroll'),
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 116),
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 16),
                  child: LocalizedText(
                    '我的',
                    style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                      fontFamily: 'ArchiveSerif',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                // Crisp Gallery Reading Snapshot Card
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    color: dark ? const Color(0xff181A20) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: scheme.onSurface.withValues(
                        alpha: dark ? .09 : .06,
                      ),
                      width: .7,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: dark ? .20 : .035,
                        ),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          _statItem(context, '$bookCount', '藏书'),
                          _divider(context),
                          _statItem(context, '$historyCount', '读过'),
                          _divider(context),
                          _statItem(context, '$bookmarkCount', '书签'),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _readingRhythmStrip(context),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                RoomGroupedSection(
                  children: [
                    _entry(
                      context,
                      title: 'AI 超分超清画质',
                      subtitle: SuperResMode.fromId(
                        library.option<String>('superResMode', 'anime4k'),
                      ).label,
                      icon: Icons.auto_fix_high_rounded,
                      accent: scheme.primary,
                      onTap: () => _openSuperResSheet(context),
                    ),
                    _entry(
                      context,
                      title: '外国漫画一键实时翻译',
                      subtitle: MangaTranslatorConfig.fromOptions(
                        library.options,
                      ).configured
                          ? '已配置 AI 视觉模型 · 阅读器内一键翻译'
                          : '支持日漫 / 韩漫 / 美漫气泡嵌字翻译',
                      icon: Icons.translate_rounded,
                      onTap: () => _openAiTools(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                RoomGroupedSection(
                  children: [
                    _entry(
                      context,
                      title: '高光定格画廊',
                      subtitle: HighlightClipStore.all(library).isEmpty
                          ? '收藏神级分镜，生成实体画册分享卡'
                          : '已定格 ${HighlightClipStore.all(library).length} 张高光分镜',
                      icon: Icons.photo_filter_rounded,
                      onTap: () => _openHighlights(context),
                    ),
                    _entry(
                      context,
                      title: '无线传书与私有漫库',
                      subtitle: 'Wi-Fi 局域网传书 · Komga / OPDS 直连',
                      icon: Icons.wifi_tethering_rounded,
                      onTap: () => _openWifiDrop(context),
                    ),
                    _entry(
                      context,
                      title: '阅读足迹与书签',
                      subtitle: '查看最近阅读记录与页面笔记',
                      icon: CupertinoIcons.clock,
                      onTap: () => _openHistory(context),
                    ),
                    _entry(
                      context,
                      title: '离线与本地导入',
                      subtitle: '管理已下载章节或导入 CBZ / PDF',
                      icon: CupertinoIcons.arrow_down_circle,
                      onTap: () => _openOffline(context),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                RoomGroupedSection(
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      minLeadingWidth: 34,
                      leading: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: .07)
                              : const Color(0xffF1F0EC),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: scheme.onSurface.withValues(
                              alpha: dark ? .10 : .06,
                            ),
                            width: .6,
                          ),
                        ),
                        child: Icon(
                          CupertinoIcons.moon_stars,
                          size: 18,
                          color: scheme.onSurface.withValues(alpha: .82),
                        ),
                      ),
                      title: const LocalizedText(
                        '夜间阅读室',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      trailing: ManxiaOpticsToggle(
                        value: library.dark,
                        onChanged: (v) => library.setting('dark', v),
                      ),
                      onTap: () => library.setting('dark', !library.dark),
                    ),
                    _entry(
                      context,
                      title: '外观与阅读偏好',
                      subtitle: '壁纸背景、语言字号与默认阅读习惯',
                      icon: CupertinoIcons.paintbrush,
                      onTap: () => _openSection(context, 'appearance', '外观与阅读偏好'),
                    ),
                    _entry(
                      context,
                      title: '漫画源与备份',
                      subtitle: '切换书源与导入导出个人书库',
                      icon: CupertinoIcons.globe,
                      onTap: () => _openSection(context, 'sources', '漫画源与备份'),
                    ),
                    _entry(
                      context,
                      title: '关于与更新',
                      subtitle: '检查新版本与开源许可',
                      icon: CupertinoIcons.info_circle,
                      onTap: () => _openSection(context, 'updates', '关于与更新'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _statItem(BuildContext context, String value, String label) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        children: [
          ManxiaOdometerText(
            value,
            style: TextStyle(
              fontFamily: 'ArchiveSerif',
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          LocalizedText(
            label,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _readingRhythmStrip(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final now = DateTime.now();
    final dayMs = <String, int>{};
    for (final entry in library.journal.activity.values) {
      final d = entry['day'];
      final ms = entry['milliseconds'];
      if (d is String && ms is num && ms > 0) {
        dayMs[d] = (dayMs[d] ?? 0) + ms.toInt();
      }
    }
    for (final rec in library.history) {
      if (rec.updatedAt > 0) {
        final d = readingDay(DateTime.fromMillisecondsSinceEpoch(rec.updatedAt));
        dayMs[d] = (dayMs[d] ?? 0) + 60000;
      }
    }
    final days = [
      for (var i = 27; i >= 0; i--)
        readingDay(DateTime(now.year, now.month, now.day - i)),
    ];
    final activeDays = days.where((d) => (dayMs[d] ?? 0) > 0).length;

    Color cellColor(int ms) {
      if (ms <= 0) {
        return scheme.onSurface.withValues(alpha: dark ? .08 : .06);
      }
      if (ms < 300000) return scheme.primary.withValues(alpha: .30);
      if (ms < 1200000) return scheme.primary.withValues(alpha: .62);
      return scheme.primary;
    }

    return Container(
      key: const ValueKey('me-reading-rhythm'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: .035)
            : const Color(0xffF6F5F2),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: LocalizedText(
                  '近 28 天阅读节律',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$activeDays / 28 天',
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: activeDays > 0
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < days.length; i++) ...[
                if (i > 0) const SizedBox(width: 2.5),
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: cellColor(dayMs[days[i]] ?? 0),
                        borderRadius: BorderRadius.circular(2.5),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _divider(BuildContext context) => Container(
    width: .7,
    height: 28,
    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .10),
  );
}

class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.library,
    required this.source,
    required this.web,
    required this.section,
    required this.title,
  });
  final Library library;
  final Dm5Source source;
  final bool web;
  final String section, title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: RoomGlassBar(title: title),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: VisibleListenableBuilder(
            listenable: library,
            builder: (context, _) => ListView(
              key: PageStorageKey('settings-section-$section'),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 44),
              children: [
                if (section == 'appearance') ...[
                  AppearanceSettings(library: library),
                  ManxiaOpticsSwitchTile(
                    contentPadding: EdgeInsets.zero,
                    title: const LocalizedText('书架动效'),
                    subtitle: const LocalizedText('抽书与页面转场；跟随系统减少动画偏好'),
                    value: library.motion,
                    onChanged: (v) => library.setting('motion', v),
                  ),
                  ManxiaOpticsSwitchTile(
                    contentPadding: EdgeInsets.zero,
                    title: const LocalizedText('默认显示切章提示'),
                    value:
                        (library.options['readerDefaults']
                            as Map?)?['showChapterSwitchToast'] ==
                        true,
                    onChanged: (v) {
                      final defaults = Map<String, dynamic>.from(
                        library.options['readerDefaults'] as Map? ?? {},
                      );
                      library.setOption('readerDefaults', {
                        ...defaults,
                        'showChapterSwitchToast': v,
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  AdvancedSettings(
                    library: library,
                    source: source,
                    web: web,
                    section: 'accessibility',
                  ),
                ] else if (section == 'sources') ...[
                  AdvancedSettings(
                    library: library,
                    source: source,
                    web: web,
                    section: 'sources',
                  ),
                  const SizedBox(height: 18),
                  AdvancedSettings(
                    library: library,
                    source: source,
                    web: web,
                    section: 'backup',
                  ),
                ] else
                  AdvancedSettings(
                    library: library,
                    source: source,
                    web: web,
                    section: section,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
