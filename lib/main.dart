import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'core/cache.dart';
import 'core/common.dart';
import 'core/library.dart';
import 'ui/library_page.dart';
import 'ui/style.dart';

/// 入口：args 来自平台（Windows 命令行参数；Android 为空，走 OpenRequestChannel）。
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  Diag.outputPath = Diag.pathFromArgs(args);
  MediaKit.ensureInitialized();

  final support = await getApplicationSupportDirectory();
  final store = LibraryStore(support);
  await store.load();
  final settings = await AppSettings.load();
  // 自动化/排障：--output-height=1080|1440|2160|0
  final outArg = args.where((a) => a.startsWith('--output-height=')).map((a) => int.tryParse(a.substring(16)) ?? 0).firstOrNull;
  if (outArg != null) await settings.setOutputHeight(outArg);

  final cache = MpkgCache(root: Directory(p.join(support.path, 'mpkg_cache')));
  await cache.ensureReady();
  unawaited(cache.enforceLimit());
  await OpenRequestChannel.bind();
  // 自检跑完自动退出，脚本不用杀进程。
  if (Diag.enabled) {
    Timer(const Duration(seconds: 14), () {
      Diag.put('exited', true);
      exit(0);
    });
  }
  runApp(MpkgPlayerApp(store: store, cache: cache, settings: settings, initialMpkgPath: OpenRequestChannel.pathFromArgs(args)));
}

/// 应用外壳：日间「粉绿 Apple 风」/ 夜间「浅蓝 + 浅粉」低亮度主题，随设置实时切换。
class MpkgPlayerApp extends StatelessWidget {
  const MpkgPlayerApp({super.key, required this.store, required this.cache, required this.settings, this.initialMpkgPath});
  final LibraryStore store;
  final MpkgCache cache;
  final AppSettings settings;
  final String? initialMpkgPath;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => MaterialApp(
        title: 'mpkg Player',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(settings.nightMode ? AppPalette.night : AppPalette.day),
        home: LibraryPage(store: store, cache: cache, settings: settings, initialMpkgPath: initialMpkgPath),
      ),
    );
  }
}