import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'mpkg_format.dart';

/// 只读的 mpkg 封包访问器：解析目录 + 分块读取条目，全程不把整包读入内存。
class MpkgArchive {
  MpkgArchive._({
    required this.file,
    required this.entries,
    required this.dataOffset,
    required this.fileLength,
  });

  /// 封包文件。
  final File file;

  /// 目录条目。
  final List<MpkgEntry> entries;

  /// 数据区起点（绝对文件偏移）。
  final int dataOffset;

  /// 文件总长度，用于越界校验。
  final int fileLength;

  /// 解析封包目录。
  ///
  /// 只在头部读取最多 [MpkgFormat.directoryReadLimit] 字节，4K 大封包也不会爆内存。
  static Future<MpkgArchive> open(File file) async {
    final RandomAccessFile raf = await file.open();
    try {
      final int length = await raf.length();
      if (length < MpkgFormat.headerSize) {
        throw MpkgException('文件过小，不是有效的 mpkg 封包');
      }

      await raf.setPosition(0);
      final int probeSize =
          length < MpkgFormat.directoryReadLimit + MpkgFormat.headerSize
              ? length
              : MpkgFormat.headerSize + MpkgFormat.directoryReadLimit;
      final Uint8List head = await raf.read(probeSize);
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
      if (count <= 0) {
        throw MpkgException('封包内没有任何文件条目');
      }
      if (count > MpkgFormat.maxEntries) {
        throw MpkgException('封包条目数异常（$count），可能已损坏');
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
        final String name = utf8
            .decode(
              head.sublist(pos, pos + nameLength),
              allowMalformed: true,
            )
            .trim();
        pos += nameLength;
        final int offset = view.getUint32(pos, Endian.little);
        final int size = view.getUint32(pos + 4, Endian.little);
        pos += 8;
        if (name.isEmpty) {
          throw MpkgException('封包内存在空文件名条目');
        }
        entries.add(MpkgEntry(name: name, offset: offset, size: size));
      }

      final int dataOffset = pos;
      for (final MpkgEntry entry in entries) {
        final int start = dataOffset + entry.offset;
        final int end = start + entry.size;
        if (start < dataOffset || end > length) {
          throw MpkgException('条目 ${entry.name} 越界，封包可能损坏');
        }
      }

      return MpkgArchive._(
        file: file,
        entries: entries,
        dataOffset: dataOffset,
        fileLength: length,
      );
    } finally {
      await raf.close();
    }
  }

  /// 优先返回 `wallpaper.mp4` 这类标准视频条目；否则取体积最大的视频条目。
  MpkgEntry? findVideoEntry() {
    for (final String preferred in MpkgFormat.preferredVideoNames) {
      for (final MpkgEntry entry in entries) {
        if (entry.lowerName == preferred) {
          return entry;
        }
      }
    }
    final List<MpkgEntry> videos =
        entries.where((MpkgEntry e) => e.isVideo).toList()
          ..sort((MpkgEntry a, MpkgEntry b) => b.size.compareTo(a.size));
    return videos.isEmpty ? null : videos.first;
  }

  /// 封面候选：优先 `preview.*`，其次任意图片。
  MpkgEntry? findPreviewEntry() {
    for (final MpkgEntry entry in entries) {
      if (entry.isImage && entry.lowerName.contains('preview')) {
        return entry;
      }
    }
    for (final MpkgEntry entry in entries) {
      if (entry.isImage) {
        return entry;
      }
    }
    return null;
  }

  /// 按名称（忽略大小写）查找条目。
  MpkgEntry? findEntry(String name) {
    final String target = name.toLowerCase();
    for (final MpkgEntry entry in entries) {
      if (entry.lowerName == target) {
        return entry;
      }
    }
    return null;
  }

  /// 是否只含场景数据（没有可播放视频）。
  bool get looksLikeScene {
    final bool hasScene = entries.any(
      (MpkgEntry e) => e.lowerName.endsWith('scene.json'),
    );
    return hasScene && findVideoEntry() == null;
  }

  /// 读取小文件（json/gif 等）到内存，超过 [limit] 直接报错，避免误读大文件。
  Future<Uint8List> readEntryBytes(
    MpkgEntry entry, {
    int limit = 8 * 1024 * 1024,
  }) async {
    if (entry.size > limit) {
      throw MpkgException('条目 ${entry.name} 过大（${entry.size} 字节），拒绝整读');
    }
    final RandomAccessFile raf = await file.open();
    try {
      await raf.setPosition(dataOffset + entry.offset);
      final Uint8List data = await raf.read(entry.size);
      if (data.length != entry.size) {
        throw MpkgException('条目 ${entry.name} 读取不完整');
      }
      return data;
    } finally {
      await raf.close();
    }
  }

  /// 供 isolate 内部使用的构造入口（目录已在同步流程里解析完毕）。
  factory MpkgArchive.forWorker({
    required File file,
    required List<MpkgEntry> entries,
    required int dataOffset,
    required int fileLength,
  }) =>
      MpkgArchive._(
        file: file,
        entries: entries,
        dataOffset: dataOffset,
        fileLength: fileLength,
      );

  /// 同步读取小文件（isolate 内使用）。
  Uint8List readEntryBytesSync(
    MpkgEntry entry, {
    int limit = 8 * 1024 * 1024,
  }) {
    if (entry.size > limit) {
      throw MpkgException('条目 ${entry.name} 过大（${entry.size} 字节），拒绝整读');
    }
    final RandomAccessFile raf = file.openSync();
    try {
      raf.setPositionSync(dataOffset + entry.offset);
      final Uint8List data = raf.readSync(entry.size);
      if (data.length != entry.size) {
        throw MpkgException('条目 ${entry.name} 读取不完整');
      }
      return data;
    } finally {
      raf.closeSync();
    }
  }

  /// 同步分块提取（isolate 内使用），内存占用恒定为 [MpkgFormat.copyChunk]。
  int extractEntryToSync(
    MpkgEntry entry,
    RandomAccessFile out, {
    void Function(int written, int total)? onProgress,
  }) {
    final RandomAccessFile raf = file.openSync();
    int written = 0;
    try {
      raf.setPositionSync(dataOffset + entry.offset);
      int remaining = entry.size;
      while (remaining > 0) {
        final int want = remaining < MpkgFormat.copyChunk
            ? remaining
            : MpkgFormat.copyChunk;
        final Uint8List buffer = raf.readSync(want);
        if (buffer.isEmpty) {
          throw MpkgException('读取 ${entry.name} 时文件被截断');
        }
        out.writeFromSync(buffer);
        remaining -= buffer.length;
        written += buffer.length;
        onProgress?.call(written, entry.size);
      }
    } finally {
      raf.closeSync();
    }
    return written;
  }

  /// 把条目分块写入 [sink]，内存占用恒定为 [MpkgFormat.copyChunk]。
  Future<int> extractEntryTo(
    MpkgEntry entry,
    IOSink sink, {
    void Function(int written, int total)? onProgress,
  }) async {
    final RandomAccessFile raf = await file.open();
    int written = 0;
    try {
      await raf.setPosition(dataOffset + entry.offset);
      int remaining = entry.size;
      while (remaining > 0) {
        final int want =
            remaining < MpkgFormat.copyChunk ? remaining : MpkgFormat.copyChunk;
        final Uint8List buffer = await raf.read(want);
        if (buffer.isEmpty) {
          throw MpkgException('读取 ${entry.name} 时文件被截断');
        }
        sink.add(buffer);
        remaining -= buffer.length;
        written += buffer.length;
        onProgress?.call(written, entry.size);
      }
      await sink.flush();
    } finally {
      await raf.close();
    }
    return written;
  }
}
