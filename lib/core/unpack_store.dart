import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// 解包记录：只保存元信息和最近一次输出位置；
/// 本工具不会删除、移动或修改已经解包出来的文件。
class UnpackRecord {
  const UnpackRecord({
    required this.id,
    required this.mpkgPath,
    required this.title,
    required this.sizeBytes,
    required this.modifiedMs,
    required this.entryCount,
    required this.totalBytes,
    this.addedAtMs = 0,
    this.lastUnpackedAtMs = 0,
    this.lastOutputDir,
  });

  final String id, mpkgPath, title;
  final int sizeBytes, modifiedMs, entryCount, totalBytes, addedAtMs, lastUnpackedAtMs;
  final String? lastOutputDir;

  File get mpkgFile => File(mpkgPath);
  String get fileName => p.basename(mpkgPath);
  bool get hasOutput => lastOutputDir != null && lastOutputDir!.isNotEmpty;
  String get outputFolderName => lastOutputDir == null ? '' : p.basename(lastOutputDir!);

  UnpackRecord copyWith({
    String? title,
    int? sizeBytes,
    int? modifiedMs,
    int? entryCount,
    int? totalBytes,
    int? addedAtMs,
    int? lastUnpackedAtMs,
    String? lastOutputDir,
  }) => UnpackRecord(
    id: id,
    mpkgPath: mpkgPath,
    title: title ?? this.title,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    modifiedMs: modifiedMs ?? this.modifiedMs,
    entryCount: entryCount ?? this.entryCount,
    totalBytes: totalBytes ?? this.totalBytes,
    addedAtMs: addedAtMs ?? this.addedAtMs,
    lastUnpackedAtMs: lastUnpackedAtMs ?? this.lastUnpackedAtMs,
    lastOutputDir: lastOutputDir ?? this.lastOutputDir,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'mpkgPath': mpkgPath,
    'title': title,
    'sizeBytes': sizeBytes,
    'modifiedMs': modifiedMs,
    'entryCount': entryCount,
    'totalBytes': totalBytes,
    'addedAtMs': addedAtMs,
    'lastUnpackedAtMs': lastUnpackedAtMs,
    'lastOutputDir': lastOutputDir,
  };

  static UnpackRecord? fromJson(Map<String, dynamic> m) {
    if (m['id'] is! String || m['mpkgPath'] is! String) return null;
    int n(String k) => (m[k] as num?)?.toInt() ?? 0;
    final path = m['mpkgPath'] as String;
    return UnpackRecord(
      id: m['id'] as String,
      mpkgPath: path,
      title: (m['title'] as String?)?.trim().isNotEmpty == true ? (m['title'] as String).trim() : p.basenameWithoutExtension(path),
      sizeBytes: n('sizeBytes'),
      modifiedMs: n('modifiedMs'),
      entryCount: n('entryCount'),
      totalBytes: n('totalBytes'),
      addedAtMs: n('addedAtMs'),
      lastUnpackedAtMs: n('lastUnpackedAtMs'),
      lastOutputDir: m['lastOutputDir'] as String?,
    );
  }
}

/// 稳定 id：路径 + 大小 + mtime 的 FNV-1a；同一个路径换成新封包会生成新记录。
String stableIdFor(String path, int size, int modifiedMs) {
  var h = 0x811C9DC5;
  for (final c in '$path|$size|$modifiedMs'.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// 解包记录持久化：单 JSON 文件，写临时文件再替换（崩溃不丢记录）。
class UnpackStore extends ChangeNotifier {
  UnpackStore(this.rootDir);
  final Directory rootDir;
  final List<UnpackRecord> _entries = [];
  bool _loaded = false;

  List<UnpackRecord> get entries {
    final list = [..._entries]..sort((a, b) {
      final r = b.lastUnpackedAtMs.compareTo(a.lastUnpackedAtMs);
      return r != 0 ? r : b.addedAtMs.compareTo(a.addedAtMs);
    });
    return List.unmodifiable(list);
  }

  bool get isLoaded => _loaded;
  File get _file => File(p.join(rootDir.path, 'unpacker.json'));

  Future<void> load() async {
    await rootDir.create(recursive: true);
    try {
      final decoded = json.decode(await _file.readAsString());
      if (decoded is List) {
        final seen = <String>{};
        for (final item in decoded) {
          if (item is Map) {
            final e = UnpackRecord.fromJson(Map<String, dynamic>.from(item));
            if (e != null && seen.add(e.id)) _entries.add(e);
          }
        }
      }
    } catch (_) {
      // 无记录文件或损坏：从空记录开始，不影响解包能力。
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _saveChain = Future<void>.value();

  /// 串行落盘：并发写同一个 `.tmp` 会写花或 rename 失败。
  Future<void> save() {
    final next = _saveChain.then((_) => _write());
    _saveChain = next.catchError((Object e) {
      debugPrint('[mpkg] unpacker store save failed: $e');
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

  UnpackRecord? byId(String id) {
    for (final e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  Future<UnpackRecord> upsert(UnpackRecord entry) async {
    final i = _entries.indexWhere((e) => e.id == entry.id);
    if (i >= 0) {
      final old = _entries[i];
      // 重新导入同一文件：保留原有解包历史和已输出位置。
      _entries[i] = entry.copyWith(
        lastOutputDir: entry.lastOutputDir ?? old.lastOutputDir,
        lastUnpackedAtMs: entry.lastUnpackedAtMs != 0 ? entry.lastUnpackedAtMs : old.lastUnpackedAtMs,
        addedAtMs: entry.addedAtMs != 0 ? entry.addedAtMs : old.addedAtMs,
      );
    } else {
      _entries.add(entry);
    }
    notifyListeners();
    await save();
    return byId(entry.id) ?? entry;
  }

  Future<void> remove(String id) async {
    _entries.removeWhere((e) => e.id == id);
    notifyListeners();
    await save();
  }

  Future<void> markUnpacked(String id, String outputDir) async {
    final i = _entries.indexWhere((e) => e.id == id);
    if (i < 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _entries[i] = _entries[i].copyWith(lastOutputDir: outputDir, lastUnpackedAtMs: now);
    notifyListeners();
    await save();
  }

  /// 只清空记录（不动原始封包，也不动任何已解包的文件）。
  Future<void> clear() async {
    _entries.clear();
    notifyListeners();
    await save();
  }
}
