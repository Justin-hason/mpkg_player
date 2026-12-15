import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpkg_player/core/cache.dart';
import 'package:mpkg_player/core/mpkg.dart';

import 'mpkg_test.dart' show buildPackage;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mpkg_cache_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<File> writePackage(
    String name,
    List<(String, List<int>)> files,
  ) async {
    final File file = File('${tempDir.path}/$name');
    await file.writeAsBytes(buildPackage(files));
    return file;
  }

  group('MpkgCache.prepare', () {
    test('解包到缓存、进度上报、二次命中缓存', () async {
      final List<int> videoBytes = List<int>.generate(200000, (int i) => i % 256);
      final File file = await writePackage('cache.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', videoBytes),
        ('project.json', utf8.encode('{"title":"Cache Test"}')),
        ('preview.gif', <int>[0x47, 0x49, 0x46, 0x38]),
      ]);
      final MpkgCache cache = MpkgCache(root: Directory('${tempDir.path}/cache'));

      final List<double> progress = <double>[];
      final PrepareResult first = await cache.prepare(
        file,
        onProgress: progress.add,
      );
      expect(first.fromCache, isFalse);
      expect(first.title, 'Cache Test');
      expect(first.videoBytes, videoBytes.length);
      expect(progress, isNotEmpty);
      expect(progress.last, greaterThan(0.9));
      expect(progress.every((double v) => v >= 0 && v <= 1), isTrue);

      final Uint8List extracted = await File(first.videoPath).readAsBytes();
      expect(extracted, equals(videoBytes));
      expect(first.previewPath, isNotNull);
      expect(await File(first.previewPath!).length(), 4);

      final PrepareResult second = await cache.prepare(file);
      expect(second.fromCache, isTrue);
      expect(second.videoPath, first.videoPath);
      expect(second.title, 'Cache Test');
    });

    test('场景型封包给出明确错误', () async {
      final File file = await writePackage('scene.mpkg', <(String, List<int>)>[
        ('scene.json', utf8.encode('{"camera":{}}')),
        ('preview.gif', <int>[0x47, 0x49, 0x46]),
      ]);
      final MpkgCache cache = MpkgCache(root: Directory('${tempDir.path}/cache'));
      await expectLater(
        cache.prepare(file),
        throwsA(
          isA<MpkgException>().having(
            (MpkgException e) => e.message,
            'message',
            contains('场景型'),
          ),
        ),
      );
    });

    test('缓存文件损坏时会重新解包', () async {
      final File file = await writePackage('dirty.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', List<int>.filled(1024, 9)),
      ]);
      final MpkgCache cache = MpkgCache(root: Directory('${tempDir.path}/cache'));
      final PrepareResult first = await cache.prepare(file);
      // 把缓存里的 mp4 截断，模拟磁盘异常/清理残留。
      await File(first.videoPath).writeAsBytes(<int>[1, 2, 3]);
      final PrepareResult again = await cache.prepare(file);
      expect(again.fromCache, isFalse);
      expect(await File(again.videoPath).length(), 1024);
    });
  });

  group('MpkgCache 导出', () {
    test('导出 mp4 与全部素材', () async {
      final File file = await writePackage('export.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', List<int>.generate(5000, (int i) => i % 251)),
        ('project.json', utf8.encode('{"title":"导出测试"}')),
        ('textures/背景.png', <int>[0x89, 0x50, 0x4E, 0x47]),
      ]);
      final MpkgCache cache = MpkgCache(root: Directory('${tempDir.path}/cache'));

      final String videoPath = await cache.exportVideo(
        file,
        '${tempDir.path}/out/clip.mp4',
      );
      expect(await File(videoPath).length(), 5000);

      final int count = await cache.exportAll(
        file,
        Directory('${tempDir.path}/out/all'),
      );
      expect(count, 3);
      final File png = File('${tempDir.path}/out/all/textures/背景.png');
      expect(await png.exists(), isTrue);
      expect(await File('${tempDir.path}/out/all/wallpaper.mp4').length(), 5000);
    });
  });

  group('MpkgCache 容量管理', () {
    test('统计与整组淘汰', () async {
      final List<File> packages = <File>[];
      for (int i = 0; i < 3; i++) {
        packages.add(
          await writePackage('p$i.mpkg', <(String, List<int>)>[
            ('wallpaper.mp4', List<int>.filled(400000, i)),
            ('preview.gif', <int>[0x47, 0x49, 0x46]),
          ]),
        );
        // 拉开修改时间，保证 LRU 顺序确定。
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }

      final MpkgCache cache = MpkgCache(
        root: Directory('${tempDir.path}/cache'),
        maxCacheBytes: 900000,
      );
      for (final File file in packages) {
        await cache.prepare(file);
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }

      final CacheStats before = await cache.stats();
      expect(before.packages, 3);
      expect(before.bytes, greaterThan(900000));

      final int removed = await cache.enforceLimit();
      expect(removed, greaterThan(0));
      final CacheStats after = await cache.stats();
      expect(after.bytes, lessThanOrEqualTo(900000));
      // 保留的应该是最新访问的那个（p2）。
      expect(after.packages, greaterThanOrEqualTo(1));
      expect(
        File(
          (await cache.prepare(packages.last)).videoPath,
        ).existsSync(),
        isTrue,
      );
    });

    test('clear 清空缓存', () async {
      final File file = await writePackage('c.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', List<int>.filled(1000, 1)),
      ]);
      final MpkgCache cache = MpkgCache(root: Directory('${tempDir.path}/cache'));
      await cache.prepare(file);
      expect((await cache.stats()).bytes, greaterThan(0));
      expect(await cache.clear(), greaterThan(0));
      expect((await cache.stats()).bytes, 0);
    });

    test('超大单文件不会刚解出来就被上限清理掉', () async {
      final File file = await writePackage('big.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', List<int>.filled(400000, 1)),
      ]);
      final MpkgCache cache = MpkgCache(root: Directory('${tempDir.path}/cache'), maxCacheBytes: 100000);
      final PrepareResult r = await cache.prepare(file);
      expect(File(r.videoPath).existsSync(), isTrue);
      // 唯一的组 = 最近访问的组：即使超过上限也要保留，否则播到一半文件就没了。
      expect(await cache.enforceLimit(), 0);
      expect(File(r.videoPath).lengthSync(), 400000);
    });

    test('deleteGroup 整组清理（mp4 + 封面 + json），之后可重新解包', () async {
      final File file = await writePackage('g.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', List<int>.filled(1000, 2)),
        ('preview.gif', <int>[0x47, 0x49, 0x46]),
      ]);
      final MpkgCache cache = MpkgCache(root: Directory('${tempDir.path}/cache'));
      final PrepareResult r = await cache.prepare(file);
      await cache.deleteGroup(r.videoPath);
      expect((await cache.stats()).bytes, 0);
      final PrepareResult again = await cache.prepare(file);
      expect(again.fromCache, isFalse);
      expect(again.videoBytes, 1000);
    });
  });
}
