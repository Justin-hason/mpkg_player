import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'library_entry.dart';

/// 媒体库持久化（单个 JSON 文件，足够轻量，无需引入数据库）。
class LibraryStore extends ChangeNotifier {
  LibraryStore(this.rootDir);

  final Directory rootDir;

  final List<LibraryEntry> _entries = <LibraryEntry>[];
  bool _loaded = false;

  /// 按最近播放时间倒序的只读列表。
  List<LibraryEntry> get entries {
    final List<LibraryEntry> sorted = List<LibraryEntry>.of(_entries);
    sorted.sort((LibraryEntry a, LibraryEntry b) {
      final int played = b.lastPlayedAtMs.compareTo(a.lastPlayedAtMs);
      return played != 0 ? played : b.addedAtMs.compareTo(a.addedAtMs);
    });
    return List<LibraryEntry>.unmodifiable(sorted);
  }

  bool get isLoaded => _loaded;

  File get _file => File(p.join(rootDir.path, 'library.json'));

  Future<void> load() async {
    if (!await rootDir.exists()) {
      await rootDir.create(recursive: true);
    }
    if (await _file.exists()) {
      try {
        final Object? decoded = json.decode(await _file.readAsString());
        if (decoded is List) {
          for (final Object? item in decoded) {
            if (item is Map<String, dynamic>) {
              final LibraryEntry? entry = LibraryEntry.fromJson(item);
              if (entry != null) {
                _entries.add(entry);
              }
            }
          }
        }
      } catch (_) {
        // 库文件损坏时从空库开始，不影响播放能力。
      }
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> save() async {
    if (!await rootDir.exists()) {
      await rootDir.create(recursive: true);
    }
    final String payload = json.encode(
      _entries.map((LibraryEntry e) => e.toJson()).toList(),
    );
    await _file.writeAsString(payload);
  }

  LibraryEntry? byId(String id) {
    for (final LibraryEntry entry in _entries) {
      if (entry.id == id) {
        return entry;
      }
    }
    return null;
  }

  /// 入库或就地更新（同一 mpkg 只保留一条）。
  Future<LibraryEntry> upsert(LibraryEntry entry) async {
    final int index = _entries.indexWhere((LibraryEntry e) => e.id == entry.id);
    if (index >= 0) {
      _entries[index] = entry;
    } else {
      _entries.add(entry);
    }
    notifyListeners();
    await save();
    return entry;
  }

  Future<void> remove(String id) async {
    _entries.removeWhere((LibraryEntry e) => e.id == id);
    notifyListeners();
    await save();
  }

  /// 记录播放进度（暂停/退出/定时写入时调用）。
  Future<void> updateProgress(
    String id, {
    required int positionMs,
    int? durationMs,
  }) async {
    final int index = _entries.indexWhere((LibraryEntry e) => e.id == id);
    if (index < 0) {
      return;
    }
    _entries[index] = _entries[index].copyWith(
      lastPositionMs: positionMs,
      durationMs: durationMs,
    );
    notifyListeners();
    await save();
  }

  /// 标记一次播放，用于"最近播放"排序。
  Future<void> touch(String id) async {
    final int index = _entries.indexWhere((LibraryEntry e) => e.id == id);
    if (index < 0) {
      return;
    }
    _entries[index] = _entries[index].copyWith(
      lastPlayedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    notifyListeners();
    await save();
  }
}
