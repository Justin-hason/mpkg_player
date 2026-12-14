import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// PKGM0014 容器：常量、条目模型、目录解析、元数据。
/// 布局：`08 00 00 00 | "PKGM0014" | count u32 | [len u32 | name | off u32 | size u32]* | data`
class MpkgFormat {
  static const int signatureOffset = 4, headerSize = 16, dirLimit = 2 << 20, maxEntries = 4096, chunk = 8 << 20;
  static const List<int> signature = [0x50, 0x4B, 0x47, 0x4D, 0x30, 0x30, 0x31, 0x34];
  static const List<String> videoExtensions = ['.mp4', '.m4v', '.webm', '.mov', '.mkv'];
  static const List<String> preferredVideoNames = ['wallpaper.mp4', 'wallpaper.webm', 'wallpaper.mov', 'video.mp4'];
  static const List<String> imageExtensions = ['.gif', '.png', '.jpg', '.jpeg', '.webp'];
}

class MpkgException implements Exception {
  MpkgException(this.message);
  final String message;
  @override
  String toString() => 'MpkgException: $message';
}

class MpkgEntry {
  const MpkgEntry({required this.name, required this.offset, required this.size});
  final String name;
  final int offset, size;

  String get lowerName => name.toLowerCase();
  bool get isVideo => MpkgFormat.videoExtensions.any(lowerName.endsWith);
  bool get isImage => MpkgFormat.imageExtensions.any(lowerName.endsWith);

  /// 导出用安全相对路径：挡 Zip-Slip、盘符、Windows 保留名/非法字符/尾点。
  String? get safeRelativePath {
    final parts = <String>[];
    for (final raw in name.replaceAll('\\', '/').split('/')) {
      var part = raw.replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_').replaceAll(RegExp(r'[. ]+$'), '');
      if (part.isEmpty || part == '.' || part == '..') continue;
      if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$', caseSensitive: false).hasMatch(part)) {
        part = '_$part';
      }
      parts.add(part);
    }
    return parts.isEmpty ? null : parts.join('/');
  }

  @override
  String toString() => 'MpkgEntry($name, offset=$offset, size=$size)';
}

class MpkgMetadata {
  const MpkgMetadata({this.title, this.type, this.file, this.preview, this.description});
  final String? title, type, file, preview, description;
  static const empty = MpkgMetadata();

  factory MpkgMetadata.parse(String? text) {
    if (text == null || text.trim().isEmpty) return empty;
    try {
      final m = json.decode(text);
      if (m is! Map<String, dynamic>) return empty;
      String? s(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
      return MpkgMetadata(title: s(m['title']), type: s(m['type']), file: s(m['file']), preview: s(m['preview']), description: s(m['description']));
    } catch (_) {
      return empty;
    }
  }

  bool get isScene => type == 'scene';
  bool get isVideo => type == null || type == 'video' || type == 'web';

  String? get plainDescription {
    final raw = description;
    if (raw == null) return null;
    final s = raw.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.isEmpty ? null : s;
  }
}

/// 只读封包访问器：同步解析目录（Isolate 内外通用），分块提取，不整包读入内存。
class MpkgArchive {
  MpkgArchive._(this.file, this.entries, this.dataOffset, this.fileLength);
  final File file;
  final List<MpkgEntry> entries;
  final int dataOffset, fileLength;

  factory MpkgArchive.openSync(File file) {
    final len = file.lengthSync();
    if (len < MpkgFormat.headerSize) throw MpkgException('文件过小，不是有效的 mpkg 封包');
    final Uint8List head;
    final raf = file.openSync();
    try {
      head = raf.readSync(len < MpkgFormat.headerSize + MpkgFormat.dirLimit ? len : MpkgFormat.headerSize + MpkgFormat.dirLimit);
    } finally {
      raf.closeSync();
    }
    if (head.length < MpkgFormat.headerSize) throw MpkgException('封包头不完整');
    for (var i = 0; i < 8; i++) {
      if (head[MpkgFormat.signatureOffset + i] != MpkgFormat.signature[i]) {
        throw MpkgException('不是 Wallpaper Engine 封包（缺少 PKGM0014 签名）');
      }
    }
    final view = ByteData.sublistView(head);
    final count = view.getUint32(12, Endian.little);
    if (count <= 0 || count > MpkgFormat.maxEntries) throw MpkgException('封包目录异常（条目数 $count）');
    var pos = MpkgFormat.headerSize;
    final list = <MpkgEntry>[];
    for (var i = 0; i < count; i++) {
      if (pos + 4 > head.length) throw MpkgException('封包目录被截断（条目 $i）');
      final nameLen = view.getUint32(pos, Endian.little);
      pos += 4;
      if (nameLen <= 0 || pos + nameLen + 8 > head.length) throw MpkgException('封包目录被截断（条目 $i 名称越界）');
      final name = utf8.decode(head.sublist(pos, pos + nameLen), allowMalformed: true).trim();
      pos += nameLen;
      final off = view.getUint32(pos, Endian.little), size = view.getUint32(pos + 4, Endian.little);
      pos += 8;
      if (name.isEmpty) throw MpkgException('封包内存在空文件名条目');
      list.add(MpkgEntry(name: name, offset: off, size: size));
    }
    for (final e in list) {
      if (e.offset + e.size + pos > len) throw MpkgException('条目 ${e.name} 越界，封包可能损坏');
    }
    return MpkgArchive._(file, List.unmodifiable(list), pos, len);
  }

  static Future<MpkgArchive> open(File file) async => MpkgArchive.openSync(file);

  MpkgEntry? findEntry(String name) {
    final t = name.toLowerCase();
    for (final e in entries) {
      if (e.lowerName == t) return e;
    }
    return null;
  }

  /// 优先标准名，其次体积最大的视频条目（真实 WE 封包的视频名可以任意）。
  MpkgEntry? findVideoEntry() {
    for (final p in MpkgFormat.preferredVideoNames) {
      final e = findEntry(p);
      if (e != null && e.size > 0) return e;
    }
    MpkgEntry? best;
    for (final e in entries) {
      if (e.isVideo && e.size > 0 && (best == null || e.size > best.size)) best = e;
    }
    return best;
  }

  MpkgEntry? findPreviewEntry() {
    for (final e in entries) {
      if (e.isImage && e.size > 0 && e.lowerName.contains('preview')) return e;
    }
    for (final e in entries) {
      if (e.isImage && e.size > 0) return e;
    }
    return null;
  }

  bool get looksLikeScene => findVideoEntry() == null && entries.any((e) => e.lowerName.endsWith('scene.json'));

  Uint8List _read(Uint8List out, int at, int size) {
    final raf = file.openSync();
    try {
      raf.setPositionSync(dataOffset + at);
      final n = raf.readIntoSync(out, 0, size);
      if (n != size) throw MpkgException('条目读取不完整');
      return out;
    } finally {
      raf.closeSync();
    }
  }

  Future<Uint8List> readEntryBytes(MpkgEntry e, {int limit = 8 << 20}) async {
    if (e.size > limit) throw MpkgException('条目 ${e.name} 过大（${e.size} 字节），拒绝整读');
    return _read(Uint8List(e.size), e.offset, e.size);
  }

  Uint8List readEntryBytesSync(MpkgEntry e, {int limit = 8 << 20}) {
    if (e.size > limit) throw MpkgException('条目 ${e.name} 过大（${e.size} 字节），拒绝整读');
    return _read(Uint8List(e.size), e.offset, e.size);
  }

  /// 同步分块拷贝到 [out]，内存恒定 [MpkgFormat.chunk]。
  int extractEntryToSync(MpkgEntry e, RandomAccessFile out, {void Function(int written, int total)? onProgress}) {
    final raf = file.openSync();
    final buf = Uint8List(MpkgFormat.chunk);
    var written = 0;
    try {
      raf.setPositionSync(dataOffset + e.offset);
      while (written < e.size) {
        final want = (e.size - written).clamp(0, buf.length);
        final n = raf.readIntoSync(buf, 0, want);
        if (n <= 0) throw MpkgException('读取 ${e.name} 时文件被截断');
        out.writeFromSync(buf, 0, n);
        written += n;
        onProgress?.call(written, e.size);
      }
    } finally {
      raf.closeSync();
    }
    return written;
  }
}
