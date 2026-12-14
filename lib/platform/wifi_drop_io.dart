import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'wifi_drop.dart';

class _IoWifiDropServer implements WifiDropServer {
  _IoWifiDropServer(this._server, this.url);

  final HttpServer _server;
  @override
  final String url;
  bool _running = true;

  @override
  bool get running => _running;

  @override
  Future<void> stop() async {
    _running = false;
    await _server.close(force: true);
  }
}

Future<String> _resolveLanIp() async {
  try {
    final interfaces = await NetworkInterface.list(
      includeLinkLocal: false,
      type: InternetAddressType.IPv4,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (!addr.isLoopback &&
            (addr.address.startsWith('192.168.') ||
                addr.address.startsWith('10.') ||
                addr.address.startsWith('172.'))) {
          return addr.address;
        }
      }
    }
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (!addr.isLoopback) return addr.address;
      }
    }
  } catch (_) {}
  return '127.0.0.1';
}

Future<WifiDropServer> startWifiDropServer({
  required WifiDropUploadHandler onUpload,
  int port = 8088,
}) async {
  HttpServer server;
  try {
    server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  } catch (_) {
    server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
  }
  final ip = await _resolveLanIp();
  final handle = _IoWifiDropServer(server, 'http://$ip:${server.port}');

  unawaited(() async {
    await for (final req in server) {
      try {
        if (req.method == 'GET' && (req.uri.path == '/' || req.uri.path.isEmpty)) {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(_uploadPageHtml);
          await req.response.close();
          continue;
        }
        if (req.method == 'POST' && req.uri.path == '/upload') {
          final rawName = req.uri.queryParameters['name'] ?? 'comic.cbz';
          final safeName = Uri.decodeComponent(rawName)
              .replaceAll(RegExp(r'[/\\:*?"<>|]'), '_')
              .trim();
          final builder = BytesBuilder(copy: false);
          await for (final chunk in req) {
            builder.add(chunk);
            if (builder.length > 256 * 1024 * 1024) {
              req.response
                ..statusCode = HttpStatus.requestEntityTooLarge
                ..headers.contentType = ContentType.json
                ..write(jsonEncode({'ok': false, 'error': '单文件超过 256MB 限制'}));
              await req.response.close();
              return;
            }
          }
          final title = await onUpload(
            safeName.isEmpty ? 'comic.cbz' : safeName,
            builder.takeBytes(),
          );
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': true, 'title': title}));
          await req.response.close();
          continue;
        }
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      } catch (e) {
        try {
          req.response
            ..statusCode = HttpStatus.badRequest
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': false, 'error': '$e'}));
          await req.response.close();
        } catch (_) {}
      }
    }
  }());

  return handle;
}

const _uploadPageHtml = '''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>漫匣 Wi-Fi 无线传书</title>
<style>
  * { box-sizing: border-box; font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif; }
  body { margin: 0; min-height: 100vh; background: #F8F8F6; color: #161618; display: flex; align-items: center; justify-content: center; padding: 24px; }
  .card { width: 100%; max-width: 520px; background: #FFF; border-radius: 24px; border: 1px solid rgba(0,0,0,.07); padding: 32px 28px; box-shadow: 0 18px 40px rgba(0,0,0,.06); }
  h1 { margin: 0 0 8px; font-size: 24px; }
  p.sub { margin: 0 0 22px; color: #6E6E76; font-size: 14px; line-height: 1.5; }
  .drop { border: 2px dashed rgba(229,72,63,.45); background: #FFF8F7; border-radius: 18px; padding: 42px 20px; text-align: center; cursor: pointer; transition: all .2s; }
  .drop.over { border-color: #E5483F; background: #FFEDEB; transform: scale(1.01); }
  .btn { display: inline-block; margin-top: 14px; background: #161618; color: #FFF; border-radius: 999px; padding: 10px 22px; font-weight: 600; font-size: 14px; }
  #log { margin-top: 20px; font-size: 13px; color: #444; display: flex; flex-direction: column; gap: 8px; }
  .row { display: flex; justify-content: space-between; padding: 10px 14px; border-radius: 12px; background: #F4F4F1; }
  .ok { color: #198754; font-weight: 600; }
  .err { color: #E5483F; font-weight: 600; }
</style>
</head>
<body>
<div class="card">
  <h1>漫匣 · Wi-Fi 无线传书</h1>
  <p class="sub">把电脑里的 <b>.cbz / .zip / .pdf</b> 漫画直接拖进下方区域，即可通过局域网秒传进手机书房（无需数据线）。</p>
  <label class="drop" id="drop">
    <div style="font-size:15px;font-weight:600;">拖拽漫画压缩包或 PDF 到这里</div>
    <div style="font-size:12px;color:#787880;margin-top:6px;">支持多选批量导入 · 单文件上限 256MB</div>
    <div class="btn">选择本地漫画文件</div>
    <input id="file" type="file" multiple accept=".cbz,.zip,.pdf" style="display:none" />
  </label>
  <div id="log"></div>
</div>
<script>
const drop = document.getElementById('drop');
const input = document.getElementById('file');
const log = document.getElementById('log');
async function sendFiles(files) {
  for (const f of files) {
    const row = document.createElement('div');
    row.className = 'row';
    row.innerHTML = '<span>' + f.name + '</span><span>传输中…</span>';
    log.prepend(row);
    try {
      const res = await fetch('/upload?name=' + encodeURIComponent(f.name), { method: 'POST', body: f });
      const data = await res.json();
      if (data.ok) {
        row.lastChild.className = 'ok';
        row.lastChild.textContent = '已导入：' + data.title;
      } else {
        row.lastChild.className = 'err';
        row.lastChild.textContent = data.error || '导入失败';
      }
    } catch (e) {
      row.lastChild.className = 'err';
      row.lastChild.textContent = '连接中断';
    }
  }
}
input.onchange = () => sendFiles(input.files);
drop.ondragover = (e) => { e.preventDefault(); drop.classList.add('over'); };
drop.ondragleave = () => drop.classList.remove('over');
drop.ondrop = (e) => { e.preventDefault(); drop.classList.remove('over'); sendFiles(e.dataTransfer.files); };
</script>
</body>
</html>''';
