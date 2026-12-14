import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'mpkg_format.dart';
import 'mpkg_metadata.dart';
import 'mpkg_reader.dart';

/// 一次"准备播放"的产物：视频已落盘、封面已缓存、元数据已解析。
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

  /// 缓存里的 mp4 绝对路径。
  final String videoPath;

  /// 展示标题（元数据缺失时由文件名兜底）。
  final String title;

  /// 封包内全部条目名（调试/导出用）。
  final List<String> entryNames;

  /// 视频字节数。
  final int videoBytes;

  /// 缓存里的封面（preview.gif 等）。
  final String? previewPath;

  /// 解析出的工程元数据。
  final MpkgMetadata metadata;

  /// 是否命中了已有缓存（没有重新解包）。
  final bool fromCache;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'videoPath': videoPath,
    'title': title,
    'entryNames': entryNames,
    'videoBytes': videoBytes,
    'previewPath': previewPath,
    'fromCache': fromCache,
    'type': metadata.type,
    'file': metadata.file,
    'description': metadata.description,
  };

  static PrepareResult fromMap(Map<String, dynamic> map) => PrepareResult(
    videoPath: map['videoPath'] as String,
    title: map['title'] as String,
    entryNames: (map['entryNames'] as List<dynamic>).cast<String>(),
    videoBytes: (map['videoBytes'] as num).toInt(),
    previewPath: map['previewPath'] as String?,
    fromCache: map['fromCache'] as bool? ?? false,
    metadata: MpkgMetadata(
      title: map['title'] as String?,
      type: map['type'] as String?,
      file: map['file'] as String?,
      description: map['description'] as String?,
    ),
  );
}

/// 缓存占用统计（设置页展示用）。
class CacheStats {
  const CacheStats({
    required this.bytes,
    required this.packages,
    required this.limitBytes,
  });

  final int bytes;
  final int packages;
  final int limitBytes;

  double get fraction =>
      limitBytes <= 0 ? 0 : (bytes / limitBytes).clamp(0.0, 1.0);
}

/// mpkg 解包与缓存管理。
///
/// 设计要点：
/// * 解包在独立 isolate 内执行，UI 线程只接收进度，4K 大文件也不会掉帧；
/// * 缓存键 = 文件名 + 大小 + 修改时间，命中后直接播放，二次打开零解包；
/// * 分块拷贝（4 MiB），全程不把封包或视频读进内存；
/// * 同一个封包的三件产物（mp4 / 封面 / 元数据）共用前缀，LRU 按前缀整组淘汰。
class MpkgCache {
  MpkgCache({required this.root, this.maxCacheBytes = 2 * 1024 * 1024 * 1024});

  /// 缓存根目录。
  final Directory root;

  /// 缓存上限，超出后按最近访问时间淘汰。
  final int maxCacheBytes;

  Future<void> ensureReady() async {
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
  }

  /// 打开 mpkg：必要时解包视频与封面到缓存，返回可播放路径。
  Future<PrepareResult> prepare(
    File mpkg, {
    void Function(double progress)? onProgress,
    bool force = false,
  }) async {
    await ensureReady();
    final FileStat stat = await mpkg.stat();
    final String key = _cacheKey(mpkg.path, stat.size, stat.modified);
    final File video = File(p.join(root.path, '$key.mp4'));
    final File preview = File(p.join(root.path, '$key.preview'));
    final File meta = File(p.join(root.path, '$key.json'));

    if (!force && await _isUsableCache(video, meta)) {
      final PrepareResult cached = await _readCached(
        video: video,
        preview: preview,
        meta: meta,
        fallbackTitle: p.basenameWithoutExtension(mpkg.path),
      );
      await _touch(<File>[video, preview, meta]);
      onProgress?.call(1);
      return cached;
    }

    final Map<String, dynamic> result = await _runIsolate(<String, dynamic>{
      'op': 'prepare',
      'mpkgPath': mpkg.path,
      'videoPath': video.path,
      'previewPath': preview.path,
      'metaPath': meta.path,
      'fallbackTitle': p.basenameWithoutExtension(mpkg.path),
    }, onProgress: onProgress);

    return PrepareResult.fromMap(result);
  }

  /// 只导出视频（流拷贝，不转码）。
  Future<String> exportVideo(
    File mpkg,
    String outputPath, {
    void Function(double progress)? onProgress,
  }) async {
    final Map<String, dynamic> result = await _runIsolate(<String, dynamic>{
      'op': 'exportVideo',
      'mpkgPath': mpkg.path,
      'outputPath': outputPath,
    }, onProgress: onProgress);
    return result['videoPath'] as String;
  }

  /// 导出封包内全部条目到目录，返回写出的文件数。
  Future<int> exportAll(
    File mpkg,
    Directory outputDir, {
    void Function(double progress)? onProgress,
  }) async {
    await outputDir.create(recursive: true);
    final Map<String, dynamic> result = await _runIsolate(<String, dynamic>{
      'op': 'exportAll',
      'mpkgPath': mpkg.path,
      'outputDir': outputDir.path,
    }, onProgress: onProgress);
    return (result['count'] as num).toInt();
  }

  /// 当前缓存占用。
  Future<CacheStats> stats() async {
    if (!await root.exists()) {
      return CacheStats(bytes: 0, packages: 0, limitBytes: maxCacheBytes);
    }
    int bytes = 0;
    final Set<String> keys = <String>{};
    await for (final FileSystemEntity entity in root.list()) {
      if (entity is! File) {
        continue;
      }
      bytes += await entity.length();
      keys.add(_groupKeyOf(entity.path));
    }
    return CacheStats(
      bytes: bytes,
      packages: keys.length,
      limitBytes: maxCacheBytes,
    );
  }

  /// 缓存清理：超过 [maxCacheBytes] 时按最后访问时间整组淘汰（mp4+封面+json）。
  Future<int> enforceLimit() async {
    if (!await root.exists()) {
      return 0;
    }
    final Map<String, List<File>> groups = <String, List<File>>{};
    await for (final FileSystemEntity entity in root.list()) {
      if (entity is File) {
        groups.putIfAbsent(_groupKeyOf(entity.path), () => <File>[]).add(entity);
      }
    }
    if (groups.isEmpty) {
      return 0;
    }

    final Map<String, int> sizes = <String, int>{};
    final Map<String, DateTime> accessed = <String, DateTime>{};
    int total = 0;
    for (final MapEntry<String, List<File>> group in groups.entries) {
      int groupBytes = 0;
      DateTime newest = DateTime.fromMillisecondsSinceEpoch(0);
      for (final File file in group.value) {
        final FileStat stat = await file.stat();
        groupBytes += stat.size;
        if (stat.modified.isAfter(newest)) {
          newest = stat.modified;
        }
      }
      sizes[group.key] = groupBytes;
      accessed[group.key] = newest;
      total += groupBytes;
    }
    if (total <= maxCacheBytes) {
      return 0;
    }

    final List<String> order = groups.keys.toList()
      ..sort(
        (String a, String b) => accessed[a]!.compareTo(accessed[b]!),
      );

    int removed = 0;
    for (final String key in order) {
      if (total <= maxCacheBytes) {
        break;
      }
      for (final File file in groups[key]!) {
        try {
          await file.delete();
          removed++;
        } catch (_) {
          // 单个文件删除失败不影响整体清理。
        }
      }
      total -= sizes[key] ?? 0;
    }
    return removed;
  }

  /// 清空整个缓存目录。
  Future<int> clear() async {
    if (!await root.exists()) {
      return 0;
    }
    int removed = 0;
    await for (final FileSystemEntity entity in root.list()) {
      try {
        await entity.delete(recursive: true);
        removed++;
      } catch (_) {
        // 忽略占用中的文件。
      }
    }
    return removed;
  }

  /// 同一封包产物共用的前缀（`名字_hash`）。
  String _groupKeyOf(String path) {
    final String base = p.basename(path);
    final int dot = base.lastIndexOf('.');
    return dot <= 0 ? base : base.substring(0, dot);
  }

  Future<void> _touch(List<File> files) async {
    final DateTime now = DateTime.now();
    for (final File file in files) {
      if (await file.exists()) {
        try {
          await file.setLastModified(now);
        } catch (_) {
          // 修改时间只服务 LRU，失败不影响播放。
        }
      }
    }
  }

  Future<bool> _isUsableCache(File video, File meta) async {
    if (!await video.exists() || !await meta.exists()) {
      return false;
    }
    try {
      final Map<String, dynamic> map =
          json.decode(await meta.readAsString()) as Map<String, dynamic>;
      final int expected = (map['videoBytes'] as num?)?.toInt() ?? 0;
      return expected > 0 && await video.length() == expected;
    } catch (_) {
      return false;
    }
  }

  Future<PrepareResult> _readCached({
    required File video,
    required File preview,
    required File meta,
    required String fallbackTitle,
  }) async {
    Map<String, dynamic> map = <String, dynamic>{};
    try {
      map = json.decode(await meta.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      // 元数据损坏时用最小信息继续播放。
    }
    final List<String> names =
        ((map['entryNames'] as List<dynamic>?) ?? <dynamic>[]).cast<String>();
    return PrepareResult(
      videoPath: video.path,
      title: (map['title'] as String?)?.trim().isNotEmpty == true
          ? map['title'] as String
          : fallbackTitle,
      entryNames: names,
      videoBytes: await video.length(),
      previewPath: await preview.exists() ? preview.path : null,
      fromCache: true,
      metadata: MpkgMetadata(
        title: map['title'] as String?,
        type: map['type'] as String?,
        file: map['file'] as String?,
        description: map['description'] as String?,
      ),
    );
  }

  String _cacheKey(String path, int size, DateTime modified) {
    final String raw = '$path|$size|${modified.millisecondsSinceEpoch}';
    int hash = 0x811C9DC5;
    for (final int unit in utf8.encode(raw)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    final String hex = hash.toRadixString(16).padLeft(8, '0');
    final String base = p
        .basenameWithoutExtension(path)
        .replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    final String trimmed = base.length > 40 ? base.substring(0, 40) : base;
    return '${trimmed}_$hex';
  }

  Future<Map<String, dynamic>> _runIsolate(
    Map<String, dynamic> payload, {
    void Function(double progress)? onProgress,
  }) async {
    final ReceivePort port = ReceivePort();
    final Completer<Map<String, dynamic>> completer =
        Completer<Map<String, dynamic>>();
    late final StreamSubscription<dynamic> sub;
    sub = port.listen((dynamic message) {
      if (message == null) {
        // onExit：isolate 结束但没送回结果，说明崩在了 try 之外。
        if (!completer.isCompleted) {
          completer.completeError(MpkgException('解包进程提前退出'));
        }
        return;
      }
      if (message is List) {
        // Isolate.spawn 的 onError 回传 [error, stackTrace]。
        if (!completer.isCompleted) {
          completer.completeError(
            MpkgException(
              '解包进程异常：${message.isEmpty ? 'unknown' : message.first}',
            ),
          );
        }
        return;
      }
      if (message is! Map) {
        return;
      }
      final Map<dynamic, dynamic> map = message;
      switch (map['type']) {
        case 'progress':
          onProgress?.call((map['value'] as num).toDouble());
        case 'done':
          if (!completer.isCompleted) {
            completer.complete(
              (map['result'] as Map<dynamic, dynamic>).cast<String, dynamic>(),
            );
          }
        case 'error':
          if (!completer.isCompleted) {
            completer.completeError(
              MpkgException(map['message'] as String? ?? '解包失败'),
            );
          }
      }
    });

    try {
      await Isolate.spawn<Map<String, dynamic>>(
        _mpkgWorker,
        <String, dynamic>{...payload, 'port': port.sendPort},
        errorsAreFatal: false,
        onError: port.sendPort,
        onExit: port.sendPort,
      );
      return await completer.future;
    } finally {
      await sub.cancel();
      port.close();
    }
  }
}

/// isolate 入口：执行解包/导出，通过 [SendPort] 回传进度与结果。
void _mpkgWorker(Map<String, dynamic> args) {
  final SendPort port = args['port'] as SendPort;
  void progress(double value) => port.send(<String, dynamic>{
    'type': 'progress',
    'value': value.clamp(0.0, 1.0),
  });

  try {
    final String op = args['op'] as String;
    final MpkgArchive archive = _openSync(File(args['mpkgPath'] as String));
    switch (op) {
      case 'prepare':
        port.send(<String, dynamic>{
          'type': 'done',
          'result': _prepareSync(archive, args, progress),
        });
      case 'exportVideo':
        port.send(<String, dynamic>{
          'type': 'done',
          'result': _exportVideoSync(archive, args, progress),
        });
      case 'exportAll':
        port.send(<String, dynamic>{
          'type': 'done',
          'result': _exportAllSync(archive, args, progress),
        });
      default:
        throw MpkgException('未知操作：$op');
    }
  } catch (error) {
    port.send(<String, dynamic>{
      'type': 'error',
      'message': error is MpkgException ? error.message : error.toString(),
    });
  }
}

/// 同步版打开（isolate 内使用同步 IO，避免额外的 microtask 调度）。
MpkgArchive _openSync(File file) {
  final int length = file.lengthSync();
  if (length < MpkgFormat.headerSize) {
    throw MpkgException('文件过小，不是有效的 mpkg 封包');
  }
  final int probe =
      length < MpkgFormat.directoryReadLimit + MpkgFormat.headerSize
      ? length
      : MpkgFormat.headerSize + MpkgFormat.directoryReadLimit;
  final RandomAccessFile raf = file.openSync();
  final Uint8List head;
  try {
    raf.setPositionSync(0);
    head = raf.readSync(probe);
  } finally {
    raf.closeSync();
  }
  if (head.length < MpkgFormat.headerSize) {
    throw MpkgException('封包头不完整');
  }
  for (int i = 0; i < MpkgFormat.signature.length; i++) {
    if (head[MpkgFormat.signatureOffset + i] != MpkgFormat.signature[i]) {
      throw MpkgException('不是 Wallpaper Engine 封包（缺少 PKGM0014 签名）');
    }
  }
  final ByteData view = ByteData.sublistView(head);
  final int count = view.getUint32(12, Endian.little);
  if (count <= 0 || count > MpkgFormat.maxEntries) {
    throw MpkgException('封包目录异常（条目数 $count）');
  }
  int pos = MpkgFormat.headerSize;
  final List<MpkgEntry> entries = <MpkgEntry>[];
  for (int i = 0; i < count; i++) {
    if (pos + 4 > head.length) {
      throw MpkgException('封包目录被截断（条目 $i）');
    }
    final int nameLength = view.getUint32(pos, Endian.little);
    pos += 4;
    if (nameLength <= 0 || pos + nameLength + 8 > head.length) {
      throw MpkgException('封包目录被截断（条目 $i 名称越界）');
    }
    final String name = utf8.decode(
      head.sublist(pos, pos + nameLength),
      allowMalformed: true,
    ).trim();
    pos += nameLength;
    final int offset = view.getUint32(pos, Endian.little);
    final int size = view.getUint32(pos + 4, Endian.little);
    pos += 8;
    if (name.isEmpty) {
      throw MpkgException('封包内存在空文件名条目');
    }
    entries.add(MpkgEntry(name: name, offset: offset, size: size));
  }
  for (final MpkgEntry entry in entries) {
    final int end = pos + entry.offset + entry.size;
    if (entry.offset < 0 || end > length) {
      throw MpkgException('条目 ${entry.name} 越界，封包可能损坏');
    }
  }
  return MpkgArchive.forWorker(
    file: file,
    entries: entries,
    dataOffset: pos,
    fileLength: length,
  );
}

Map<String, dynamic> _prepareSync(
  MpkgArchive archive,
  Map<String, dynamic> args,
  void Function(double) progress,
) {
  final MpkgEntry? video = archive.findVideoEntry();
  if (video == null) {
    throw MpkgException(
      archive.looksLikeScene
          ? '这是场景型 mpkg（scene.json + 贴图），没有可播放的视频轨道'
          : '封包内找不到可播放的视频条目',
    );
  }

  final File videoOut = File(args['videoPath'] as String);
  videoOut.parent.createSync(recursive: true);
  final RandomAccessFile writer = videoOut.openSync(mode: FileMode.write);
  try {
    archive.extractEntryToSync(
      video,
      writer,
      onProgress: (int written, int total) {
        progress(total <= 0 ? 0 : written / total);
      },
    );
  } catch (error) {
    try {
      writer.closeSync();
    } catch (_) {
      // 关闭失败不掩盖真正的解包错误。
    }
    if (videoOut.existsSync()) {
      videoOut.deleteSync();
    }
    rethrow;
  }
  writer.closeSync();

  // 封面
  String? previewPath;
  final MpkgEntry? preview = archive.findPreviewEntry();
  if (preview != null && preview.size <= 32 * 1024 * 1024) {
    final File previewOut = File(args['previewPath'] as String);
    previewOut.parent.createSync(recursive: true);
    final RandomAccessFile out = previewOut.openSync(mode: FileMode.write);
    try {
      archive.extractEntryToSync(preview, out);
    } finally {
      out.closeSync();
    }
    previewPath = previewOut.path;
  }

  // 元数据
  String? projectJson;
  final MpkgEntry? project = archive.findEntry('project.json');
  if (project != null && project.size <= 1024 * 1024) {
    projectJson = utf8.decode(
      archive.readEntryBytesSync(project),
      allowMalformed: true,
    );
  }
  final MpkgMetadata metadata = MpkgMetadata.parse(projectJson);

  final String fallbackTitle = args['fallbackTitle'] as String;
  final String title = (metadata.title?.trim().isNotEmpty ?? false)
      ? metadata.title!
      : fallbackTitle;

  final Map<String, dynamic> result = <String, dynamic>{
    'videoPath': videoOut.path,
    'title': title,
    'entryNames': archive.entries.map((MpkgEntry e) => e.name).toList(),
    'videoBytes': videoOut.lengthSync(),
    'previewPath': previewPath,
    'fromCache': false,
    'type': metadata.type,
    'file': metadata.file,
    'description': metadata.description,
  };

  File(args['metaPath'] as String).writeAsStringSync(
    json.encode(<String, dynamic>{
      'videoBytes': result['videoBytes'],
      'entryNames': result['entryNames'],
      'title': result['title'],
      'type': result['type'],
      'file': result['file'],
      'description': result['description'],
      'sourcePath': archive.file.path,
    }),
  );

  return result;
}

Map<String, dynamic> _exportVideoSync(
  MpkgArchive archive,
  Map<String, dynamic> args,
  void Function(double) progress,
) {
  final MpkgEntry? video = archive.findVideoEntry();
  if (video == null) {
    throw MpkgException('封包内没有视频条目，无法导出 mp4');
  }
  final String outputPath = args['outputPath'] as String;
  final File out = File(outputPath);
  out.parent.createSync(recursive: true);
  final RandomAccessFile writer = out.openSync(mode: FileMode.write);
  try {
    archive.extractEntryToSync(
      video,
      writer,
      onProgress: (int written, int total) {
        progress(total <= 0 ? 0 : written / total);
      },
    );
  } finally {
    writer.closeSync();
  }
  return <String, dynamic>{'videoPath': out.path, 'bytes': out.lengthSync()};
}

Map<String, dynamic> _exportAllSync(
  MpkgArchive archive,
  Map<String, dynamic> args,
  void Function(double) progress,
) {
  final Directory outDir = Directory(args['outputDir'] as String);
  outDir.createSync(recursive: true);
  final int total = archive.entries.length;
  int count = 0;
  for (int i = 0; i < total; i++) {
    final MpkgEntry entry = archive.entries[i];
    final String? relative = entry.safeRelativePath;
    if (relative == null) {
      continue;
    }
    final File out = File(p.join(outDir.path, relative));
    out.parent.createSync(recursive: true);
    final RandomAccessFile writer = out.openSync(mode: FileMode.write);
    try {
      archive.extractEntryToSync(entry, writer);
    } finally {
      writer.closeSync();
    }
    count++;
    progress(total == 0 ? 1 : (i + 1) / total);
  }
  return <String, dynamic>{'count': count, 'outputDir': outDir.path};
}
