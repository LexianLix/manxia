import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'dm5_source.dart';
import 'offline_library.dart';
import 'script_source_policy.dart';
import '../platform/script_source_http.dart';

/// A single detected & translated speech bubble in normalized [0..1] image coords.
class TranslatedBubble {
  const TranslatedBubble({
    required this.ymin,
    required this.xmin,
    required this.ymax,
    required this.xmax,
    required this.original,
    required this.translated,
  });

  final double ymin;
  final double xmin;
  final double ymax;
  final double xmax;
  final String original;
  final String translated;

  double get width => (xmax - xmin).clamp(0.05, 0.96);
  double get height => (ymax - ymin).clamp(0.035, 0.96);

  /// Tall & narrow manga speech balloons with CJK text render naturally vertically.
  bool get preferVertical {
    if (height < width * 1.45) return false;
    return RegExp(r'[\u4E00-\u9FFF\u3040-\u30FF]').hasMatch(translated) &&
        !RegExp(r'[A-Za-z]{4,}').hasMatch(translated);
  }

  Map<String, dynamic> toJson() => {
    'box': [ymin, xmin, ymax, xmax],
    'src': original,
    'zh': translated,
  };

  static TranslatedBubble? fromRaw(Map<String, dynamic> raw) {
    final box = raw['box'];
    final translated = (raw['zh'] ?? raw['translated'] ?? raw['text'] ?? '')
        .toString()
        .trim();
    if (translated.isEmpty || box is! List || box.length < 4) return null;
    double norm(dynamic v) {
      final n = (v is num) ? v.toDouble() : double.tryParse('$v') ?? 0;
      return n > 1.5 ? (n / 1000.0).clamp(0.0, 1.0) : n.clamp(0.0, 1.0);
    }

    final y1 = norm(box[0]);
    final x1 = norm(box[1]);
    final y2 = norm(box[2]);
    final x2 = norm(box[3]);
    final ymin = y1 < y2 ? y1 : y2;
    final ymax = y1 < y2 ? y2 : y1;
    final xmin = x1 < x2 ? x1 : x2;
    final xmax = x1 < x2 ? x2 : x1;
    if ((ymax - ymin) < 0.015 || (xmax - xmin) < 0.015) return null;
    return TranslatedBubble(
      ymin: ymin,
      xmin: xmin,
      ymax: ymax,
      xmax: xmax,
      original: (raw['src'] ?? raw['original'] ?? '').toString().trim(),
      translated: translated,
    );
  }
}

class MangaTranslationResult {
  const MangaTranslationResult({
    required this.url,
    required this.bubbles,
    required this.targetLang,
  });

  final String url;
  final List<TranslatedBubble> bubbles;
  final String targetLang;

  Map<String, dynamic> toJson() => {
    'url': url,
    'targetLang': targetLang,
    'bubbles': [for (final b in bubbles) b.toJson()],
  };

  static MangaTranslationResult? fromJson(Map<String, dynamic> map) {
    final url = map['url'];
    final targetLang = map['targetLang'];
    final list = map['bubbles'];
    if (url is! String || targetLang is! String || list is! List) return null;
    final bubbles = <TranslatedBubble>[];
    for (final entry in list) {
      if (entry is Map) {
        final b = TranslatedBubble.fromRaw(Map<String, dynamic>.from(entry));
        if (b != null) bubbles.add(b);
      }
    }
    return MangaTranslationResult(
      url: url,
      bubbles: bubbles,
      targetLang: targetLang,
    );
  }
}

class MangaTranslatorConfig {
  const MangaTranslatorConfig({
    this.provider = 'gemini',
    this.apiKey = '',
    this.endpoint = '',
    this.model = 'gemini-2.5-flash',
    this.targetLang = '简体中文',
    this.autoTranslate = false,
    this.displayMode = 'bubble',
  });

  final String provider; // 'gemini' | 'openai'
  final String apiKey;
  final String endpoint;
  final String model;
  final String targetLang;
  final bool autoTranslate;
  final String displayMode; // 'bubble' | 'panel'

  bool get configured => apiKey.trim().isNotEmpty;

  String get effectiveEndpoint {
    if (endpoint.trim().isNotEmpty) return endpoint.trim();
    return provider == 'gemini'
        ? 'https://generativelanguage.googleapis.com/v1beta'
        : 'https://api.siliconflow.cn/v1/chat/completions';
  }

  String get effectiveModel {
    if (model.trim().isNotEmpty) return model.trim();
    return provider == 'gemini'
        ? 'gemini-2.5-flash'
        : 'Qwen/Qwen2.5-VL-72B-Instruct';
  }

  factory MangaTranslatorConfig.fromOptions(Map<String, dynamic> options) {
    final map = options['translator'];
    if (map is! Map) return const MangaTranslatorConfig();
    return MangaTranslatorConfig(
      provider: map['provider'] is String ? map['provider'] as String : 'gemini',
      apiKey: map['apiKey'] is String ? map['apiKey'] as String : '',
      endpoint: map['endpoint'] is String ? map['endpoint'] as String : '',
      model: map['model'] is String
          ? map['model'] as String
          : 'gemini-2.5-flash',
      targetLang: map['targetLang'] is String
          ? map['targetLang'] as String
          : '简体中文',
      autoTranslate: map['autoTranslate'] == true,
      displayMode: map['displayMode'] == 'panel' ? 'panel' : 'bubble',
    );
  }

  Map<String, dynamic> toJson() => {
    'provider': provider,
    'apiKey': apiKey,
    'endpoint': endpoint,
    'model': model,
    'targetLang': targetLang,
    'autoTranslate': autoTranslate,
    'displayMode': displayMode,
  };

  MangaTranslatorConfig copyWith({
    String? provider,
    String? apiKey,
    String? endpoint,
    String? model,
    String? targetLang,
    bool? autoTranslate,
    String? displayMode,
  }) => MangaTranslatorConfig(
    provider: provider ?? this.provider,
    apiKey: apiKey ?? this.apiKey,
    endpoint: endpoint ?? this.endpoint,
    model: model ?? this.model,
    targetLang: targetLang ?? this.targetLang,
    autoTranslate: autoTranslate ?? this.autoTranslate,
    displayMode: displayMode ?? this.displayMode,
  );
}

class MangaTranslatorException implements Exception {
  const MangaTranslatorException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Real-time AI comic page translator with persistent disk LRU cache and
/// deduplicated background next-page pre-translation.
class MangaTranslatorService {
  MangaTranslatorService._();
  static final MangaTranslatorService instance = MangaTranslatorService._();

  static const _diskKey = 'manxia.translation.cache.v1';
  static const _maxDiskEntries = 60;

  final Map<String, MangaTranslationResult> _cache = {};
  final Map<String, Future<MangaTranslationResult>> _inFlight = {};
  SharedPreferences? _prefs;
  bool _hydrated = false;

  String _cacheKey(String url, String targetLang) => '$targetLang|$url';

  void attachPrefs(SharedPreferences prefs) {
    _prefs = prefs;
    if (_hydrated) return;
    _hydrated = true;
    final raw = prefs.getString(_diskKey);
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is Map) {
            final res = MangaTranslationResult.fromJson(
              Map<String, dynamic>.from(item),
            );
            if (res != null) {
              _cache[_cacheKey(res.url, res.targetLang)] = res;
            }
          }
        }
      }
    } catch (_) {
      // Corrupt cache entries are safely ignored.
    }
  }

  Future<void> _persistCache() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      final entries = _cache.values.toList();
      final trimmed = entries.length > _maxDiskEntries
          ? entries.sublist(entries.length - _maxDiskEntries)
          : entries;
      await prefs.setString(
        _diskKey,
        jsonEncode([for (final e in trimmed) e.toJson()]),
      );
    } catch (_) {}
  }

  MangaTranslationResult? cached(String url, String targetLang) =>
      _cache[_cacheKey(url, targetLang)];

  /// Returns all currently cached results for [targetLang] keyed by image URL.
  Map<String, MangaTranslationResult> resultsForLanguage(String targetLang) {
    final out = <String, MangaTranslationResult>{};
    for (final entry in _cache.values) {
      if (entry.targetLang == targetLang) {
        out[entry.url] = entry;
      }
    }
    return out;
  }

  void clearCache() {
    _cache.clear();
    _prefs?.remove(_diskKey);
  }

  /// Silently pre-translates a page in the background if not already cached.
  Future<MangaTranslationResult?> prefetchPage({
    required String url,
    required bool web,
    required MangaTranslatorConfig config,
  }) async {
    if (!config.configured) return null;
    final key = _cacheKey(url, config.targetLang);
    if (_cache.containsKey(key)) return _cache[key];
    try {
      return await translatePage(url: url, web: web, config: config);
    } catch (_) {
      return null;
    }
  }

  static String _buildPrompt(String targetLang) =>
      '''You are a professional manga/comic translator and typesetter.
Detect every speech bubble, narration box, and prominent dialogue text on this comic page, and translate it naturally into $targetLang.
Return STRICT JSON ONLY (no markdown, no explanation) in this exact format:
{"bubbles":[{"box":[ymin,xmin,ymax,xmax],"src":"original text","zh":"translated text"}]}
Rules:
1. Coordinates ymin,xmin,ymax,xmax must be integers in [0, 1000] relative to image height/width.
2. Keep translations concise, idiomatic, and matching manga tone so they fit inside the speech bubble.
3. Order bubbles in natural reading order.
4. If the page has no dialogue text (pure artwork), return {"bubbles":[]}.''';

  Future<Uint8List> _loadPageBytes(String url, bool web) async {
    if (url.startsWith('offline:')) {
      final bytes = await OfflineLibrary.instance?.read(url.substring(8));
      if (bytes == null || bytes.isEmpty) {
        throw const MangaTranslatorException('离线图片无法读取');
      }
      return bytes;
    }
    if (url.startsWith(scriptImagePrefix)) {
      final uri = decodeScriptImage(url);
      return fetchScriptResource(uri, maxBytes: 20 * 1024 * 1024, image: true);
    }
    final target = web && url.startsWith('https://')
        ? Uri.base.resolve('/api/image').replace(queryParameters: {'url': url})
        : Uri.parse(url);
    final res = await http
        .get(target, headers: web ? null : Dm5Source.headersForImage(url))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300 || res.bodyBytes.isEmpty) {
      throw MangaTranslatorException('读取漫画原图失败（HTTP ${res.statusCode}）');
    }
    return res.bodyBytes;
  }

  String _guessMime(Uint8List bytes) {
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45) {
      return 'image/webp';
    }
    return 'image/jpeg';
  }

  Future<MangaTranslationResult> translatePage({
    required String url,
    required bool web,
    required MangaTranslatorConfig config,
    bool forceRefresh = false,
    http.Client? client,
  }) async {
    if (!config.configured) {
      throw const MangaTranslatorException('请先配置 AI 翻译接口 Key');
    }
    final key = _cacheKey(url, config.targetLang);
    if (!forceRefresh && _cache.containsKey(key)) {
      return _cache[key]!;
    }
    if (!forceRefresh && _inFlight.containsKey(key)) {
      return _inFlight[key]!;
    }
    final future = _runTranslate(
      url: url,
      web: web,
      config: config,
      key: key,
      client: client,
    );
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[key], future)) {
        _inFlight.remove(key);
      }
    }
  }

  Future<MangaTranslationResult> _runTranslate({
    required String url,
    required bool web,
    required MangaTranslatorConfig config,
    required String key,
    http.Client? client,
  }) async {
    final bytes = await _loadPageBytes(url, web);
    final mime = _guessMime(bytes);
    final b64 = base64Encode(bytes);
    final prompt = _buildPrompt(config.targetLang);
    final httpClient = client ?? http.Client();
    try {
      final String rawText;
      if (config.provider == 'gemini') {
        final base = config.effectiveEndpoint.replaceAll(RegExp(r'/+$'), '');
        final uri = Uri.parse(
          '$base/models/${config.effectiveModel}:generateContent?key=${Uri.encodeQueryComponent(config.apiKey.trim())}',
        );
        final resp = await httpClient
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': prompt},
                      {
                        'inline_data': {'mime_type': mime, 'data': b64},
                      },
                    ],
                  },
                ],
                'generationConfig': {
                  'temperature': 0.2,
                  'responseMimeType': 'application/json',
                },
              }),
            )
            .timeout(const Duration(seconds: 45));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw MangaTranslatorException(
            'Gemini 翻译失败（${resp.statusCode}）：${_extractError(resp.body)}',
          );
        }
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final candidates = decoded['candidates'] as List?;
        final parts =
            (candidates?.firstOrNull?['content']?['parts'] as List?) ?? const [];
        rawText = parts
            .whereType<Map>()
            .map((p) => p['text']?.toString() ?? '')
            .join('\n');
      } else {
        final uri = Uri.parse(config.effectiveEndpoint);
        final resp = await httpClient
            .post(
              uri,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer ${config.apiKey.trim()}',
              },
              body: jsonEncode({
                'model': config.effectiveModel,
                'temperature': 0.2,
                'messages': [
                  {
                    'role': 'user',
                    'content': [
                      {'type': 'text', 'text': prompt},
                      {
                        'type': 'image_url',
                        'image_url': {'url': 'data:$mime;base64,$b64'},
                      },
                    ],
                  },
                ],
              }),
            )
            .timeout(const Duration(seconds: 45));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw MangaTranslatorException(
            '视觉模型翻译失败（${resp.statusCode}）：${_extractError(resp.body)}',
          );
        }
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final choices = decoded['choices'] as List?;
        rawText = choices?.firstOrNull?['message']?['content']?.toString() ?? '';
      }

      final bubbles = parseBubbles(rawText);
      final result = MangaTranslationResult(
        url: url,
        bubbles: bubbles,
        targetLang: config.targetLang,
      );
      if (_cache.length >= 120) _cache.remove(_cache.keys.first);
      _cache[key] = result;
      await _persistCache();
      return result;
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static String _extractError(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] != null) {
          return err['message'].toString();
        }
        if (decoded['message'] != null) return decoded['message'].toString();
      }
    } catch (_) {}
    return body.length > 120 ? '${body.substring(0, 120)}...' : body;
  }

  static List<TranslatedBubble> parseBubbles(String rawText) {
    final cleaned = rawText
        .replaceAll(RegExp(r'^```(?:json)?\s*', multiLine: true), '')
        .replaceAll(RegExp(r'```\s*$', multiLine: true), '')
        .trim();
    final start = cleaned.indexOf('{');
    final end = cleaned.lastIndexOf('}');
    if (start < 0 || end <= start) return const [];
    try {
      final parsed = jsonDecode(cleaned.substring(start, end + 1));
      if (parsed is Map && parsed['bubbles'] is List) {
        final out = <TranslatedBubble>[];
        for (final entry in parsed['bubbles'] as List) {
          if (entry is Map) {
            final bubble = TranslatedBubble.fromRaw(
              Map<String, dynamic>.from(entry),
            );
            if (bubble != null) out.add(bubble);
          }
        }
        return out;
      }
    } catch (_) {
      return const [];
    }
    return const [];
  }
}
