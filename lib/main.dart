import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/library/library_store.dart';
import 'core/mpkg/mpkg_cache.dart';
import 'core/platform/open_channel.dart';
import 'core/settings/app_settings.dart';
import 'core/util/diag.dart';

/// 入口。
///
/// [args] 由平台传入：Windows 是命令行参数（双击 .mpkg / 拖到 exe 上），
/// Android 为空（改用 [OpenRequestChannel] 的通道）。
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // 自检模式：--diag=<file> 时把解包/解码指标写成 JSON（自动化冒烟测试用）。
  Diag.outputPath = Diag.pathFromArgs(args);
  // media_kit(libmpv) 必须先初始化，否则 Player 构造会抛异常。
  MediaKit.ensureInitialized();

  final Directory supportDir = await getApplicationSupportDirectory();
  final LibraryStore store = LibraryStore(supportDir);
  await store.load();

  final AppSettings settings = await AppSettings.load();
  // 自检/自动化用：--output-height=1080|1440|2160|0 指定输出分辨率上限并记住。
  final int? forcedOutputHeight = _intArg(args, '--output-height=');
  if (forcedOutputHeight != null) {
    await settings.setOutputHeight(forcedOutputHeight);
  }

  final MpkgCache cache = MpkgCache(
    root: Directory(p.join(supportDir.path, 'mpkg_cache')),
  );
  await cache.ensureReady();
  // 启动后台清理，不阻塞首帧。
  unawaited(cache.enforceLimit());

  await OpenRequestChannel.bind();

  if (Diag.enabled) {
    // 诊断跑完就退出，脚本才不用杀进程。
    Timer(const Duration(seconds: 14), () {
      Diag.put('exited', true);
      exit(0);
    });
  }

  runApp(
    MpkgPlayerApp(
      store: store,
      cache: cache,
      settings: settings,
      initialMpkgPath: OpenRequestChannel.pathFromArgs(args),
    ),
  );
}

int? _intArg(List<String> args, String prefix) {
  for (final String arg in args) {
    if (arg.startsWith(prefix)) {
      return int.tryParse(arg.substring(prefix.length).trim());
    }
  }
  return null;
}
