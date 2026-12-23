import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpkg_unpacker/core/mpkg.dart';
import 'package:mpkg_unpacker/core/unpack.dart';
import 'package:mpkg_unpacker/core/unpack_store.dart';
import 'package:path/path.dart' as p;

/// 按 PKGM0014 布局合成一个测试封包（与 tools/make_mpkg.py 的 pack 一致）。
Uint8List buildPackage(List<(String, List<int>)> files) {
  final BytesBuilder table = BytesBuilder();
  final BytesBuilder data = BytesBuilder();
  int offset = 0;
  for (final (String name, List<int> bytes) in files) {
    final List<int> nameBytes = utf8.encode(name);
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
    tempDir = await Directory.systemTemp.createTemp('mpkg_unpack_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<File> writePackage(String name, List<(String, List<int>)> files) async {
    final File file = File('${tempDir.path}/$name');
    await file.writeAsBytes(buildPackage(files));
    return file;
  }

  group('inspectMpkgSync', () {
    test('从 project.json 读标题 / 条目数 / 总字节', () async {
      final project = utf8.encode('{"title":"MiSide Mita","type":"video"}');
      final File file = await writePackage('a.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', List<int>.filled(5000, 3)),
        ('project.json', project),
        ('preview.jpg', List<int>.filled(10, 4)),
      ]);
      final info = inspectMpkgSync(file);
      expect(info.title, 'MiSide Mita');
      expect(info.entryCount, 3);
      expect(info.totalBytes, 5000 + project.length + 10);
    });

    test('没有 project.json 时回退到文件名', () async {
      final File file = await writePackage('夜景 4K.mpkg', <(String, List<int>)>[
        ('a.bin', <int>[1, 2]),
      ]);
      expect(inspectMpkgSync(file).title, '夜景 4K');
      expect(inspectMpkgSync(file, fallbackTitle: '自定义').title, '自定义');
    });

    test('坏封包抛 MpkgException', () async {
      final File bogus = File('${tempDir.path}/bad.mpkg');
      await bogus.writeAsBytes(List<int>.filled(100, 0x41));
      expect(() => inspectMpkgSync(bogus), throwsA(isA<MpkgException>()));
    });
  });

  group('unpackPackage', () {
    test('解包全部条目：逐字节原样、目录结构保留、原始封包不动', () async {
      final video = List<int>.generate(3 * 1024 * 1024 + 123, (i) => (i * 31) % 251);
      final settingsJson = utf8.encode('{"a":1}');
      final File pkg = await writePackage('demo.mpkg', <(String, List<int>)>[
        ('wallpaper.mp4', video),
        ('data/settings.json', settingsJson),
        ('preview.gif', <int>[0x47, 0x49, 0x46, 0x38]),
      ]);
      final List<int> before = await pkg.readAsBytes();
      final Directory dest = Directory(p.join(tempDir.path, 'out'))..createSync();
      final List<double> progress = <double>[];
      final UnpackResult res = await unpackPackage(pkg, dest, folderName: '夜景 4K', onProgress: (v, _) => progress.add(v));

      expect(p.basename(res.outputDir), '夜景 4K');
      expect(res.fileCount, 3);
      expect(res.totalBytes, video.length + settingsJson.length + 4);
      expect(await File(p.join(res.outputDir, 'wallpaper.mp4')).readAsBytes(), video);
      expect(await File(p.join(res.outputDir, 'data', 'settings.json')).readAsBytes(), settingsJson);
      expect(programPathUnder(res.outputDir, 'preview.gif'), isTrue);
      expect(progress, isNotEmpty);
      expect(progress.last, 1.0);
      expect(await pkg.readAsBytes(), before, reason: '原始封包不应被改动');

      // 再次解包：新建 (2) 文件夹，老文件原样保留。
      final UnpackResult res2 = await unpackPackage(pkg, dest, folderName: '夜景 4K');
      expect(res2.outputDir, isNot(res.outputDir));
      expect(p.basename(res2.outputDir), '夜景 4K (2)');
      expect(await File(p.join(res.outputDir, 'wallpaper.mp4')).readAsBytes(), video);
      expect(await File(p.join(res2.outputDir, 'wallpaper.mp4')).readAsBytes(), video);
    });

    test('同名 / 大小写冲突条目自动改名，两个都保留', () async {
      final File pkg = await writePackage('dup.mpkg', <(String, List<int>)>[
        ('Hero.mp4', <int>[1, 1, 1]),
        ('hero.mp4', <int>[2, 2]),
        ('hero.mp4', <int>[3]),
      ]);
      final Directory dest = Directory(p.join(tempDir.path, 'out'))..createSync();
      final UnpackResult res = await unpackPackage(pkg, dest, folderName: 'dup');
      expect(res.fileCount, 3);
      expect(res.files.map((f) => f.relativePath.toLowerCase()).toSet().length, 3);
      expect(File(p.join(res.outputDir, 'Hero.mp4')).readAsBytesSync(), <int>[1, 1, 1]);
      expect(File(p.join(res.outputDir, 'hero (2).mp4')).readAsBytesSync(), <int>[2, 2]);
      expect(File(p.join(res.outputDir, 'hero (3).mp4')).readAsBytesSync(), <int>[3]);
    });

    test('路径穿越被清洗：输出全部落在本次目录内', () async {
      final File pkg = await writePackage('evil.mpkg', <(String, List<int>)>[
        ('../../evil.txt', <int>[9, 9]),
        ('ok/../../x.txt', <int>[7]),
        ('normal.txt', <int>[1]),
      ]);
      final Directory dest = Directory(p.join(tempDir.path, 'out'))..createSync();
      final UnpackResult res = await unpackPackage(pkg, dest, folderName: 'evil');
      expect(res.fileCount, 3);
      expect(res.files.map((f) => f.relativePath).toSet(), <String>{'evil.txt', 'ok/x.txt', 'normal.txt'});
      expect(File(p.join(tempDir.path, 'evil.txt')).existsSync(), isFalse);
      expect(File(p.join(tempDir.path, 'x.txt')).existsSync(), isFalse);
      for (final f in res.files) {
        expect(File(p.joinAll(<String>[res.outputDir, ...f.relativePath.split('/')])).existsSync(), isTrue);
      }
    });

    test('损坏封包报错，不产生输出目录', () async {
      final File bogus = File('${tempDir.path}/bad.mpkg');
      await bogus.writeAsBytes(List<int>.filled(100, 0x41));
      final Directory dest = Directory(p.join(tempDir.path, 'out'))..createSync();
      await expectLater(unpackPackage(bogus, dest), throwsA(isA<MpkgException>()));
      expect(dest.listSync(), isEmpty);
    });
  });

  group('UnpackStore', () {
    test('持久化 / 标记已解包 / 清空记录不动已解出的文件', () async {
      final Directory dir = Directory(p.join(tempDir.path, 'support'));
      final UnpackStore store = UnpackStore(dir);
      await store.load();
      const UnpackRecord rec = UnpackRecord(
        id: 'a1', mpkgPath: r'D:\pkg\demo.mpkg', title: '夜景',
        sizeBytes: 1000, modifiedMs: 1, entryCount: 3, totalBytes: 300, addedAtMs: 10,
      );
      await store.upsert(rec);
      final String outDir = p.join(tempDir.path, 'out', '夜景');
      final File outFile = File(p.join(outDir, 'wallpaper.mp4'));
      outFile.parent.createSync(recursive: true);
      outFile.writeAsBytesSync(<int>[1, 2, 3]);
      await store.markUnpacked('a1', outDir);

      final UnpackStore store2 = UnpackStore(dir);
      await store2.load();
      expect(store2.entries.single.hasOutput, isTrue);
      expect(store2.entries.single.outputFolderName, '夜景');
      expect(store2.entries.single.lastOutputDir, outDir);

      await store2.clear();
      final UnpackStore store3 = UnpackStore(dir);
      await store3.load();
      expect(store3.entries, isEmpty);
      expect(outFile.existsSync(), isTrue, reason: '清空记录不能删除已解包的文件');
    });
  });
}

bool programPathUnder(String dir, String rel) => File(p.join(dir, rel)).existsSync();
