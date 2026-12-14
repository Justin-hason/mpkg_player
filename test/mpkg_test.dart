import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpkg_player/core/mpkg/mpkg_cache.dart';
import 'package:mpkg_player/core/mpkg/mpkg_format.dart';
import 'package:mpkg_player/core/mpkg/mpkg_metadata.dart';
import 'package:mpkg_player/core/mpkg/mpkg_reader.dart';

/// 按 PKGM0014 布局合成一个测试封包。
Uint8List buildPackage(List<(String, List<int>)> files) {
  final BytesBuilder table = BytesBuilder();
  final BytesBuilder data = BytesBuilder();
  int offset = 0;
  for (final (String name, List<int> bytes) in files) {
    final Uint8List nameBytes = Uint8List.fromList(name.codeUnits);
    final ByteData header = ByteData(4);
    header.setUint32(0, nameBytes.length, Endian.little);
    table.add(header.buffer.asUint8List());
    table.add(nameBytes);
    final ByteData entry = ByteData(8);
    entry.setUint32(0, offset, Endian.little);
    entry.setUint32(4, bytes.length, Endian.little);
    table.add(entry.buffer.asUint8List());
    data.add(bytes);
    offset += bytes.length;
  }

  final BytesBuilder out = BytesBuilder();
  out.add(<int>[0x08, 0x00, 0x00, 0x00]);
  out.add(MpkgFormat.signature);
  final ByteData count = ByteData(4);
  count.setUint32(0, files.length, Endian.little);
  out.add(count.buffer.asUint8List());
  out.add(table.toBytes());
  out.add(data.toBytes());
  return out.toBytes();
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mpkg_test_');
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

  group('MpkgArchive', () {
    test('解析目录并定位视频条目', () async {
      final List<int> videoBytes = List<int>.generate(5000, (int i) => i % 251);
      final File file = await writePackage('a.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', videoBytes),
        ('project.json', utf8.encode('{"title":"测试壁纸","type":"video"}')),
        ('preview.gif', <int>[0x47, 0x49, 0x46, 0x38, 0x39, 0x61]),
        ('scene.json', '{}'.codeUnits),
      ]);

      final MpkgArchive archive = await MpkgArchive.open(file);
      expect(archive.entries.length, 4);
      expect(archive.entries.first.name, 'wallpaper.mp4');
      expect(archive.findVideoEntry()?.name, 'wallpaper.mp4');
      expect(archive.findPreviewEntry()?.name, 'preview.gif');
      expect(archive.looksLikeScene, isFalse);

      final Uint8List extracted = await archive.readEntryBytes(
        archive.findVideoEntry()!,
        limit: 1 << 20,
      );
      expect(extracted.length, videoBytes.length);
      expect(extracted[4999], videoBytes[4999]);

      await MpkgArchive.open(file).then((MpkgArchive other) async {
        final Uint8List project = await other.readEntryBytes(
          other.findEntry('project.json')!,
        );
        expect(utf8.decode(project), contains('测试壁纸'));
      });
    });

    test('拒绝非 mpkg 文件', () async {
      final File bogus = File('${tempDir.path}/bad.mpkg');
      await bogus.writeAsBytes(List<int>.filled(64, 0x41));
      expect(
        () => MpkgArchive.open(bogus),
        throwsA(isA<MpkgException>()),
      );
    });

    test('拒绝被截断的封包', () async {
      final Uint8List full = buildPackage(<(String, List<int>)>[
        ('wallpaper.mp4', List<int>.filled(4096, 0x7)),
      ]);
      final File truncated = File('${tempDir.path}/cut.mpkg');
      await truncated.writeAsBytes(full.sublist(0, full.length ~/ 2));
      expect(
        () => MpkgArchive.open(truncated),
        throwsA(isA<MpkgException>()),
      );
    });

    test('场景型封包没有视频条目', () async {
      final File file = await writePackage('scene.mpkg', <(String, List<int>)>[
        ('scene.json', '{"camera":{}}'.codeUnits),
        ('preview.gif', <int>[0x47, 0x49, 0x46]),
      ]);
      final MpkgArchive archive = await MpkgArchive.open(file);
      expect(archive.findVideoEntry(), isNull);
      expect(archive.looksLikeScene, isTrue);
    });
  });

  group('MpkgCache', () {
    test('解包到缓存并命中缓存', () async {
      final List<int> videoBytes = List<int>.generate(200000, (int i) => i % 256);
      final File file = await writePackage('cache.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', videoBytes),
        ('project.json', utf8.encode('{"title":"Cache Test"}')),
      ]);
      final MpkgCache cache = MpkgCache(
        root: Directory('${tempDir.path}/cache'),
      );

      double lastProgress = 0;
      final PrepareResult first = await cache.prepare(
        file,
        onProgress: (double value) => lastProgress = value,
      );
      expect(first.fromCache, isFalse);
      expect(first.title, 'Cache Test');
      expect(first.videoBytes, videoBytes.length);
      expect(lastProgress, greaterThan(0.9));
      expect(await File(first.videoPath).length(), videoBytes.length);

      final PrepareResult second = await cache.prepare(file);
      expect(second.fromCache, isTrue);
      expect(second.videoPath, first.videoPath);
    });
  });

  group('MpkgMetadata', () {
    test('容错解析 project.json', () {
      final MpkgMetadata meta = MpkgMetadata.parse(
        '{"title":"夜景","type":"video","file":"wallpaper.mp4","description":"<p>hi</p>"}',
      );
      expect(meta.title, '夜景');
      expect(meta.isVideo, isTrue);
      expect(meta.plainDescription, 'hi');
    });

    test('坏 JSON 退化为空元数据', () {
      expect(MpkgMetadata.parse('not json').title, isNull);
      expect(MpkgMetadata.parse(null).title, isNull);
    });
  });
}
