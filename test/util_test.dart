import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mpkg_unpacker/core/common.dart';
import 'package:mpkg_unpacker/core/unpack.dart';

void main() {
  group('formatBytes', () {
    test('B / KB / MB / GB', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(-1), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1536), '1.5 KB');
      expect(formatBytes(3 * 1024 * 1024), '3.0 MB');
      expect(formatBytes(2 * 1024 * 1024 * 1024), '2.00 GB');
    });
  });

  group('sanitizeFolderName', () {
    test('非法字符 / 尾点 / 空白', () {
      expect(sanitizeFolderName('a/b:c*?"<>|'), 'a_b_c______');
      expect(sanitizeFolderName('  name.  '), 'name');
      expect(sanitizeFolderName(''), 'mpkg_unpacked');
      expect(sanitizeFolderName('..'), 'mpkg_unpacked');
    });

    test('Windows 保留名', () {
      expect(sanitizeFolderName('CON'), '_CON');
      expect(sanitizeFolderName('nul.txt'), '_nul.txt');
    });

    test('过长截断到 80 字符以内', () {
      final out = sanitizeFolderName('a' * 200);
      expect(out.length, lessThanOrEqualTo(80));
      expect(out, 'a' * 80);
    });
  });

  group('previewOutputPath', () {
    test('根目录 + 清洗后的标题', () {
      final out = previewOutputPath(r'C:\out', 'a/b:c');
      expect(out, endsWith('a_b_c'));
      expect(out, startsWith(r'C:\out'));
    });
  });

  group('OpenRequestChannel.pathFromArgs', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('mpkg_args_');
    });
    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('只认存在的 .mpkg 文件参数', () async {
      final File pkg = File('${tempDir.path}/demo.mpkg');
      await pkg.writeAsBytes(<int>[1, 2, 3]);
      expect(OpenRequestChannel.pathFromArgs(<String>['--diag=x', pkg.path, 'other.txt']), pkg.path);
      expect(OpenRequestChannel.pathFromArgs(<String>['--flag', 'missing.mpkg']), isNull);
      expect(OpenRequestChannel.pathFromArgs(<String>['not-a-package.bin']), isNull);
      expect(OpenRequestChannel.pathFromArgs(<String>['"${pkg.path}"']), pkg.path);
    });
  });
}
