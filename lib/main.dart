import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'core/common.dart';
import 'core/unpack_store.dart';
import 'ui/style.dart';
import 'ui/unpack_page.dart';

/// 入口：args 来自平台（Windows 命令行参数；Android 为空，走 OpenRequestChannel）。
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final support = await getApplicationSupportDirectory();
  final store = UnpackStore(support);
  await store.load();
  final settings = await AppSettings.load();
  await OpenRequestChannel.bind();
  runApp(MpkgUnpackerApp(store: store, settings: settings, initialMpkgPath: OpenRequestChannel.pathFromArgs(args)));
}

/// 应用外壳：日间「粉绿 Apple 风」/ 夜间「浅蓝 + 浅粉」低亮度主题，随设置实时切换。
class MpkgUnpackerApp extends StatelessWidget {
  const MpkgUnpackerApp({super.key, required this.store, required this.settings, this.initialMpkgPath});
  final UnpackStore store;
  final AppSettings settings;
  final String? initialMpkgPath;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => MaterialApp(
        title: 'mpkg Unpacker',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(settings.nightMode ? AppPalette.night : AppPalette.day),
        home: UnpackPage(store: store, settings: settings, initialMpkgPath: initialMpkgPath),
      ),
    );
  }
}
