import 'dart:convert';

/// 从封包内 `project.json` 提取的展示信息。
///
/// Wallpaper Engine 的工程文件字段繁多且随版本变化，这里只做容错读取，
/// 任何异常都退化为"无元数据"而不是让播放流程失败。
class MpkgMetadata {
  const MpkgMetadata({
    this.title,
    this.type,
    this.file,
    this.preview,
    this.description,
  });

  /// 壁纸标题（媒体库展示用）。
  final String? title;

  /// `video` / `scene` / `web`。
  final String? type;

  /// 主文件名，例如 `wallpaper.mp4`。
  final String? file;

  /// 预览图文件名。
  final String? preview;

  /// 描述文本（可能含 HTML，UI 侧需去掉标签）。
  final String? description;

  static const MpkgMetadata empty = MpkgMetadata();

  /// 解析 `project.json` 文本；无法解析时返回 [empty]。
  factory MpkgMetadata.parse(String? jsonText) {
    if (jsonText == null || jsonText.trim().isEmpty) {
      return empty;
    }
    try {
      final Object? decoded = json.decode(jsonText);
      if (decoded is! Map<String, dynamic>) {
        return empty;
      }
      return MpkgMetadata(
        title: _asString(decoded['title']),
        type: _asString(decoded['type']),
        file: _asString(decoded['file']),
        preview: _asString(decoded['preview']),
        description: _asString(decoded['description']),
      );
    } catch (_) {
      return empty;
    }
  }

  static String? _asString(Object? value) {
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return null;
  }

  /// 去掉描述里的 HTML 标签并压缩空白，供 UI 直接显示。
  String? get plainDescription {
    final String? raw = description;
    if (raw == null) {
      return null;
    }
    final String stripped = raw
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return stripped.isEmpty ? null : stripped;
  }

  bool get isScene => type == 'scene';
  bool get isVideo => type == null || type == 'video' || type == 'web';
}
