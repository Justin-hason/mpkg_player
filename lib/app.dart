import 'package:material_ui/material_ui.dart';

import 'core/library/library_store.dart';
import 'core/mpkg/mpkg_cache.dart';
import 'core/settings/app_settings.dart';
import 'features/library/library_page.dart';

/// 应用根组件：深色 Material 3 主题 + 媒体库首页。
class MpkgPlayerApp extends StatelessWidget {
  const MpkgPlayerApp({
    super.key,
    required this.store,
    required this.cache,
    required this.settings,
    this.initialMpkgPath,
  });

  final LibraryStore store;
  final MpkgCache cache;
  final AppSettings settings;

  /// 启动时直接打开的封包（双击关联文件 / 命令行参数）。
  final String? initialMpkgPath;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3DDC97),
      brightness: Brightness.dark,
    );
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
          titleTextStyle: TextStyle(
            color: scheme.onSurface,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFF191C1F),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFF191C1F),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
        sliderTheme: SliderThemeData(
          activeTrackColor: scheme.primary,
          inactiveTrackColor: scheme.primary.withValues(alpha: 0.24),
          thumbColor: scheme.primary,
        ),
      ),
      home: LibraryPage(
        store: store,
        cache: cache,
        settings: settings,
        initialMpkgPath: initialMpkgPath,
      ),
    );
  }
}
