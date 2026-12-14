import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpkg_player/core/library.dart';
import 'package:mpkg_player/core/common.dart';

void main() {
  group('formatDuration', () {
    test('分秒', () {
      expect(formatDuration(Duration.zero), '0:00');
      expect(formatDuration(const Duration(seconds: 9)), '0:09');
      expect(formatDuration(const Duration(seconds: 65)), '1:05');
      expect(formatDuration(const Duration(minutes: 12, seconds: 3)), '12:03');
    });

    test('超过一小时', () {
      expect(
        formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  group('倍速档位', () {
    test('覆盖 0.25x ~ 2x', () {
      expect(kRatePresets.first, 0.25);
      expect(kRatePresets.last, 2.0);
      expect(kRatePresets, contains(1.0));
      expect(
        kRatePresets.every((double v) => v >= 0.25 && v <= 2.0),
        isTrue,
      );
    });
  });

  group('输出分辨率档位', () {
    test('三档映射 + 跟随视频', () {
      expect(kOutputHeightPresets, <int>[0, 1080, 1440, 2160]);
      expect(outputSizeFor(1080), (width: 1920, height: 1080));
      expect(outputSizeFor(1440), (width: 2560, height: 1440));
      expect(outputSizeFor(2160), (width: 3840, height: 2160));
      expect(outputSizeFor(0), isNull);
      expect(outputHeightLabel(1080), '1080p');
      expect(outputHeightLabel(1440), '2K');
      expect(outputHeightLabel(2160), '4K');
      expect(outputHeightLabel(0), '原始');
    });

    test('未知档位归一到原始', () {
      expect(normalizeOutputHeight(720), 0);
      expect(normalizeOutputHeight(-1), 0);
      expect(normalizeOutputHeight(1440), 1440);
    });
  });

  group('OpenRequestChannel.pathFromArgs', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('mpkg_args_');
    });
    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('挑出存在的 .mpkg，忽略开关参数', () async {
      final File pkg = File('${tempDir.path}/demo.MPKG');
      await pkg.writeAsBytes(<int>[1, 2, 3]);
      expect(
        OpenRequestChannel.pathFromArgs(<String>[
          '--enable-dart-profiling',
          '"${pkg.path}"',
        ]),
        pkg.path,
      );
    });

    test('不存在的文件返回 null', () {
      expect(
        OpenRequestChannel.pathFromArgs(<String>['C:/nope/missing.mpkg']),
        isNull,
      );
      expect(OpenRequestChannel.pathFromArgs(<String>['--foo=bar']), isNull);
      expect(OpenRequestChannel.pathFromArgs(<String>[]), isNull);
    });
  });

  group('LibraryEntry', () {
    test('进度比例被夹紧在 0..1', () {
      const LibraryEntry entry = LibraryEntry(
        id: 'x',
        mpkgPath: 'a.mpkg',
        title: 't',
        sizeBytes: 100,
        modifiedMs: 0,
        videoPath: 'v.mp4',
        videoBytes: 100,
        durationMs: 10000,
        lastPositionMs: 25000,
      );
      expect(entry.progressFraction, 1.0);
    });

    test('JSON 往返', () {
      final LibraryEntry entry = LibraryEntry(
        id: 'abc',
        mpkgPath: r'C:\wall\a.mpkg',
        title: '夜景',
        sizeBytes: 1024,
        modifiedMs: 42,
        videoPath: 'v.mp4',
        videoBytes: 512,
        previewPath: 'preview.gif',
        durationMs: 90000,
        lastPositionMs: 15000,
        addedAtMs: 1,
        lastPlayedAtMs: 2,
      );
      final LibraryEntry? restored =
          LibraryEntry.fromJson(entry.toJson());
      expect(restored, isNotNull);
      expect(restored!.title, '夜景');
      expect(restored.lastPositionMs, 15000);
      expect(restored.durationMs, 90000);
      expect(restored.progressFraction, closeTo(0.1667, 0.001));
      expect(restored.fileName, 'a.mpkg');
    });

    test('稳定 id 随内容变化', () {
      expect(stableIdFor('/a/b.mpkg', 10, 100), stableIdFor('/a/b.mpkg', 10, 100));
      expect(
        stableIdFor('/a/b.mpkg', 10, 100),
        isNot(stableIdFor('/a/b.mpkg', 11, 100)),
      );
    });

    test('LibraryStore 原子保存后可读回，且不丢进度', () async {
      final dir = await Directory.systemTemp.createTemp('mpkg_store_');
      try {
        final s = LibraryStore(dir);
        await s.load();
        await s.upsert(const LibraryEntry(
          id: 'x', mpkgPath: 'a.mpkg', title: 't', sizeBytes: 10, modifiedMs: 1,
          videoPath: 'v.mp4', videoBytes: 10,
        ));
        await s.updateProgress('x', positionMs: 1234, durationMs: 90000);
        final s2 = LibraryStore(dir);
        await s2.load();
        expect(s2.entries.length, 1);
        expect(s2.entries.single.lastPositionMs, 1234);
        expect(s2.entries.single.durationMs, 90000);
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
