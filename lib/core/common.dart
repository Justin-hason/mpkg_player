import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 体积格式：B / KB / MB / GB。
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes >= 1 << 30) return '${(bytes / (1 << 30)).toStringAsFixed(2)} GB';
  if (bytes >= 1 << 20) return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  if (bytes >= 1 << 10) return '${(bytes / (1 << 10)).toStringAsFixed(1)} KB';
  return '$bytes B';
}

/// 偏好设置：目前只有日间 / 夜间主题。
class AppSettings extends ChangeNotifier {
  AppSettings._(this._p);
  final SharedPreferences _p;
  static Future<AppSettings> load() async => AppSettings._(await SharedPreferences.getInstance());

  /// 夜间主题：浅蓝 + 浅粉、整体亮度更低。
  bool get nightMode => _p.getBool('ui.night') ?? false;

  Future<void> setNightMode(bool v) async => _p.setBool('ui.night', v).then((_) => notifyListeners());
}

/// 外部“打开 .mpkg”请求：Windows 走命令行参数 / 单实例转发，Android 走 intent 转发。
class OpenRequestChannel {
  static const channel = MethodChannel('mpkg_unpacker/open');
  static final _incoming = StreamController<String>.broadcast();
  static Stream<String> get onOpen => _incoming.stream;
  static bool _bound = false;
  static String? _initialPath;

  /// 冷启动时系统交给我们的文件（Android intent 复制出的路径）。
  /// 进入页面时取一次并清空——不能走广播流，因为 bind() 发生在 runApp 之前，
  /// 那时还没有任何监听者，事件会丢。
  static String? takeInitialPath() {
    final path = _initialPath;
    _initialPath = null;
    return path;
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

  static String? pathFromArgs(List<String> args) {
    for (final raw in args) {
      final arg = raw.trim().replaceAll(RegExp(r'^"|"$'), '');
      if (arg.isEmpty || arg.startsWith('-') || !arg.toLowerCase().endsWith('.mpkg')) continue;
      if (File(arg).existsSync()) return arg;
    }
    return null;
  }

  /// Android：系统文档选择器 → 原生流式复制到 files/mpkg_inbox → 返回真实路径列表。
  /// 不用 file_selector 的 openFiles（它会把整个文件读进 byte[]，大封包会 OOM）。
  static Future<List<String>> pickMpkg() async {
    final list = await channel.invokeListMethod<String>('pickMpkg');
    return (list ?? const <String>[]).toList();
  }
}
