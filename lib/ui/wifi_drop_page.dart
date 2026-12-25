import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/file_actions.dart';
import '../data/library.dart';
import '../data/offline_library.dart';
import '../data/opds_client.dart';
import '../platform/wifi_drop.dart';
import 'localized_text.dart';
import 'room_design.dart';

/// Combined Wireless Book Transfer (Wi-Fi Drop LAN Server) & Private Library
/// (OPDS / Komga / Kavita) hub.
class WifiDropAndOpdsPage extends StatefulWidget {
  const WifiDropAndOpdsPage({super.key, required this.library});

  final Library library;

  @override
  State<WifiDropAndOpdsPage> createState() => _WifiDropAndOpdsPageState();
}

class _WifiDropAndOpdsPageState extends State<WifiDropAndOpdsPage> {
  WifiDropServer? _server;
  String? _wifiError;
  final _transfers = <String>[];

  late final _opdsUrlCtrl = TextEditingController(
    text: OpdsServerConfig.fromOptions(widget.library.options).url,
  );
  late final _opdsUserCtrl = TextEditingController(
    text: OpdsServerConfig.fromOptions(widget.library.options).username,
  );
  late final _opdsPassCtrl = TextEditingController(
    text: OpdsServerConfig.fromOptions(widget.library.options).password,
  );
  OpdsFeed? _feed;
  final _feedStack = <String>[];
  bool _loadingFeed = false;
  String? _opdsError;
  String? _downloadingTitle;

  @override
  void dispose() {
    _server?.stop();
    _opdsUrlCtrl.dispose();
    _opdsUserCtrl.dispose();
    _opdsPassCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleWifiServer() async {
    if (_server != null) {
      await _server!.stop();
      if (mounted) setState(() => _server = null);
      return;
    }
    final offline = OfflineLibrary.instance;
    if (offline == null) {
      setState(() => _wifiError = '本地书库尚未就绪');
      return;
    }
    setState(() => _wifiError = null);
    try {
      final server = await startWifiDropServer(
        onUpload: (fileName, bytes) async {
          final comic = await FileActions.importBytes(offline, fileName, bytes);
          if (mounted) {
            setState(() {
              _transfers.insert(0, '已导入：${comic.title}');
            });
          }
          return comic.title;
        },
      );
      if (mounted) setState(() => _server = server);
    } catch (e) {
      if (mounted) setState(() => _wifiError = '$e');
    }
  }

  OpdsServerConfig get _opdsConfig => OpdsServerConfig(
    url: _opdsUrlCtrl.text.trim(),
    username: _opdsUserCtrl.text.trim(),
    password: _opdsPassCtrl.text,
  );

  Future<void> _connectOpds([String? targetUrl, bool pushStack = false]) async {
    final cfg = _opdsConfig;
    final url = targetUrl ?? cfg.url;
    if (!url.startsWith('http')) {
      setState(() => _opdsError = '请输入有效的 Komga / OPDS 地址（http:// 或 https://）');
      return;
    }
    await widget.library.setOption('opdsServer', cfg.toJson());
    setState(() {
      _loadingFeed = true;
      _opdsError = null;
    });
    try {
      final feed = await OpdsClient.fetch(url, cfg);
      if (!mounted) return;
      setState(() {
        if (pushStack) {
          _feedStack.add(url);
        } else if (targetUrl == null) {
          _feedStack
            ..clear()
            ..add(url);
        }
        _feed = feed;
        _loadingFeed = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _opdsError = '$e';
          _loadingFeed = false;
        });
      }
    }
  }

  Future<void> _downloadOpdsEntry(OpdsEntry entry) async {
    final offline = OfflineLibrary.instance;
    if (offline == null || !entry.downloadable) return;
    setState(() => _downloadingTitle = entry.title);
    try {
      final bytes = await OpdsClient.download(
        entry.acquisitionUrl!,
        _opdsConfig,
      );
      final ext = (entry.acquisitionMime ?? '').contains('pdf') ? 'pdf' : 'cbz';
      final comic = await FileActions.importBytes(
        offline,
        '${entry.title}.$ext',
        bytes,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已导入私有漫库作品：${comic.title}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导入失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _downloadingTitle = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final cardBg = dark ? const Color(0xff181A20) : Colors.white;
    final border = scheme.onSurface.withValues(alpha: dark ? .09 : .065);

    return Scaffold(
      appBar: const RoomGlassBar(title: '无线传书与私有漫库'),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
          children: [
            // 1. Wi-Fi Drop LAN Server Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border, width: .8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _RadarBeacon(
                        active: _server != null,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const LocalizedText(
                              'Wi-Fi Drop 局域网传书',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            LocalizedText(
                              '电脑浏览器拖拽 CBZ / ZIP / PDF 秒传进手机书房',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_server != null) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: .08),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                LocalizedText(
                                  '请在同 Wi-Fi 的电脑浏览器打开：',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                SelectableText(
                                  _server!.url,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '复制地址',
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: _server!.url),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: LocalizedText('已复制传书地址')),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded, size: 19),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_wifiError != null) ...[
                    Text(
                      _wifiError!,
                      style: TextStyle(fontSize: 12, color: scheme.error),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const ValueKey('wifi-drop-toggle'),
                      style: FilledButton.styleFrom(
                        backgroundColor: _server != null
                            ? scheme.error
                            : (dark ? Colors.white : const Color(0xff161618)),
                        foregroundColor: _server != null
                            ? Colors.white
                            : (dark ? const Color(0xff161618) : Colors.white),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: _toggleWifiServer,
                      icon: Icon(
                        _server != null
                            ? Icons.stop_circle_outlined
                            : Icons.play_arrow_rounded,
                        size: 19,
                      ),
                      label: LocalizedText(
                        _server != null ? '停止无线传书服务' : '开启局域网 Wi-Fi 传书',
                      ),
                    ),
                  ),
                  if (_transfers.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Divider(height: 1),
                    const SizedBox(height: 8),
                    for (final item in _transfers.take(5))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 15,
                              color: Color(0xff1F9D55),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                item,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 18),
            // 2. OPDS / Komga / Kavita Private Server Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border, width: .8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: const Color(0xff2B7BF4).withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.dns_outlined,
                          color: Color(0xff2B7BF4),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const LocalizedText(
                              'Komga / Kavita / OPDS 私有漫库',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            LocalizedText(
                              '直连 NAS 或自建 OPDS 1.2 漫画库并一键导入书房',
                              style: TextStyle(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _opdsUrlCtrl,
                    decoration: InputDecoration(
                      labelText: 'OPDS 目录地址',
                      hintText: 'http://192.168.1.10:25600/opds/v1.2/catalog',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _opdsUserCtrl,
                          decoration: InputDecoration(
                            labelText: '账号（可选）',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _opdsPassCtrl,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: '密码（可选）',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_opdsError != null) ...[
                    Text(
                      _opdsError!,
                      style: TextStyle(fontSize: 12, color: scheme.error),
                    ),
                    const SizedBox(height: 8),
                  ],
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: _loadingFeed ? null : () => _connectOpds(),
                      icon: _loadingFeed
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.link_rounded, size: 18),
                      label: const LocalizedText('连接并浏览私有漫库'),
                    ),
                  ),
                  if (_feed != null) ...[
                    const SizedBox(height: 14),
                    const Divider(height: 1),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (_feedStack.length > 1)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () {
                              _feedStack.removeLast();
                              _connectOpds(_feedStack.last);
                            },
                            icon: const Icon(Icons.arrow_back_rounded, size: 18),
                          ),
                        Expanded(
                          child: Text(
                            _feed!.title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${_feed!.entries.length} 项',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    for (final entry in _feed!.entries.take(30))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          entry.downloadable
                              ? Icons.menu_book_rounded
                              : Icons.folder_outlined,
                          size: 19,
                          color: entry.downloadable
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                        title: Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: entry.author.isNotEmpty
                            ? Text(
                                entry.author,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              )
                            : null,
                        trailing: _downloadingTitle == entry.title
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(
                                entry.downloadable
                                    ? Icons.download_rounded
                                    : Icons.chevron_right_rounded,
                                size: 18,
                              ),
                        onTap: () {
                          if (entry.downloadable) {
                            _downloadOpdsEntry(entry);
                          } else if (entry.navigable) {
                            _connectOpds(entry.navigationUrl, true);
                          }
                        },
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


class _RadarBeacon extends StatefulWidget {
  const _RadarBeacon({required this.active, required this.color});
  final bool active;
  final Color color;

  @override
  State<_RadarBeacon> createState() => _RadarBeaconState();
}

class _RadarBeaconState extends State<_RadarBeacon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  void _sync() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (widget.active && !reduced) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_RadarBeacon old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 42,
    height: 42,
    child: Stack(
      alignment: Alignment.center,
      children: [
        if (widget.active)
          AnimatedBuilder(
            animation: _pulse,
            builder: (_, _) {
              final t = _pulse.value;
              return Transform.scale(
                scale: 1.0 + t * .55,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: widget.color.withValues(alpha: (1 - t) * .55),
                      width: 1.5,
                    ),
                  ),
                ),
              );
            },
          ),
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: widget.active ? .18 : .10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.wifi_tethering_rounded,
            color: widget.color,
            size: 20,
          ),
        ),
      ],
    ),
  );
}
