import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import '../platform/blob_store.dart';
import '../platform/storage.dart';
import 'comic.dart';
import 'library.dart';

/// A captured manga frame / highlight moment saved from the reader.
class HighlightClip {
  const HighlightClip({
    required this.id,
    required this.comicPath,
    required this.comicTitle,
    required this.sourceId,
    required this.cover,
    required this.chapterPath,
    required this.chapterTitle,
    required this.page,
    required this.imageUrl,
    required this.blobKey,
    required this.note,
    required this.createdAt,
  });

  final String id;
  final String comicPath;
  final String comicTitle;
  final String sourceId;
  final String cover;
  final String chapterPath;
  final String chapterTitle;
  final int page;
  final String imageUrl;
  final String blobKey;
  final String note;
  final int createdAt;

  Comic get comic => Comic(
    path: comicPath,
    title: comicTitle,
    cover: cover,
    sourceId: sourceId,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'comicPath': comicPath,
    'comicTitle': comicTitle,
    'sourceId': sourceId,
    'cover': cover,
    'chapterPath': chapterPath,
    'chapterTitle': chapterTitle,
    'page': page,
    'imageUrl': imageUrl,
    'blobKey': blobKey,
    'note': note,
    'createdAt': createdAt,
  };

  static HighlightClip? fromJson(Map<String, dynamic> m) {
    final id = m['id'];
    final comicPath = m['comicPath'];
    final comicTitle = m['comicTitle'];
    final chapterPath = m['chapterPath'];
    final chapterTitle = m['chapterTitle'];
    if (id is! String ||
        comicPath is! String ||
        comicTitle is! String ||
        chapterPath is! String ||
        chapterTitle is! String) {
      return null;
    }
    return HighlightClip(
      id: id,
      comicPath: comicPath,
      comicTitle: comicTitle,
      sourceId: m['sourceId'] is String ? m['sourceId'] as String : 'dm5',
      cover: m['cover'] is String ? m['cover'] as String : '',
      chapterPath: chapterPath,
      chapterTitle: chapterTitle,
      page: (m['page'] as num?)?.toInt() ?? 0,
      imageUrl: m['imageUrl'] is String ? m['imageUrl'] as String : '',
      blobKey: m['blobKey'] is String ? m['blobKey'] as String : '',
      note: m['note'] is String ? m['note'] as String : '',
      createdAt: (m['createdAt'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Manages Highlight Clips metadata (in Library options) and local PNG frames.
class HighlightClipStore {
  HighlightClipStore({BlobStore? store}) : _provided = store;
  static final shared = HighlightClipStore();

  final BlobStore? _provided;
  Future<BlobStore>? _pending;
  final Map<String, Uint8List> _mem = {};

  Future<BlobStore> get _store => _pending ??= _provided != null
      ? Future.value(_provided)
      : createWallpaperStore();

  static List<HighlightClip> all(Library library) {
    final raw = library.options['highlightClips'];
    if (raw is! List) return const [];
    final out = <HighlightClip>[];
    for (final entry in raw) {
      if (entry is Map) {
        final clip = HighlightClip.fromJson(Map<String, dynamic>.from(entry));
        if (clip != null) out.add(clip);
      }
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  Future<Uint8List?> readImage(String blobKey) async {
    if (blobKey.isEmpty) return null;
    if (_mem.containsKey(blobKey)) return _mem[blobKey];
    try {
      final bytes = await (await _store).read(blobKey);
      if (bytes != null) {
        if (_mem.length > 24) _mem.remove(_mem.keys.first);
        _mem[blobKey] = bytes;
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<HighlightClip> saveClip(
    Library library, {
    required Comic comic,
    required Chapter chapter,
    required int page,
    required String imageUrl,
    Uint8List? pngBytes,
    String note = '',
  }) async {
    var blobKey = '';
    if (pngBytes != null && pngBytes.isNotEmpty) {
      blobKey = 'clip_${sha256.convert(pngBytes).toString().substring(0, 24)}';
      try {
        await (await _store).write(blobKey, pngBytes);
        _mem[blobKey] = pngBytes;
      } catch (_) {
        blobKey = '';
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final clip = HighlightClip(
      id: 'clip-$now-${comic.path.hashCode.abs()}',
      comicPath: comic.path,
      comicTitle: comic.title,
      sourceId: comic.sourceId,
      cover: comic.cover,
      chapterPath: chapter.path,
      chapterTitle: chapter.title,
      page: page,
      imageUrl: imageUrl,
      blobKey: blobKey,
      note: note.trim(),
      createdAt: now,
    );
    final list = [clip, ...all(library)];
    final trimmed = list.length > 80 ? list.sublist(0, 80) : list;
    await library.setOption(
      'highlightClips',
      [for (final c in trimmed) c.toJson()],
    );
    return clip;
  }

  Future<void> deleteClip(Library library, HighlightClip clip) async {
    final next = all(library).where((c) => c.id != clip.id).toList();
    await library.setOption(
      'highlightClips',
      [for (final c in next) c.toJson()],
    );
    if (clip.blobKey.isNotEmpty &&
        !next.any((c) => c.blobKey == clip.blobKey)) {
      _mem.remove(clip.blobKey);
      try {
        await (await _store).delete(clip.blobKey);
      } catch (_) {}
    }
  }
}
