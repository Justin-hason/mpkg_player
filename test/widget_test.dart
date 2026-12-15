import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpkg_player/main.dart';
import 'package:mpkg_player/ui/style.dart';
import 'package:mpkg_player/core/library.dart';
import 'package:mpkg_player/core/cache.dart';
import 'package:mpkg_player/core/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late LibraryStore store;
  late MpkgCache cache;
  late AppSettings settings;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('mpkg_widget_');
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = LibraryStore(Directory('${tempDir.path}/support'));
    await store.load();
    cache = MpkgCache(root: Directory('${tempDir.path}/cache'));
    settings = await AppSettings.load();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('空库显示拖入提示与导入按钮', (WidgetTester tester) async {
    await tester.pumpWidget(
      MpkgPlayerApp(store: store, cache: cache, settings: settings),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('mpkg Player'), findsOneWidget);
    expect(find.textContaining('拖入 .mpkg 封包'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.tune), findsOneWidget);
  });

  testWidgets('库里有条目时渲染标题/体积/进度条', (WidgetTester tester) async {
    // 写盘是真实 IO，必须放在 runAsync 里，否则 fakeAsync 区域里永远等不到完成。
    await tester.runAsync(() async {
      await store.upsert(
        const LibraryEntry(
          id: 'demo',
          mpkgPath: r'F:\wall\demo.mpkg',
          title: '夜景 4K',
          sizeBytes: 1000000,
          modifiedMs: 1,
          videoPath: r'F:\cache\demo.mp4',
          videoBytes: 3670016,
          durationMs: 60000,
          lastPositionMs: 15000,
        ),
      );
    });

    await tester.pumpWidget(
      MpkgPlayerApp(store: store, cache: cache, settings: settings),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('夜景 4K'), findsOneWidget);
    expect(find.textContaining('3.5 MB'), findsOneWidget);
    expect(find.textContaining('1:00'), findsOneWidget);
    expect(find.byType(PastelBar), findsOneWidget);
  });

  testWidgets('设置面板可以打开并显示硬解开关', (WidgetTester tester) async {
    await tester.pumpWidget(
      MpkgPlayerApp(store: store, cache: cache, settings: settings),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('播放设置'), findsOneWidget);
    expect(find.textContaining('硬件解码'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNWidgets(2));

    // 关掉硬解：偏好要落盘并可读回。
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.hardwareDecoding, isFalse);

    // 打开夜间主题：偏好落盘并切到夜间配色。
    await tester.tap(find.byType(SwitchListTile).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.nightMode, isTrue);
  });

  test('Diag 解析 --diag= 参数', () {
    expect(Diag.pathFromArgs(<String>['a.mpkg', '--diag=C:\\out.json']), r'C:\out.json');
    expect(Diag.pathFromArgs(<String>['--diag=']), isNull);
    expect(Diag.pathFromArgs(<String>['a.mpkg']), isNull);
  });
}
