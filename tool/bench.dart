import 'dart:io';
import 'package:mpkg_player/core/cache.dart';

Future<void> main(List<String> args) async {
  final mpkg = File(args[0]);
  final tmp = await Directory.systemTemp.createTemp('mpkg_bench');
  try {
    final cache = MpkgCache(root: Directory('${tmp.path}/cache'));
    final sw = Stopwatch()..start();
    final first = await cache.prepare(mpkg);
    sw.stop();
    final cold = sw.elapsedMilliseconds;
    sw.reset();
    await cache.prepare(mpkg);
    sw.stop();
    final warm = sw.elapsedMilliseconds;
    sw.reset();
    await cache.enforceLimit();
    sw.stop();
    final lru = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print('cold=${cold}ms warm=${warm}ms lru=${lru}ms bytes=${first.videoBytes}');
  } finally {
    await tmp.delete(recursive: true);
  }
}
