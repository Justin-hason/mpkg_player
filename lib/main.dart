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

/// 深色 Material 3 应用外壳。
class MpkgPlayerApp extends StatelessWidget {
  const MpkgPlayerApp({super.key, required this.store, required this.cache, required this.settings, this.initialMpkgPath});
  final LibraryStore store;
  final MpkgCache cache;
  final AppSettings settings;
  final String? initialMpkgPath;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF3DDC97), brightness: Brightness.dark);
    return MaterialApp(
      title: 'mpkg Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101214),
        appBarTheme: AppBarTheme(
          backgroundColor: const Color(0xFF101214),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(color: scheme.onSurface, fontSize: 18, fontWeight: FontWeight.w600),
        ),
        cardTheme: CardThemeData(color: const Color(0xFF191C1F), elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        dialogTheme: DialogThemeData(backgroundColor: const Color(0xFF191C1F), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
        sliderTheme: SliderThemeData(activeTrackColor: scheme.primary, inactiveTrackColor: scheme.primary.withValues(alpha: .24), thumbColor: scheme.primary),
      ),
      home: LibraryPage(store: store, cache: cache, settings: settings, initialMpkgPath: initialMpkgPath),
    );
  }
}
