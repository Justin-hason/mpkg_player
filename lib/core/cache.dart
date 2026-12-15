import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'mpkg.dart';

/// 一次"准备播放"的产物。
class PrepareResult {
  const PrepareResult({
    required this.videoPath,
    required this.title,
    required this.entryNames,
    required this.videoBytes,
    this.previewPath,
    this.metadata = MpkgMetadata.empty,
    this.fromCache = false,
  });
  final String videoPath, title;
  final List<String> entryNames;
  final int videoBytes;
  final String? previewPath;
  final MpkgMetadata metadata;
  final bool fromCache;

  Map<String, dynamic> toMap() => {
    'videoPath': videoPath, 'title': title, 'entryNames': entryNames, 'videoBytes': videoBytes,
    'previewPath': previewPath, 'fromCache': fromCache, 'type': metadata.type, 'file': metadata.file,
    'description': metadata.description,
  };

  static PrepareResult fromMap(Map<String, dynamic> m) => PrepareResult(
    videoPath: m['videoPath'] as String,
    title: m['title'] as String,
    entryNames: (m['entryNames'] as List).cast<String>(),
    videoBytes: (m['videoBytes'] as num).toInt(),
    previewPath: m['previewPath'] as String?,
    fromCache: m['fromCache'] as bool? ?? false,
    metadata: MpkgMetadata(title: m['title'] as String?, type: m['type'] as String?, file: m['file'] as String?, description: m['description'] as String?),
  );
}

class CacheStats {
  const CacheStats(this.bytes, this.packages, this.limitBytes);
  final int bytes, packages, limitBytes;
  double get fraction => limitBytes <= 0 ? 0 : (bytes / limitBytes).clamp(0.0, 1.0);
}

/// mpkg 解包与缓存：Isolate 内分块拷贝、按 路径+大小+mtime 复用、整组 LRU 淘汰。
class MpkgCache {
  MpkgCache({required this.root, this.maxCacheBytes = 2 << 30});
  final Directory root;
  final int maxCacheBytes;

  Future<void> ensureReady() async {
    if (!await root.exists()) await root.create(recursive: true);
  }

  Future<PrepareResult> prepare(File mpkg, {void Function(double progress)? onProgress, bool force = false}) async {
    await ensureReady();
    final st = await mpkg.stat();
    final key = _key(mpkg.path, st.size, st.modified);
    final video = File(p.join(root.path, '$key.mp4')), preview = File(p.join(root.path, '$key.preview')), meta = File(p.join(root.path, '$key.json'));
    if (!force) {
      final cached = await _readCache(video, preview, meta, p.basenameWithoutExtension(mpkg.path));
      if (cached != null) {
        onProgress?.call(1);
        return cached;
      }
    }
    final result = await _run({
      'op': 'prepare', 'mpkgPath': mpkg.path, 'videoPath': video.path, 'previewPath': preview.path,
      'metaPath': meta.path, 'fallbackTitle': p.basenameWithoutExtension(mpkg.path),
    }, onProgress);
    return PrepareResult.fromMap(result);
  }

  Future<String> exportVideo(File mpkg, String out, {void Function(double progress)? onProgress}) async =>
      (await _run({'op': 'exportVideo', 'mpkgPath': mpkg.path, 'outputPath': out}, onProgress))['videoPath'] as String;

  Future<int> exportAll(File mpkg, Directory dir, {void Function(double progress)? onProgress}) async {
    await dir.create(recursive: true);
    return ((await _run({'op': 'exportAll', 'mpkgPath': mpkg.path, 'outputDir': dir.path}, onProgress))['count'] as num).toInt();
  }

  Future<CacheStats> stats() async {
    if (!await root.exists()) return CacheStats(0, 0, maxCacheBytes);
    var bytes = 0;
    final keys = <String>{};
    await for (final e in root.list()) {
      if (e is File) {
        bytes += await e.length();
        keys.add(_group(e.path));
      }
    }
    return CacheStats(bytes, keys.length, maxCacheBytes);
  }

  /// 超过上限时按组（mp4+封面+json）从最久未访问的开始删。
  ///
  /// 永远保留最近访问的一组（或 [protectPath] 所在的组）：单个 4K 封包解出来的视频
  /// 可能本身就超过缓存上限（例如 3GB > 2GB），如果按“总量必须低于上限”硬删，
  /// 刚解出来的视频会被自己删掉，导致播放失败/每次打开都重新解包。
  Future<int> enforceLimit({String? protectPath}) async {
    if (!await root.exists()) return 0;
    final groups = <String, List<File>>{};
    await for (final e in root.list()) {
      if (e is File) groups.putIfAbsent(_group(e.path), () => []).add(e);
    }
    var total = 0;
    final accessed = <String, DateTime>{}, sizes = <String, int>{};
    for (final g in groups.entries) {
      var s = 0;
      var newest = DateTime.fromMillisecondsSinceEpoch(0);
      for (final f in g.value) {
        final st = await f.stat();
        s += st.size;
        if (st.modified.isAfter(newest)) newest = st.modified;
      }
      sizes[g.key] = s;
      accessed[g.key] = newest;
      total += s;
    }
    if (total <= maxCacheBytes) return 0;
    final order = groups.keys.toList()..sort((a, b) => accessed[a]!.compareTo(accessed[b]!));
    final protect = protectPath != null ? _group(protectPath) : order.last;
    var removed = 0;
    var remaining = order.length;
    for (final k in order) {
      if (total <= maxCacheBytes || remaining <= 1) break;
      if (k == protect) continue;
      for (final f in groups[k]!) {
        try {
          await f.delete();
          removed++;
        } catch (_) {}
      }
      total -= sizes[k]!;
      remaining--;
    }
    return removed;
  }

  /// 删除某个缓存文件所在的整组文件（mp4 + 封面 + json）。
  Future<void> deleteGroup(String path) async {
    if (!await root.exists()) return;
    final key = _group(path);
    await for (final e in root.list()) {
      if (e is File && _group(e.path) == key) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }
  }

  Future<int> clear() async {
    if (!await root.exists()) return 0;
    var n = 0;
    await for (final e in root.list()) {
      try {
        await e.delete(recursive: true);
        n++;
      } catch (_) {}
    }
    return n;
  }

  /// 命中且视频长度与元数据一致才复用；顺带刷新 mtime 供 LRU。
  Future<PrepareResult?> _readCache(File video, File preview, File meta, String fallback) async {
    try {
      if (!await meta.exists() || !await video.exists()) return null;
      final m = json.decode(await meta.readAsString()) as Map<String, dynamic>;
      final expect = (m['videoBytes'] as num?)?.toInt() ?? 0;
      if (expect <= 0 || await video.length() != expect) return null;
      final now = DateTime.now();
      await meta.setLastModified(now);
      return PrepareResult(
        videoPath: video.path,
        title: (m['title'] as String?)?.trim().isNotEmpty == true ? m['title'] as String : fallback,
        entryNames: ((m['entryNames'] as List?) ?? const []).cast<String>(),
        videoBytes: expect,
        previewPath: await preview.exists() ? preview.path : null,
        fromCache: true,
        metadata: MpkgMetadata(title: m['title'] as String?, type: m['type'] as String?, file: m['file'] as String?, description: m['description'] as String?),
      );
    } catch (_) {
      return null;
    }
  }

  String _key(String path, int size, DateTime mtime) {
    var hash = 0x811C9DC5;
    for (final b in utf8.encode('$path|$size|${mtime.millisecondsSinceEpoch}')) {
      hash = ((hash ^ b) * 0x01000193) & 0xFFFFFFFF;
    }
    final base = p.basenameWithoutExtension(path).replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return '${base.length > 40 ? base.substring(0, 40) : base}_${hash.toRadixString(16).padLeft(8, '0')}';
  }

  static String _group(String path) {
    final base = p.basename(path);
    final i = base.lastIndexOf('.');
    return i <= 0 ? base : base.substring(0, i);
  }

  Future<Map<String, dynamic>> _run(Map<String, dynamic> payload, void Function(double)? onProgress) async {
    final port = ReceivePort();
    final done = Completer<Map<String, dynamic>>();
    final sub = port.listen((m) {
      if (done.isCompleted) return;
      if (m is Map && m['type'] == 'progress') {
        onProgress?.call((m['value'] as num).toDouble());
      } else if (m is Map && m['type'] == 'done') {
        done.complete((m['result'] as Map).cast<String, dynamic>());
      } else if (m is Map && m['type'] == 'error') {
        done.completeError(MpkgException(m['message'] as String? ?? '解包失败'));
      } else {
        done.completeError(MpkgException('解包进程异常退出'));
      }
    });
    try {
      await Isolate.spawn<Map<String, dynamic>>(_worker, {...payload, 'port': port.sendPort}, errorsAreFatal: false, onError: port.sendPort, onExit: port.sendPort);
      return await done.future;
    } finally {
      await sub.cancel();
      port.close();
    }
  }
}

void _worker(Map<String, dynamic> a) {
  final port = a['port'] as SendPort;
  var lastPct = -1;
  void progress(int written, int total) {
    final pct = total <= 0 ? 100 : written * 100 ~/ total;
    if (pct != lastPct) {
      lastPct = pct;
      port.send({'type': 'progress', 'value': pct / 100});
    }
  }

  try {
    final archive = MpkgArchive.openSync(File(a['mpkgPath'] as String));
    switch (a['op']) {
      case 'prepare':
        port.send({'type': 'done', 'result': _prepare(archive, a, progress)});
      case 'exportVideo':
        final v = archive.findVideoEntry();
        if (v == null) throw MpkgException('封包内没有视频条目，无法导出 mp4');
        final out = File(a['outputPath'] as String)..parent.createSync(recursive: true);
        final w = out.openSync(mode: FileMode.write);
        try {
          archive.extractEntryToSync(v, w, onProgress: progress);
        } finally {
          w.closeSync();
        }
        port.send({'type': 'done', 'result': {'videoPath': out.path, 'bytes': out.lengthSync()}});
      case 'exportAll':
        final dir = Directory(a['outputDir'] as String)..createSync(recursive: true);
        var count = 0;
        final total = archive.entries.length;
        for (var i = 0; i < total; i++) {
          final e = archive.entries[i];
          final rel = e.safeRelativePath;
          if (rel == null) continue;
          final out = File(p.join(dir.path, rel))..parent.createSync(recursive: true);
          final w = out.openSync(mode: FileMode.write);
          try {
            archive.extractEntryToSync(e, w);
          } finally {
            w.closeSync();
          }
          count++;
          progress(count, total);
        }
        port.send({'type': 'done', 'result': {'count': count, 'outputDir': dir.path}});
      default:
        throw MpkgException('未知操作：${a['op']}');
    }
  } catch (e) {
    port.send({'type': 'error', 'message': e is MpkgException ? e.message : e.toString()});
  }
}

Map<String, dynamic> _prepare(MpkgArchive archive, Map<String, dynamic> a, void Function(int, int) progress) {
  final video = archive.findVideoEntry();
  if (video == null) {
    throw MpkgException(archive.looksLikeScene ? '这是场景型 mpkg（scene.json + 贴图），没有可播放的视频轨道' : '封包内找不到可播放的视频条目');
  }
  final videoOut = File(a['videoPath'] as String)..parent.createSync(recursive: true);
  final w = videoOut.openSync(mode: FileMode.write);
  try {
    archive.extractEntryToSync(video, w, onProgress: progress);
  } catch (_) {
    try {
      w.closeSync();
    } catch (_) {}
    videoOut.deleteSync();
    rethrow;
  }
  w.closeSync();

  String? previewPath;
  final preview = archive.findPreviewEntry();
  if (preview != null && preview.size <= 32 << 20) {
    final out = File(a['previewPath'] as String)..parent.createSync(recursive: true);
    final pw = out.openSync(mode: FileMode.write);
    try {
      archive.extractEntryToSync(preview, pw);
    } finally {
      pw.closeSync();
    }
    previewPath = out.path;
  }

  final project = archive.findEntry('project.json');
  final meta = MpkgMetadata.parse(project == null || project.size > (1 << 20) ? null : utf8.decode(archive.readEntryBytesSync(project), allowMalformed: true));
  final title = meta.title ?? (a['fallbackTitle'] as String);
  final bytes = videoOut.lengthSync();
  final entries = archive.entries.map((e) => e.name).toList();
  File(a['metaPath'] as String).writeAsStringSync(json.encode({
    'videoBytes': bytes, 'entryNames': entries, 'title': title, 'type': meta.type, 'file': meta.file, 'description': meta.description, 'sourcePath': archive.file.path,
  }));
  return {
    'videoPath': videoOut.path, 'title': title, 'entryNames': entries, 'videoBytes': bytes, 'previewPath': previewPath,
    'fromCache': false, 'type': meta.type, 'file': meta.file, 'description': meta.description,
  };
}
