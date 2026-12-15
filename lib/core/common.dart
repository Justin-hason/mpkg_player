import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 时间格式 `m:ss` / `h:mm:ss`。
String formatDuration(Duration v) {
  final s = v.inSeconds;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
  return h > 0 ? '$h:$mm:${sec.toString().padLeft(2, '0')}' : '$mm:${sec.toString().padLeft(2, '0')}';
}

const kRatePresets = <double>[0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// 输出分辨率档位（纹理高度）：0=跟随视频，1080 / 1440(2K) / 2160(4K)。
const kOutputHeightPresets = <int>[0, 1080, 1440, 2160];

int normalizeOutputHeight(int v) => kOutputHeightPresets.contains(v) ? v : 0;

({int width, int height})? outputSizeFor(int h) => switch (h) {
  1080 => (width: 1920, height: 1080),
  1440 => (width: 2560, height: 1440),
  2160 => (width: 3840, height: 2160),
  _ => null,
};

String outputHeightLabel(int h) => switch (h) { 1080 => '1080p', 1440 => '2K', 2160 => '4K', _ => '原始' };

/// 偏好设置：倍速 / 音量 / 硬解 / 输出分辨率。
class AppSettings extends ChangeNotifier {
  AppSettings._(this._p);
  final SharedPreferences _p;
  static Future<AppSettings> load() async => AppSettings._(await SharedPreferences.getInstance());

  double get rate => _p.getDouble('player.rate') ?? 1.0;
  double get volume => _p.getDouble('player.volume') ?? 100.0;
  bool get hardwareDecoding => _p.getBool('player.hwdec') ?? true;
  int get outputHeight => normalizeOutputHeight(_p.getInt('player.outputHeight') ?? 0);
  /// 夜间主题：浅蓝 + 浅粉、整体亮度更低，适合夜里看片。
  bool get nightMode => _p.getBool('ui.night') ?? false;

  Future<void> setRate(double v) async => _p.setDouble('player.rate', v).then((_) => notifyListeners());
  Future<void> setVolume(double v) async => _p.setDouble('player.volume', v).then((_) => notifyListeners());
  Future<void> setHardwareDecoding(bool v) async => _p.setBool('player.hwdec', v).then((_) => notifyListeners());
  Future<void> setOutputHeight(int v) async => _p.setInt('player.outputHeight', normalizeOutputHeight(v)).then((_) => notifyListeners());
  Future<void> setNightMode(bool v) async => _p.setBool('ui.night', v).then((_) => notifyListeners());
}

/// `--diag=<file>` 自检：把解包/解码指标实时写成 JSON，供自动化冒烟脚本断言"真的出画"。
class Diag {
  static String? outputPath;
  static bool get enabled => outputPath != null;
  static final Map<String, Object?> _data = {'startedAt': DateTime.now().toIso8601String()};

  static String? pathFromArgs(List<String> args) {
    for (final a in args) {
      if (a.startsWith('--diag=') && a.length > 7) return a.substring(7).trim();
    }
    return null;
  }

  static void put(String k, Object? v) {
    if (!enabled) return;
    _data[k] = v;
    _flush();
  }

  static void append(String k, Object v) {
    if (!enabled) return;
    final list = _data.putIfAbsent(k, () => <Object?>[]);
    if (list is List) list.add(v);
    _flush();
  }

  static void remove(String k) {
    if (enabled && _data.remove(k) != null) _flush();
  }

  static void _flush() {
    final path = outputPath;
    if (path == null) return;
    try {
      _data['updatedAt'] = DateTime.now().toIso8601String();
      File(path).writeAsStringSync(json.encode(_data), flush: true);
    } catch (_) {}
  }
}

/// 外部"打开 .mpkg"请求：Windows 走命令行参数，Android 走 MethodChannel（intent 转发）。
class OpenRequestChannel {
  static const channel = MethodChannel('mpkg_player/open');
  static final _incoming = StreamController<String>.broadcast();
  static Stream<String> get onOpen => _incoming.stream;
  static bool _bound = false;
  static String? _initialPath;

  /// 冷启动时系统交给我们的文件（Android intent 复制出的路径）。
  /// 进入页面时取一次并清空——不能走广播流，因为 bind() 发生在 runApp 之前，
  /// 那时还没有任何监听者，事件会丢。
  static String? takeInitialPath() {
    final p = _initialPath;
    _initialPath = null;
    return p;
  }

  static Future<void> bind() async {
    if (_bound) return;
    _bound = true;
    channel.setMethodCallHandler((c) async {
      final a = c.arguments;
      if (c.method == 'openMpkg' && a is String && a.isNotEmpty) _incoming.add(a);
      return null;
    });
    // Windows 的单实例转发也走这个通道（原生在已有窗口上 invokeMethod('openMpkg')）。
    if (!Platform.isAndroid) return;
    try {
      final initial = await channel.invokeMethod<String>('getInitialPath');
      if (initial != null && initial.isNotEmpty) _initialPath = initial;
    } on MissingPluginException {
      // 测试环境没有原生实现。
    } on PlatformException {
      // 原生侧失败不阻塞启动。
    }
  }

  /// 把文件保存进系统相册（Android MediaStore，视频进 Movies、图片进 Pictures）。
  /// 返回保存后的 uri（Android 10+）或绝对路径（更老系统）；没有原生实现时抛 MissingPluginException。
  static Future<String?> addToGallery(String path, String mime, {String? name}) async {
    final args = <String, dynamic>{'path': path, 'mime': mime};
    if (name != null) args['name'] = name;
    return channel.invokeMethod<String>('addToGallery', args);
  }

  static String? pathFromArgs(List<String> args) {
    for (final raw in args) {
      final arg = raw.trim().replaceAll(RegExp(r'^"|"$'), '');
      if (arg.isEmpty || arg.startsWith('-') || !arg.toLowerCase().endsWith('.mpkg')) continue;
      if (File(arg).existsSync()) return arg;
    }
    return null;
  }

  /// Android：系统文档选择器 → 原生流式复制到 files/mpkg_inbox → 返回真实路径列表。
  /// 不用 file_selector 的 openFiles（它会把整个文件读进 byte[]，大封包必 OOM）。
  static Future<List<String>> pickMpkg() async {
    final list = await channel.invokeListMethod<String>('pickMpkg');
    return (list ?? const <String>[]).toList();
  }
}
