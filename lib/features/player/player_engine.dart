import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// 播放内核封装：把 media_kit(libmpv) 的能力收敛成播放器需要的几个动作。
///
/// 关键点：
/// * `hwdec=auto-safe` 走硬解（Windows → d3d11va，Android → mediacodec）；
/// * 逐帧用 mpv 的 `frame-step` / `frame-back-step`，不触发整段重解码；
/// * A-B 循环在 position 流里判断，命中即 seek 回 A；
/// * 所有状态用 ValueNotifier 暴露，UI 只重绘需要的部分，避免视频层重建掉帧。
class PlayerEngine {
  PlayerEngine({bool hardwareDecoding = true})
      : player = Player(
          configuration: const PlayerConfiguration(
            logLevel: MPVLogLevel.warn,
          ),
        ) {
    controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hardwareDecoding,
        hwdec: hardwareDecoding ? 'auto-safe' : 'no',
      ),
    );
    _bind();
  }

  final Player player;
  late final VideoController controller;

  final ValueNotifier<Duration> position = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<Duration> duration = ValueNotifier<Duration>(Duration.zero);
  final ValueNotifier<bool> playing = ValueNotifier<bool>(false);
  final ValueNotifier<bool> buffering = ValueNotifier<bool>(false);
  final ValueNotifier<double> rate = ValueNotifier<double>(1.0);
  final ValueNotifier<Duration?> loopStart = ValueNotifier<Duration?>(null);
  final ValueNotifier<Duration?> loopEnd = ValueNotifier<Duration?>(null);
  final ValueNotifier<String?> error = ValueNotifier<String?>(null);

  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];
  bool _disposed = false;
  DateTime _lastLoopSeek = DateTime.fromMillisecondsSinceEpoch(0);

  bool get hasLoop =>
      loopStart.value != null && loopEnd.value != null;

  void _bind() {
    _subs.add(player.stream.position.listen((Duration value) {
      position.value = value;
      _enforceLoop(value);
    }));
    _subs.add(player.stream.duration.listen((Duration value) {
      duration.value = value;
    }));
    _subs.add(player.stream.playing.listen((bool value) {
      playing.value = value;
    }));
    _subs.add(player.stream.buffering.listen((bool value) {
      buffering.value = value;
    }));
    _subs.add(player.stream.rate.listen((double value) {
      rate.value = value;
    }));
    _subs.add(player.stream.error.listen((String value) {
      if (value.trim().isNotEmpty) {
        error.value = value.trim();
      }
    }));
    _subs.add(player.stream.completed.listen((bool value) {
      if (!value || _disposed) {
        return;
      }
      final Duration? a = loopStart.value;
      final Duration? b = loopEnd.value;
      if (a != null && b != null) {
        unawaited(player.seek(a));
      }
    }));
  }

  /// 打开缓存里的视频文件。
  Future<void> open(
    String videoPath, {
    Duration? startAt,
    double? initialRate,
    double? initialVolume,
  }) async {
    error.value = null;
    await player.open(Media(videoPath), play: true);
    if (initialRate != null) {
      await setRate(initialRate);
    }
    if (initialVolume != null) {
      await player.setVolume(initialVolume);
    }
    // 大文件首帧偏慢，允许先出画面再定位。
    final Duration? start = startAt;
    if (start != null && start > const Duration(seconds: 1)) {
      await player.seek(start);
    }
  }

  Future<void> playOrPause() => player.playOrPause();

  Future<void> play() => player.play();

  Future<void> pause() => player.pause();

  Future<void> seek(Duration target) async {
    final Duration total = duration.value;
    if (total > Duration.zero && target > total) {
      target = total;
    }
    if (target < Duration.zero) {
      target = Duration.zero;
    }
    await player.seek(target);
  }

  Future<void> seekRelative(Duration delta) => seek(position.value + delta);

  Future<void> setRate(double value) async {
    await player.setRate(value);
  }

  Future<void> setVolume(double value) => player.setVolume(value);

  /// 逐帧：mpv 原生命令，精确且不重解码；失败时退回 ±1/30s 的 seek。
  Future<void> frameStep({bool forward = true}) async {
    if (playing.value) {
      await pause();
    }
    try {
      await player.command(<String>[
        forward ? 'frame-step' : 'frame-back-step',
      ]);
    } catch (_) {
      final int deltaMs = forward ? 33 : -33;
      await seekRelative(Duration(milliseconds: deltaMs));
    }
  }

  /// 把当前位置设为 A 点。
  void setLoopStart() {
    loopStart.value = position.value;
    final Duration? b = loopEnd.value;
    if (b != null && b <= position.value) {
      loopEnd.value = null;
    }
  }

  /// 把当前位置设为 B 点（必须晚于 A）。
  void setLoopEnd() {
    final Duration? a = loopStart.value;
    loopEnd.value = position.value;
    if (a != null && position.value <= a) {
      loopStart.value = null;
      loopEnd.value = null;
      error.value = 'B 点必须在 A 点之后，已清除区间';
    }
  }

  void clearLoop() {
    loopStart.value = null;
    loopEnd.value = null;
  }

  void _enforceLoop(Duration value) {
    final Duration? a = loopStart.value;
    final Duration? b = loopEnd.value;
    if (a == null || b == null || _disposed) {
      return;
    }
    if (value < b) {
      return;
    }
    // 防止 seek 期间重复触发。
    final DateTime now = DateTime.now();
    if (now.difference(_lastLoopSeek).inMilliseconds < 120) {
      return;
    }
    _lastLoopSeek = now;
    unawaited(player.seek(a));
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final StreamSubscription<dynamic> sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    position.dispose();
    duration.dispose();
    playing.dispose();
    buffering.dispose();
    rate.dispose();
    loopStart.dispose();
    loopEnd.dispose();
    error.dispose();
    await player.dispose();
  }
}

/// 0.25x ~ 2x 的常用倍速档位。
const List<double> kRatePresets = <double>[
  0.25,
  0.5,
  0.75,
  1.0,
  1.25,
  1.5,
  2.0,
];

/// `mm:ss` / `h:mm:ss` 时间格式化。
String formatDuration(Duration value) {
  final int totalSeconds = value.inSeconds;
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  final String mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
  final String ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mm:$ss';
  }
  return '$mm:$ss';
}
