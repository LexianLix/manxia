import 'dart:convert';
import 'dart:typed_data';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

class OpdsServerConfig {
  const OpdsServerConfig({
    this.name = '',
    this.url = '',
    this.username = '',
    this.password = '',
  });

  final String name;
  final String url;
  final String username;
  final String password;

  bool get valid => url.trim().startsWith('http');

  Map<String, String> get headers {
    if (username.trim().isEmpty && password.trim().isEmpty) return const {};
    final token = base64Encode(utf8.encode('${username.trim()}:$password'));
    return {'Authorization': 'Basic $token'};
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'url': url,
    'username': username,
    'password': password,
  };

  static OpdsServerConfig fromOptions(Map<String, dynamic> options) {
    final m = options['opdsServer'];
    if (m is! Map) return const OpdsServerConfig();
    return OpdsServerConfig(
      name: m['name'] is String ? m['name'] as String : '',
      url: m['url'] is String ? m['url'] as String : '',
      username: m['username'] is String ? m['username'] as String : '',
      password: m['password'] is String ? m['password'] as String : '',
    );
  }
}

class OpdsEntry {
  const OpdsEntry({
    required this.title,
    this.summary = '',
    this.author = '',
    this.navigationUrl,
    this.acquisitionUrl,
    this.acquisitionMime,
    this.thumbnailUrl,
  });

  final String title;
  final String summary;
  final String author;
  final String? navigationUrl;
  final String? acquisitionUrl;
  final String? acquisitionMime;
  final String? thumbnailUrl;

  bool get downloadable =>
      acquisitionUrl != null && acquisitionUrl!.isNotEmpty;
  bool get navigable => navigationUrl != null && navigationUrl!.isNotEmpty;
}

class OpdsFeed {
  const OpdsFeed({required this.title, required this.entries});
  final String title;
  final List<OpdsEntry> entries;
}

/// Lightweight Atom/OPDS 1.2 client for Komga, Kavita, Calibre-Web & LANraragi.
class OpdsClient {
  static Future<OpdsFeed> fetch(
    String feedUrl,
    OpdsServerConfig config, {
    http.Client? client,
  }) async {
    final uri = Uri.parse(feedUrl);
    final c = client ?? http.Client();
    try {
      final res = await c
          .get(uri, headers: config.headers)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw FormatException('连接 OPDS 失败（HTTP ${res.statusCode}）');
      }
      return parseFeed(utf8.decode(res.bodyBytes, allowMalformed: true), uri);
    } finally {
      if (client == null) c.close();
    }
  }

  static Future<Uint8List> download(
    String fileUrl,
    OpdsServerConfig config, {
    http.Client? client,
  }) async {
    final c = client ?? http.Client();
    try {
      final res = await c
          .get(Uri.parse(fileUrl), headers: config.headers)
          .timeout(const Duration(seconds: 60));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw FormatException('下载失败（HTTP ${res.statusCode}）');
      }
      return res.bodyBytes;
    } finally {
      if (client == null) c.close();
    }
  }

  static OpdsFeed parseFeed(String xml, Uri baseUri) {
    final doc = html_parser.parse(xml);
    final feedTitle = doc.querySelector('feed > title')?.text.trim() ?? 'OPDS 漫库';
    final entries = <OpdsEntry>[];
    for (final el in doc.querySelectorAll('entry')) {
      final title = el.querySelector('title')?.text.trim() ?? '';
      if (title.isEmpty) continue;
      final summary =
          (el.querySelector('summary') ?? el.querySelector('content'))
              ?.text
              .trim() ??
          '';
      final author = el.querySelector('author > name')?.text.trim() ?? '';
      String? navUrl;
      String? acqUrl;
      String? acqMime;
      String? thumb;
      for (final link in el.querySelectorAll('link')) {
        final href = link.attributes['href'];
        if (href == null || href.isEmpty) continue;
        final resolved = baseUri.resolve(href).toString();
        final rel = (link.attributes['rel'] ?? '').toLowerCase();
        final type = (link.attributes['type'] ?? '').toLowerCase();
        if (rel.contains('image') || rel.contains('thumbnail')) {
          thumb ??= resolved;
        } else if (rel.contains('acquisition') ||
            type.contains('cbz') ||
            type.contains('zip') ||
            type.contains('pdf')) {
          acqUrl ??= resolved;
          acqMime ??= type;
        } else if (type.contains('atom+xml') || rel == 'subsection') {
          navUrl ??= resolved;
        }
      }
      entries.add(
        OpdsEntry(
          title: title,
          summary: summary,
          author: author,
          navigationUrl: navUrl,
          acquisitionUrl: acqUrl,
          acquisitionMime: acqMime,
          thumbnailUrl: thumb,
        ),
      );
    }
    return OpdsFeed(title: feedTitle, entries: entries);
  }
}
