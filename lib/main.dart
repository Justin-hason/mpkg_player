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

/// 应用外壳：粉绿 Apple 风（取色自宣传片 promo/stage/full.css）。
class MpkgPlayerApp extends StatelessWidget {
  const MpkgPlayerApp({super.key, required this.store, required this.cache, required this.settings, this.initialMpkgPath});
  final LibraryStore store;
  final MpkgCache cache;
  final AppSettings settings;
  final String? initialMpkgPath;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: kPinkDeep, brightness: Brightness.light).copyWith(
      primary: kPinkDeep,
      onPrimary: kInk,
      secondary: kMint,
      onSecondary: kInk,
      surface: const Color(0xFFFBF6F6),
      onSurface: kInk,
      onSurfaceVariant: kInkMuted,
      outline: kInkFaint,
    );
    return MaterialApp(
      title: 'mpkg Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        brightness: Brightness.light,
        scaffoldBackgroundColor: kBlush,
        appBarTheme: AppBarTheme(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          foregroundColor: kInk,
          titleTextStyle: const TextStyle(color: kInk, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.6),
        ),
        cardTheme: CardThemeData(
          color: Colors.white.withValues(alpha: .72),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFFFDF7F7),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        ),
        popupMenuTheme: PopupMenuThemeData(
          color: const Color(0xFFFDF7F7),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          textStyle: const TextStyle(color: kInk, fontSize: 14, fontWeight: FontWeight.w500),
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: kInkGreen2,
          contentTextStyle: const TextStyle(color: kCream, fontSize: 13),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        sliderTheme: SliderThemeData(
          activeTrackColor: kPinkDeep,
          inactiveTrackColor: kInk.withValues(alpha: .12),
          thumbColor: kPinkDeep,
          overlayColor: kPink.withValues(alpha: .18),
        ),
        switchTheme: SwitchThemeData(
          thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? kPinkDeep : kCream),
          trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? kPink.withValues(alpha: .55) : kInk.withValues(alpha: .12)),
        ),
        dividerTheme: DividerThemeData(color: kInk.withValues(alpha: .08)),
      ),
      home: LibraryPage(store: store, cache: cache, settings: settings, initialMpkgPath: initialMpkgPath),
    );
  }
}
