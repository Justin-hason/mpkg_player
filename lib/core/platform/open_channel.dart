import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// 外部"打开 .mpkg"请求的统一入口。
///
/// * Windows：`main(List<String> args)` 拿到的是启动参数，
///   由 `windows/runner/main.cpp` 通过 `set_dart_entrypoint_arguments` 传入；
///   Explorer 双击关联文件、拖文件到 exe 图标上都会走到这里。
/// * Android：`MainActivity` 收到 `ACTION_VIEW` / `ACTION_SEND` 后把文件复制进
///   应用 cache，再通过 `mpkg_player/open` 通道转发路径（含冷启动的初值）。
class OpenRequestChannel {
  OpenRequestChannel._();

  static const MethodChannel channel = MethodChannel('mpkg_player/open');

  static final StreamController<String> _incoming =
      StreamController<String>.broadcast();

  /// 运行期新到的打开请求（Android 热启动 intent）。
  static Stream<String> get onOpen => _incoming.stream;

  static bool _bound = false;

  /// 绑定 Android 侧的方法通道；其他平台是空操作。
  static Future<void> bind() async {
    if (_bound || !Platform.isAndroid) {
      return;
    }
    _bound = true;
    channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'openMpkg') {
        final Object? args = call.arguments;
        if (args is String && args.isNotEmpty) {
          _incoming.add(args);
        }
      }
      return null;
    });
    try {
      // 冷启动：进程因 intent 启动时，路径在 Activity 里排队。
      final String? initial = await channel.invokeMethod<String>(
        'getInitialPath',
      );
      if (initial != null && initial.isNotEmpty) {
        _incoming.add(initial);
      }
    } on PlatformException catch (_) {
      // 没有原生实现时静默跳过（例如测试环境）。
    } on MissingPluginException catch (_) {
      // 同上。
    }
  }

  /// 从命令行参数里挑出第一个存在的 .mpkg 路径。
  static String? pathFromArgs(List<String> args) {
    for (final String raw in args) {
      final String arg = raw.trim();
      if (arg.isEmpty || arg.startsWith('-')) {
        continue;
      }
      final String unquoted = arg.replaceAll(RegExp(r'^"|"$'), '');
      if (!unquoted.toLowerCase().endsWith('.mpkg')) {
        continue;
      }
      if (File(unquoted).existsSync()) {
        return unquoted;
      }
    }
    return null;
  }
}
