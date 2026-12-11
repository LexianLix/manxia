import 'package:flutter/material.dart';
import '../data/library.dart';
import '../data/plugin.dart';
import 'glass_navigation.dart';
import 'localized_text.dart';
import 'manxia_motion_kit.dart';
import 'preference_choice.dart';

List<int> navigationIds(Library library) {
  final manual = library.options['navigation'];
  final raw = manual is List
      ? manual
      : PluginSnapshot(library.options).navigation;
  if (raw is List &&
      raw.length >= 3 &&
      raw.length <= 6 &&
      raw.contains(0) &&
      raw.every((id) => id is int && id >= 0 && id < roomDestinations.length) &&
      raw.toSet().length == raw.length) {
    return List<int>.from(raw);
  }
  return [0, 1, 3];
}

int defaultStartTab(Library library) =>
    navigationIds(library).contains(0) ? 0 : navigationIds(library).first;

class PersonalizationSettings extends StatelessWidget {
  const PersonalizationSettings({
    super.key,
    required this.library,
    this.section,
  });
  final Library library;
  final String? section;
  @override
  Widget build(BuildContext context) {
    final ids = navigationIds(library);
    final start = library.option<int>('startTab', defaultStartTab(library));
    final rawDefaults = library.options['readerDefaults'];
    final defaults = rawDefaults is Map
        ? Map<String, dynamic>.from(rawDefaults)
        : <String, dynamic>{};
    void reader(String key, dynamic value) =>
        library.setOption('readerDefaults', {...defaults, key: value});
    Widget toggle(String key, String title, String hint, bool fallback) =>
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: LocalizedText(title),
          subtitle: LocalizedText(hint, style: const TextStyle(fontSize: 12)),
          value: library.option<bool>(key, fallback),
          onChanged: (v) => library.setOption(key, v),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (section != 'reading') ...[
          const SizedBox(height: 26),
          LocalizedText(
            '定制你的阅读室',
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 13,
            ),
          ),
          const Divider(),
          toggle('liquidNavigation', '水滴导航', '拖动时拉伸连接，松手后吸附归位', true),
          toggle('bookOpening', '翻开实体书', '封面与书页绕书脊展开，返回时合书归位', true),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('书架疏密'),
            trailing: DropdownButton<String>(
              value: library.option<String>('shelfDensity', 'balanced'),
              items: const [
                DropdownMenuItem(value: 'compact', child: LocalizedText('紧凑')),
                DropdownMenuItem(value: 'balanced', child: LocalizedText('均衡')),
                DropdownMenuItem(value: 'airy', child: LocalizedText('舒展')),
              ],
              onChanged: (v) {
                if (v != null) library.setOption('shelfDensity', v);
              },
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('启动后打开'),
            trailing: DropdownButton<int>(
              value: ids.contains(start) ? start : defaultStartTab(library),
              items: ids
                  .map(
                    (id) => DropdownMenuItem(
                      value: id,
                      child: LocalizedText(roomDestinations[id].label),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) library.setOption('startTab', v);
              },
            ),
          ),
          ExpansionTile(
            key: const PageStorageKey('settings-navigation-expanded'),
            tilePadding: EdgeInsets.zero,
            title: const LocalizedText('底部入口与顺序'),
            subtitle: const LocalizedText(
              '3–6 个入口；书架常驻。拖动已选入口排序。',
              style: TextStyle(fontSize: 11),
            ),
            children: [
              ReorderableListView.builder(
                key: const PageStorageKey('settings-navigation-reorder-scroll'),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: ids.length,
                onReorderItem: (from, to) {
                  final next = [...ids];
                  next.insert(to, next.removeAt(from));
                  library.setOption('navigation', next);
                },
                itemBuilder: (context, i) => ListTile(
                  key: ValueKey('nav-${ids[i]}'),
                  leading: Icon(roomDestinations[ids[i]].icon),
                  title: LocalizedText(roomDestinations[ids[i]].label),
                ),
              ),
              ...roomDestinations.map(
                (d) => CheckboxListTile(
                  title: LocalizedText(d.label),
                  value: ids.contains(d.id),
                  onChanged:
                      d.id == 0 || (!ids.contains(d.id) && ids.length >= 6)
                      ? null
                      : (value) {
                          if (value == false && ids.length <= 3) return;
                          library.setOption(
                            'navigation',
                            value == true
                                ? [...ids, d.id]
                                : ids.where((id) => id != d.id).toList(),
                          );
                        },
                ),
              ),
              TextButton(
                onPressed: () => library.setOption('navigation', null),
                child: const LocalizedText('恢复插件 / 默认布局'),
              ),
            ],
          ),
        ],
        if (section != 'appearance') ...[
          const SizedBox(height: 20),
          LocalizedText(
            '阅读默认习惯',
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 13,
            ),
          ),
          const Divider(),
          const LocalizedText(
            '逐本设置优先；已启用的阅读插件可提供默认预设。',
            style: TextStyle(fontSize: 11),
          ),
          toggle('autoArchiveRead', '读完自动归档', '只有全部已知章节标为已读时归档，收藏与进度保留', false),
          toggle('warmNextChapter', '预备下一章首屏', '接近章末时准备下一章，关闭预载时不请求', true),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('默认启用条漫连续跨章'),
            value: defaults['continuousStrip'] == true,
            onChanged: (v) => reader('continuousStrip', v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('默认启用双击局部放大'),
            value: defaults['doubleTapZoom'] == true,
            onChanged: (v) => reader('doubleTapZoom', v),
          ),
          ManxiaOpticsSwitchTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('默认显示切章提示'),
            value: defaults['showChapterSwitchToast'] == true,
            onChanged: (v) => reader('showChapterSwitchToast', v),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: DropdownButtonFormField<int>(
              isExpanded: true,
              decoration: const InputDecoration(
                label: LocalizedText('智能离线默认值'),
                helper: LocalizedText('智能离线仅在非计费 Wi-Fi 下下载'),
                helperMaxLines: 2,
              ),
              initialValue:
                  [0, 3, 5, 10].contains(defaults['smartOfflineChapters'])
                  ? (defaults['smartOfflineChapters'] as num).toInt()
                  : 0,
              items: [0, 3, 5, 10]
                  .map(
                    (v) => DropdownMenuItem(
                      value: v,
                      child: LocalizedText(
                        v == 0 ? '关闭智能离线' : '后续 {count} 章',
                        arguments: {'count': v},
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) reader('smartOfflineChapters', v);
              },
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('阅读时保持亮屏'),
            value: defaults['keepAwake'] == true,
            onChanged: (v) => reader('keepAwake', v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const LocalizedText('宽屏默认双页'),
            value: defaults['doublePage'] != false,
            onChanged: (v) => reader('doublePage', v),
          ),
          PreferenceChoice<String>(
            title: '阅读默认背景',
            value: defaults['background'] as String? ?? 'theme',
            choices: const {
              'theme': '跟随应用',
              'ink': '夜墨',
              'paper': '纸白',
              'sepia': '旧纸',
            },
            onChanged: (v) {
              if (v != null) reader('background', v);
            },
          ),
          PreferenceChoice<int>(
            title: '阅读工具栏自动收起',
            value: library.option<int>('chromeTimeout', 0),
            choices: const {0: '手动控制', 3: '3 秒', 5: '5 秒', 8: '8 秒'},
            onChanged: (v) {
              if (v != null) library.setOption('chromeTimeout', v);
            },
          ),
        ],
      ],
    );
  }
}
