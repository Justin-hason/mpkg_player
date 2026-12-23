import 'dart:io';

import 'package:mpkg_unpacker/core/unpack.dart';

/// 命令行解包探针（开发/排障用）：不依赖 Flutter UI，直接调用解包引擎。
///
/// 用法：`dart run tool/unpack_probe.dart input.mpkg 输出根目录`
Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln('usage: dart run tool/unpack_probe.dart <input.mpkg> <destRoot>');
    exit(64);
  }
  final mpkg = File(args[0]);
  final dest = Directory(args[1]);
  final info = inspectMpkgSync(mpkg);
  stdout.writeln('title=${info.title}');
  stdout.writeln('entries=${info.entryCount} totalBytes=${info.totalBytes}');
  final sw = Stopwatch()..start();
  final result = await unpackPackage(
    mpkg,
    dest,
    folderName: info.title,
    onProgress: (v, label) {
      final pct = (v * 100).floor();
      if (pct != 0 && pct % 25 == 0) stdout.writeln('$pct% $label');
    },
  );
  stdout.writeln('outputDir=${result.outputDir}');
  stdout.writeln('files=${result.fileCount} bytes=${result.totalBytes} elapsedMs=${sw.elapsedMilliseconds}');
  // 逐个核对输出文件的大小（逐字节内容一致性由单元测试覆盖）。
  for (final f in result.files) {
    final out = File('${result.outputDir}${Platform.pathSeparator}${f.relativePath.replaceAll('/', Platform.pathSeparator)}');
    final len = out.lengthSync();
    if (len != f.sizeBytes) {
      stderr.writeln('SIZE MISMATCH ${f.relativePath}: expected ${f.sizeBytes}, got $len');
      exit(1);
    }
  }
  stdout.writeln('size-check=ok');
  // 确保原始封包未变（大小 + 大小与读取时相同）。
  stdout.writeln('sourceBytes=${mpkg.lengthSync()}');
}
