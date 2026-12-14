import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/library/library_store.dart';
import 'core/mpkg/mpkg_cache.dart';
import 'core/settings/app_settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // media_kit(libmpv) 必须先初始化，否则 Player 构造会抛异常。
  MediaKit.ensureInitialized();

  final Directory supportDir = await getApplicationSupportDirectory();
  final LibraryStore store = LibraryStore(supportDir);
  await store.load();

  final AppSettings settings = await AppSettings.load();

  final MpkgCache cache = MpkgCache(
    root: Directory(p.join(supportDir.path, 'mpkg_cache')),
  );
  await cache.ensureReady();
  // 启动后台清理，不阻塞首帧。
  unawaited(cache.enforceLimit());

  runApp(MpkgPlayerApp(store: store, cache: cache, settings: settings));
}
