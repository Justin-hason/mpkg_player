import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'mpkg.dart';

/// 封包概要：只读目录 + project.json，不解包、不改动封包。
class MpkgPackageInfo {
  const MpkgPackageInfo({required this.title, required this.entries, required this.totalBytes});
  final String title;
  final List<MpkgEntry> entries;
  final int totalBytes;
  int get entryCount => entries.length;
}

/// 单个已解出的文件。
class MpkgUnpackedFile {
  const MpkgUnpackedFile({required this.name, required this.relativePath, required this.sizeBytes});
  final String name; // 封包内原始条目名
  final String relativePath; // 实际写盘的相对路径（安全清洗 / 重名处理之后）
  final int sizeBytes;
}

/// 一次解包的结果。
class UnpackResult {
  const UnpackResult({required this.outputDir, required this.fileCount, required this.totalBytes, required this.files});
  final String outputDir;
  final int fileCount;
  final int totalBytes;
  final List<MpkgUnpackedFile> files;
}

/// 校验封包并读取概要（标题优先取 project.json 的 title，其次用文件名）。
MpkgPackageInfo inspectMpkgSync(File file, {String? fallbackTitle}) {
  final archive = MpkgArchive.openSync(file);
  String? title = fallbackTitle?.trim();
  final project = archive.findEntry('project.json');
  if (project != null && project.size > 0 && project.size <= (1 << 20)) {
    final meta = MpkgMetadata.parse(utf8.decode(archive.readEntryBytesSync(project, limit: 1 << 20), allowMalformed: true));
    final t = meta.title;
    if (t != null && t.trim().isNotEmpty) title = t.trim();
  }
  if (title == null || title.isEmpty) title = p.basenameWithoutExtension(file.path);
  final total = archive.entries.fold<int>(0, (s, e) => s + e.size);
  return MpkgPackageInfo(title: title, entries: List.unmodifiable(archive.entries), totalBytes: total);
}

/// 文件夹名清洗：非法字符、Windows 保留名、尾点、过长文件名。
String sanitizeFolderName(String raw, {String fallback = 'mpkg_unpacked'}) {
  var s = raw.replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*]'), '_').trim();
  s = s.replaceAll(RegExp(r'[. ]+$'), '');
  if (s.isEmpty || s == '.' || s == '..') s = fallback;
  if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$', caseSensitive: false).hasMatch(s)) s = '_$s';
  if (s.length > 80) s = s.substring(0, 80).trimRight();
  s = s.replaceAll(RegExp(r'[. ]+$'), '');
  return s.isEmpty ? fallback : s;
}

/// 输出路径预览（不创建目录）。
String previewOutputPath(String rootPath, String title) => p.join(rootPath, sanitizeFolderName(title));

/// 解包整个封包（全部条目，逐字节原样写出）到 [destRoot] 下新建的独立子文件夹。
///
/// 约定：
/// - 永远不覆盖 / 不修改已有文件夹或文件：每次都在新文件夹里解，重名用 ` (2)` 递增；
/// - 条目按封包里的原始字节分块写出，不解析、不转码、不播放、不重命名“主文件”；
/// - 解包在 Isolate 里进行，进度用 `onProgress(0..1, 当前条目名)` 回调；
/// - 中途失败只清理本次新建的输出文件夹，不碰任何已有文件。
Future<UnpackResult> unpackPackage(
  File mpkg,
  Directory destRoot, {
  String? folderName,
  void Function(double progress, String current)? onProgress,
}) async {
  final port = ReceivePort();
  final done = Completer<UnpackResult>();
  final sub = port.listen((m) {
    if (done.isCompleted) return;
    if (m is Map && m['type'] == 'progress') {
      onProgress?.call((m['value'] as num).toDouble(), (m['label'] as String?) ?? '');
    } else if (m is Map && m['type'] == 'done') {
      final r = (m['result'] as Map).cast<String, dynamic>();
      final list = <MpkgUnpackedFile>[];
      for (final f in (r['files'] as List)) {
        final mf = (f as Map).cast<String, dynamic>();
        list.add(MpkgUnpackedFile(
          name: mf['name'] as String,
          relativePath: mf['relativePath'] as String,
          sizeBytes: mf['sizeBytes'] as int,
        ));
      }
      done.complete(UnpackResult(
        outputDir: r['outputDir'] as String,
        fileCount: r['fileCount'] as int,
        totalBytes: r['totalBytes'] as int,
        files: List.unmodifiable(list),
      ));
    } else if (m is Map && m['type'] == 'error') {
      done.completeError(MpkgException((m['message'] as String?) ?? '解包失败'));
    } else {
      done.completeError(MpkgException('解包进程异常退出'));
    }
  });
  try {
    await Isolate.spawn<Map<String, dynamic>>(
      _unpackWorker,
      <String, dynamic>{
        'mpkgPath': mpkg.path,
        'destRoot': destRoot.path,
        'folderName': folderName,
        'port': port.sendPort,
      },
      errorsAreFatal: false,
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    return await done.future;
  } finally {
    await sub.cancel();
    port.close();
  }
}

Directory _uniqueDir(Directory root, String base) {
  var candidate = Directory(p.join(root.path, base));
  var i = 1;
  while (candidate.existsSync()) {
    i++;
    candidate = Directory(p.join(root.path, '$base ($i)'));
  }
  return candidate;
}

String _uniqueRelative(String rel, Set<String> used) {
  var candidate = rel;
  var n = 1;
  // 用 lower-case 判重：Windows 大小写不敏感，避免 "A.mp4" 和 "a.mp4" 互相覆盖。
  while (!used.add(candidate.toLowerCase())) {
    final dir = p.posix.dirname(rel);
    final base = p.posix.basename(rel);
    final dot = base.lastIndexOf('.');
    final stem = dot > 0 ? base.substring(0, dot) : base;
    final ext = dot > 0 ? base.substring(dot) : '';
    n++;
    candidate = (dir == '.' || dir.isEmpty) ? '$stem ($n)$ext' : '$dir/$stem ($n)$ext';
  }
  return candidate;
}

void _unpackWorker(Map<String, dynamic> a) {
  final port = a['port'] as SendPort;
  Directory? outDir;
  try {
    final archive = MpkgArchive.openSync(File(a['mpkgPath'] as String));
    final destRoot = Directory(a['destRoot'] as String)..createSync(recursive: true);
    final fallback = p.basenameWithoutExtension(archive.file.path);
    final base = sanitizeFolderName((a['folderName'] as String?) ?? fallback, fallback: fallback);
    outDir = _uniqueDir(destRoot, base);
    outDir.createSync(recursive: true);

    var totalBytes = 0;
    for (final e in archive.entries) {
      if (e.safeRelativePath != null) totalBytes += e.size;
    }
    var doneBytes = 0, lastPct = -1;
    final used = <String>{};
    final files = <Map<String, dynamic>>[];

    for (final e in archive.entries) {
      final rel = e.safeRelativePath;
      if (rel == null) continue;
      final relOut = _uniqueRelative(rel, used);
      final out = File(p.joinAll(<String>[outDir.path, ...relOut.split('/')]));
      if (!p.isWithin(outDir.path, out.path)) throw MpkgException('非法输出路径：${e.name}');
      out.parent.createSync(recursive: true);
      final w = out.openSync(mode: FileMode.write);
      try {
        archive.extractEntryToSync(e, w, onProgress: (written, _) {
          final cur = doneBytes + written;
          final pct = totalBytes <= 0 ? 100 : cur * 100 ~/ totalBytes;
          if (pct != lastPct) {
            lastPct = pct;
            port.send(<String, dynamic>{'type': 'progress', 'value': pct / 100, 'label': e.name});
          }
        });
      } finally {
        w.closeSync();
      }
      doneBytes += e.size;
      files.add(<String, dynamic>{'name': e.name, 'relativePath': relOut, 'sizeBytes': e.size});
    }

    if (lastPct != 100) {
      port.send(<String, dynamic>{'type': 'progress', 'value': 1.0, 'label': ''});
    }
    port.send(<String, dynamic>{
      'type': 'done',
      'result': <String, dynamic>{
        'outputDir': outDir.path,
        'fileCount': files.length,
        'totalBytes': doneBytes,
        'files': files,
      },
    });
  } catch (e) {
    // 只清理本次新建的输出文件夹；既有文件一律不碰。
    try {
      outDir?.deleteSync(recursive: true);
    } catch (_) {}
    port.send(<String, dynamic>{'type': 'error', 'message': e is MpkgException ? e.message : e.toString()});
  }
}
