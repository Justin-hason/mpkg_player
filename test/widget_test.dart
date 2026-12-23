import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpkg_unpacker/core/common.dart';
import 'package:mpkg_unpacker/core/unpack_store.dart';
import 'package:mpkg_unpacker/main.dart';
import 'package:mpkg_unpacker/ui/style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory tempDir;
  late UnpackStore store;
  late AppSettings settings;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('mpkg_unpacker_widget_');
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = UnpackStore(Directory('${tempDir.path}/support'));
    await store.load();
    settings = await AppSettings.load();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('空记录显示拖入提示与导入 / 设置按钮', (WidgetTester tester) async {
    await tester.pumpWidget(MpkgUnpackerApp(store: store, settings: settings));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('mpkg Unpacker'), findsOneWidget);
    expect(find.text('打开。解包。'), findsOneWidget);
    expect(find.textContaining('拖入 .mpkg 封包'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byIcon(Icons.tune), findsOneWidget);
  });

  testWidgets('有记录时显示标题 / 体积 / 条目数 / 状态', (WidgetTester tester) async {
    await tester.runAsync(() async {
      await store.upsert(
        const UnpackRecord(
          id: 'demo', mpkgPath: r'D:\wall\demo.mpkg', title: '夜景 4K',
          sizeBytes: 1048576, modifiedMs: 1, entryCount: 3, totalBytes: 3670016, addedAtMs: 2,
        ),
      );
      await store.upsert(
        const UnpackRecord(
          id: 'done', mpkgPath: r'D:\wall\done.mpkg', title: '已解好',
          sizeBytes: 2 * 1024 * 1024, modifiedMs: 1, entryCount: 2, totalBytes: 100, addedAtMs: 1,
          lastOutputDir: r'D:\out\已解好', lastUnpackedAtMs: 5,
        ),
      );
    });

    await tester.pumpWidget(MpkgUnpackerApp(store: store, settings: settings));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('夜景 4K'), findsOneWidget);
    expect(find.textContaining('1.0 MB'), findsOneWidget);
    expect(find.textContaining('待解包'), findsOneWidget);
    expect(find.text('已解好'), findsOneWidget);
    expect(find.textContaining('2.0 MB'), findsOneWidget);
    expect(find.textContaining('已解包'), findsOneWidget);
    expect(find.byType(PastelBar), findsOneWidget);
  });

  testWidgets('设置面板可以打开并切换夜间主题', (WidgetTester tester) async {
    await tester.pumpWidget(MpkgUnpackerApp(store: store, settings: settings));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('解包设置'), findsOneWidget);
    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(find.textContaining('夜间主题'), findsOneWidget);
    expect(find.text('清空解包记录'), findsOneWidget);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(settings.nightMode, isTrue);
  });
}
