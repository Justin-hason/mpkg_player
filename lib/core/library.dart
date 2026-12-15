import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// 媒体库条目：持久化信息 + 播放进度。
class LibraryEntry {
  const LibraryEntry({
    required this.id, required this.mpkgPath, required this.title, required this.sizeBytes,
    required this.modifiedMs, required this.videoPath, required this.videoBytes, this.previewPath,
    this.durationMs = 0, this.lastPositionMs = 0, this.addedAtMs = 0, this.lastPlayedAtMs = 0,
  });
  final String id, mpkgPath, title, videoPath;
  final int sizeBytes, modifiedMs, videoBytes, durationMs, lastPositionMs, addedAtMs, lastPlayedAtMs;
  final String? previewPath;

  File get mpkgFile => File(mpkgPath);
  String get fileName => p.basename(mpkgPath);
  double get progressFraction => durationMs <= 0 ? 0 : (lastPositionMs / durationMs).clamp(0.0, 1.0);

  LibraryEntry copyWith({String? title, String? videoPath, int? videoBytes, String? previewPath, bool clearPreview = false, int? durationMs, int? lastPositionMs, int? lastPlayedAtMs, int? sizeBytes, int? modifiedMs}) => LibraryEntry(
    id: id, mpkgPath: mpkgPath, title: title ?? this.title, sizeBytes: sizeBytes ?? this.sizeBytes,
    modifiedMs: modifiedMs ?? this.modifiedMs, videoPath: videoPath ?? this.videoPath, videoBytes: videoBytes ?? this.videoBytes,
    previewPath: clearPreview ? null : (previewPath ?? this.previewPath), durationMs: durationMs ?? this.durationMs,
    lastPositionMs: lastPositionMs ?? this.lastPositionMs, addedAtMs: addedAtMs, lastPlayedAtMs: lastPlayedAtMs ?? this.lastPlayedAtMs,
  );

  Map<String, dynamic> toJson() => {
    'id': id, 'mpkgPath': mpkgPath, 'title': title, 'sizeBytes': sizeBytes, 'modifiedMs': modifiedMs,
    'videoPath': videoPath, 'videoBytes': videoBytes, 'previewPath': previewPath, 'durationMs': durationMs,
    'lastPositionMs': lastPositionMs, 'addedAtMs': addedAtMs, 'lastPlayedAtMs': lastPlayedAtMs,
  };

  static LibraryEntry? fromJson(Map<String, dynamic> m) {
    if (m['id'] is! String || m['mpkgPath'] is! String || m['videoPath'] is! String) return null;
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    return LibraryEntry(
      id: m['id'], mpkgPath: m['mpkgPath'], title: m['title'] as String? ?? p.basename(m['mpkgPath']),
      sizeBytes: n('sizeBytes'), modifiedMs: n('modifiedMs'), videoPath: m['videoPath'], videoBytes: n('videoBytes'),
      previewPath: m['previewPath'] as String?, durationMs: n('durationMs'), lastPositionMs: n('lastPositionMs'),
      addedAtMs: n('addedAtMs'), lastPlayedAtMs: n('lastPlayedAtMs'),
    );
  }
}

/// 稳定 id：路径 + 大小 + mtime 的 FNV-1a；文件变了就是新条目，避免播到旧缓存。
String stableIdFor(String path, int size, int modifiedMs) {
  var h = 0x811C9DC5;
  for (final c in '$path|$size|$modifiedMs'.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// 媒体库持久化：单 JSON 文件，写临时文件再替换（崩溃不丢库）。
class LibraryStore extends ChangeNotifier {
  LibraryStore(this.rootDir);
  final Directory rootDir;
  final List<LibraryEntry> _entries = [];
  bool _loaded = false;

  List<LibraryEntry> get entries {
    final list = [..._entries]..sort((a, b) {
      final r = b.lastPlayedAtMs.compareTo(a.lastPlayedAtMs);
      return r != 0 ? r : b.addedAtMs.compareTo(a.addedAtMs);
    });
    return List.unmodifiable(list);
  }

  bool get isLoaded => _loaded;
  File get _file => File(p.join(rootDir.path, 'library.json'));

  Future<void> load() async {
    await rootDir.create(recursive: true);
    try {
      final decoded = json.decode(await _file.readAsString());
      if (decoded is List) {
        final seen = <String>{};
        for (final item in decoded) {
          if (item is Map) {
            final e = LibraryEntry.fromJson(Map<String, dynamic>.from(item));
            if (e != null && seen.add(e.id)) _entries.add(e);
          }
        }
      }
    } catch (_) {
      // 无库文件或损坏：从空库开始，不影响播放能力。
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _saveChain = Future<void>.value();

  /// 串行落盘：进度定时保存、touch、upsert 可能同时触发，共用同一个 `.tmp`
  /// 并发写会把临时文件写花或 rename 失败，所以排队依次执行。
  Future<void> save() {
    final next = _saveChain.then((_) => _write());
    _saveChain = next.catchError((Object e) {
      debugPrint('[mpkg] library save failed: $e');
    });
    return next;
  }

  Future<void> _write() async {
    await rootDir.create(recursive: true);
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(json.encode(_entries.map((e) => e.toJson()).toList()));
    try {
      await tmp.rename(_file.path);
    } on FileSystemException {
      if (await _file.exists()) await _file.delete();
      await tmp.rename(_file.path);
    }
  }

  LibraryEntry? byId(String id) {
    for (final e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  Future<LibraryEntry> upsert(LibraryEntry entry) async {
    final i = _entries.indexWhere((e) => e.id == entry.id);
    i >= 0 ? _entries[i] = entry : _entries.add(entry);
    notifyListeners();
    await save();
    return entry;
  }

  Future<void> remove(String id) async {
    _entries.removeWhere((e) => e.id == id);
    notifyListeners();
    await save();
  }

  Future<void> updateProgress(String id, {required int positionMs, int? durationMs}) async {
    final i = _entries.indexWhere((e) => e.id == id);
    if (i < 0) return;
    _entries[i] = _entries[i].copyWith(lastPositionMs: positionMs, durationMs: durationMs);
    notifyListeners();
    await save();
  }

  Future<void> touch(String id) async {
    final i = _entries.indexWhere((e) => e.id == id);
    if (i < 0) return;
    _entries[i] = _entries[i].copyWith(lastPlayedAtMs: DateTime.now().millisecondsSinceEpoch);
    notifyListeners();
    await save();
  }
}
