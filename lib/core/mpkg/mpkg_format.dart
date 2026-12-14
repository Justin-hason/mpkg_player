/// PKGM0014 容器的常量、条目模型与异常定义。
///
/// 格式（实测）：
/// ```
/// offset 0   : 08 00 00 00            // 版本/填充
/// offset 4   : "PKGM0014"             // 签名
/// offset 12  : file_count  uint32 LE
/// entries    : name_len uint32 | name bytes | offset uint32 | size uint32
/// data       : 紧跟目录，按 offset 连续存放
/// ```
library;

/// 容器格式常量。
class MpkgFormat {
  const MpkgFormat._();

  /// 签名偏移：前 4 字节是版本字段，不要硬编码。
  static const int signatureOffset = 4;

  /// "PKGM0014" 的字节序列。
  static const List<int> signature = <int>[
    0x50, 0x4B, 0x47, 0x4D, 0x30, 0x30, 0x31, 0x34, //
  ];

  /// 头部长度（版本 + 签名 + 条目数）。
  static const int headerSize = 16;

  /// 目录解析缓冲上限，超过即判定为异常封包。
  static const int directoryReadLimit = 2 * 1024 * 1024;

  /// 条目数上限，用于拒绝畸形封包。
  static const int maxEntries = 4096;

  /// 单个视频条目的大小上限（4 GiB，uint32 字段的理论上限）。
  static const int maxEntrySize = 0xFFFFFFFF;

  /// 流式拷贝块大小：4 MiB，保证内存占用恒定。
  static const int copyChunk = 4 * 1024 * 1024;

  /// 可播放的视频扩展名（小写，含点）。
  static const List<String> videoExtensions = <String>[
    '.mp4',
    '.m4v',
    '.webm',
    '.mov',
    '.mkv',
  ];

  /// 优先匹配的视频条目名（小写）。
  static const List<String> preferredVideoNames = <String>[
    'wallpaper.mp4',
    'wallpaper.webm',
    'wallpaper.mov',
    'video.mp4',
  ];

  /// 用于提取封面的图片扩展名。
  static const List<String> imageExtensions = <String>[
    '.gif',
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
  ];
}

/// 封包内的一个文件条目。
class MpkgEntry {
  const MpkgEntry({
    required this.name,
    required this.offset,
    required this.size,
  });

  /// 条目名（来自封包，属于不可信输入，落盘前必须做路径清洗）。
  final String name;

  /// 相对数据区起点的偏移。
  final int offset;

  /// 字节数。
  final int size;

  String get lowerName => name.toLowerCase();

  /// 是否是可播放的视频条目。
  bool get isVideo =>
      MpkgFormat.videoExtensions.any((String ext) => lowerName.endsWith(ext));

  /// 是否是图片条目（封面候选）。
  bool get isImage =>
      MpkgFormat.imageExtensions.any((String ext) => lowerName.endsWith(ext));

  /// 清洗后的安全相对路径：去掉盘符、绝对路径、`..` 片段（防 Zip-Slip）。
  String? get safeRelativePath {
    final String normalized = name.replaceAll('\\', '/');
    final List<String> parts = <String>[];
    for (final String part in normalized.split('/')) {
      if (part.isEmpty || part == '.' || part == '..') {
        continue;
      }
      parts.add(part.replaceAll(RegExp(r'[\x00-\x1f]'), '_'));
    }
    if (parts.isEmpty) {
      return null;
    }
    return parts.join('/');
  }

  @override
  String toString() => 'MpkgEntry($name, offset=$offset, size=$size)';
}

/// 封包解析/提取过程中的可预期错误。
class MpkgException implements Exception {
  MpkgException(this.message);

  /// 面向用户的中文说明。
  final String message;

  @override
  String toString() => 'MpkgException: $message';
}
