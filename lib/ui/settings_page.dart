import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../data/dm5_source.dart';
import '../data/library.dart';
import 'advanced_settings.dart';
import 'appearance_settings.dart';
import 'browse_chrome.dart';
import 'history_page.dart';
import 'localized_text.dart';
import 'manxia_motion_kit.dart';
import 'offline_page.dart';
import 'room_design.dart';
import 'visible_listenable_builder.dart';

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

  Widget _entry(
    BuildContext context, {
    required String title,
    String? subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    minLeadingWidth: 34,
    leading: Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .13),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 18, color: color),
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
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
    trailing: Icon(
      CupertinoIcons.chevron_right,
      size: 14,
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .32),
    ),
    onTap: onTap,
  );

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
                // Editorial Reading Snapshot Card
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 18,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: dark
                          ? [const Color(0xff1D1B22), const Color(0xff141318)]
                          : [const Color(0xffF2E9DB), const Color(0xffFAF6EF)],
                    ),
                    border: Border.all(
                      color: scheme.onSurface.withValues(alpha: dark ? .10 : .07),
                      width: .8,
                    ),
                  ),
                  child: Row(
                    children: [
                      _statItem(context, '$bookCount', '藏书'),
                      _divider(context),
                      _statItem(context, '$historyCount', '读过'),
                      _divider(context),
                      _statItem(context, '$bookmarkCount', '书签'),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                RoomGroupedSection(
                  children: [
                    _entry(
                      context,
                      title: '阅读足迹与书签',
                      subtitle: '查看最近阅读记录与页面笔记',
                      icon: CupertinoIcons.clock,
                      color: scheme.primary,
                      onTap: () => _openHistory(context),
                    ),
                    _entry(
                      context,
                      title: '离线与本地导入',
                      subtitle: '管理已下载章节或导入 CBZ / PDF',
                      icon: CupertinoIcons.arrow_down_circle,
                      color: const Color(0xffC27D38),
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
                          color: const Color(0xff5C6B9C).withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(
                          CupertinoIcons.moon_stars,
                          size: 18,
                          color: Color(0xff5C6B9C),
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
                      color: const Color(0xff7E62B5),
                      onTap: () => _openSection(context, 'appearance', '外观与阅读偏好'),
                    ),
                    _entry(
                      context,
                      title: '漫画源与备份',
                      subtitle: '切换书源与导入导出个人书库',
                      icon: CupertinoIcons.globe,
                      color: const Color(0xff388E72),
                      onTap: () => _openSection(context, 'sources', '漫画源与备份'),
                    ),
                    _entry(
                      context,
                      title: '关于与更新',
                      subtitle: '检查新版本与开源许可',
                      icon: CupertinoIcons.info_circle,
                      color: const Color(0xff7A828F),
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
