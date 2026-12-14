import 'dart:io';

/// 媒体库条目：一个 mpkg 的持久化信息 + 播放进度。
class LibraryEntry {
  const LibraryEntry({
    required this.id,
    required this.mpkgPath,
    required this.title,
    required this.sizeBytes,
    required this.modifiedMs,
    required this.videoPath,
    required this.videoBytes,
    this.previewPath,
    this.durationMs = 0,
    this.lastPositionMs = 0,
    int? addedAtMs,
    int? lastPlayedAtMs,
  })  : addedAtMs = addedAtMs ?? 0,
        lastPlayedAtMs = lastPlayedAtMs ?? 0;

  /// 稳定 id：mpkg 路径的哈希。
  final String id;

  /// 原始 mpkg 路径。
  final String mpkgPath;

  /// 展示标题。
  final String title;

  /// 原始封包大小。
  final int sizeBytes;

  /// 原始封包修改时间（毫秒），用于判断源文件是否变化。
  final int modifiedMs;

  /// 缓存里的视频路径。
  final String videoPath;

  /// 视频字节数。
  final int videoBytes;

  /// 缓存里的封面路径。
  final String? previewPath;

  /// 总时长（毫秒），首次播放后回填。
  final int durationMs;

  /// 上次播放位置（毫秒）。
  final int lastPositionMs;

  /// 入库时间（毫秒）。
  final int addedAtMs;

  /// 最近播放时间（毫秒），用于排序。
  final int lastPlayedAtMs;

  File get mpkgFile => File(mpkgPath);

  String get fileName => mpkgPath.split(Platform.pathSeparator).last;

  double get progressFraction {
    if (durationMs <= 0) {
      return 0;
    }
    return (lastPositionMs / durationMs).clamp(0.0, 1.0);
  }

  LibraryEntry copyWith({
    String? title,
    String? videoPath,
    int? videoBytes,
    String? previewPath,
    int? durationMs,
    int? lastPositionMs,
    int? addedAtMs,
    int? lastPlayedAtMs,
    int? sizeBytes,
    int? modifiedMs,
  }) =>
      LibraryEntry(
        id: id,
        mpkgPath: mpkgPath,
        title: title ?? this.title,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        modifiedMs: modifiedMs ?? this.modifiedMs,
        videoPath: videoPath ?? this.videoPath,
        videoBytes: videoBytes ?? this.videoBytes,
        previewPath: previewPath ?? this.previewPath,
        durationMs: durationMs ?? this.durationMs,
        lastPositionMs: lastPositionMs ?? this.lastPositionMs,
        addedAtMs: addedAtMs ?? this.addedAtMs,
        lastPlayedAtMs: lastPlayedAtMs ?? this.lastPlayedAtMs,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'mpkgPath': mpkgPath,
        'title': title,
        'sizeBytes': sizeBytes,
        'modifiedMs': modifiedMs,
        'videoPath': videoPath,
        'videoBytes': videoBytes,
        'previewPath': previewPath,
        'durationMs': durationMs,
        'lastPositionMs': lastPositionMs,
        'addedAtMs': addedAtMs,
        'lastPlayedAtMs': lastPlayedAtMs,
      };

  static LibraryEntry? fromJson(Map<String, dynamic> map) {
    final Object? id = map['id'];
    final Object? mpkgPath = map['mpkgPath'];
    final Object? videoPath = map['videoPath'];
    if (id is! String || mpkgPath is! String || videoPath is! String) {
      return null;
    }
    return LibraryEntry(
      id: id,
      mpkgPath: mpkgPath,
      title: (map['title'] as String?) ?? mpkgPath.split(Platform.pathSeparator).last,
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      modifiedMs: (map['modifiedMs'] as num?)?.toInt() ?? 0,
      videoPath: videoPath,
      videoBytes: (map['videoBytes'] as num?)?.toInt() ?? 0,
      previewPath: map['previewPath'] as String?,
      durationMs: (map['durationMs'] as num?)?.toInt() ?? 0,
      lastPositionMs: (map['lastPositionMs'] as num?)?.toInt() ?? 0,
      addedAtMs: (map['addedAtMs'] as num?)?.toInt() ?? 0,
      lastPlayedAtMs: (map['lastPlayedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 生成稳定 id：路径 + 大小 + 修改时间 → FNV-1a 32 位哈希。
///
/// 同一文件内容变化（重新导出）会得到新 id，避免播放到旧缓存。
String stableIdFor(String path, int size, int modifiedMs) {
  int hash = 0x811C9DC5;
  for (final int unit in '$path|$size|$modifiedMs'.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}
