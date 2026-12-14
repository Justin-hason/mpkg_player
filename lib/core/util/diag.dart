import 'dart:convert';
import 'dart:io';

/// 自检/诊断通道。
///
/// 启动参数里带 `--diag=<文件路径>` 时，播放链路上的关键指标（解包结果、
/// 视频分辨率、时长、播放位置、hwdec 实际模式、错误）会实时写成一份 JSON，
/// 供 `scripts/smoke_test_windows.ps1` 之类的自动化脚本断言
/// “真的解包了、真的解码出画了”，而不是只看进程有没有活着。
class Diag {
  Diag._();

  /// null 表示未开启诊断。
  static String? outputPath;

  static bool get enabled => outputPath != null;

  static final Map<String, Object?> _data = <String, Object?>{
    'startedAt': DateTime.now().toIso8601String(),
  };

  /// 从启动参数里解析 `--diag=path`。
  static String? pathFromArgs(List<String> args) {
    for (final String arg in args) {
      if (arg.startsWith('--diag=')) {
        final String value = arg.substring('--diag='.length).trim();
        if (value.isNotEmpty) {
          return value;
        }
      }
    }
    return null;
  }

  /// 记录一项指标（立即落盘，进程被强杀也不丢）。
  static void put(String key, Object? value) {
    if (!enabled) {
      return;
    }
    _data[key] = value;
    _flush();
  }

  static void append(String key, Object value) {
    if (!enabled) {
      return;
    }
    final Object? existing = _data[key];
    if (existing is List) {
      existing.add(value);
    } else {
      _data[key] = <Object>[value];
    }
    _flush();
  }

  /// 删除一项指标（例如输出分辨率改回「原始」时清掉 outputSize）。
  static void remove(String key) {
    if (!enabled) {
      return;
    }
    if (_data.remove(key) != null) {
      _flush();
    }
  }

  static void _flush() {
    final String? path = outputPath;
    if (path == null) {
      return;
    }
    try {
      _data['updatedAt'] = DateTime.now().toIso8601String();
      File(path).writeAsStringSync(json.encode(_data), flush: true);
    } catch (_) {
      // 诊断写盘失败不能影响播放。
    }
  }
}
