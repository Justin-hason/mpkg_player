import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/common.dart';

/// 播放内核（libmpv）：硬解 + 预读缓存 + 逐帧 + A-B 循环 + 输出纹理尺寸控制。
class PlayerEngine {
  PlayerEngine({bool hardwareDecoding = true, int outputHeight = 0})
    : _hwdec = hardwareDecoding,
      _outputHeight = normalizeOutputHeight(outputHeight),
      player = Player(configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn)) {
    controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(enableHardwareAcceleration: hardwareDecoding, hwdec: hardwareDecoding ? 'auto-safe' : 'no'),
    );
    _bind();
  }

  final Player player;
  late final VideoController controller;

  bool _hwdec, _tuned = false, _disposed = false;
  int _outputHeight;
  bool get hardwareDecoding => _hwdec;
  int get outputHeight => _outputHeight;

  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);
  final ValueNotifier<Duration> duration = ValueNotifier(Duration.zero);
  final ValueNotifier<double> rate = ValueNotifier(1.0);
  final ValueNotifier<double> volume = ValueNotifier(100);
  final ValueNotifier<bool> playing = ValueNotifier(false);
  final ValueNotifier<bool> buffering = ValueNotifier(false);
  final ValueNotifier<bool> completed = ValueNotifier(false);
  final ValueNotifier<Duration?> loopStart = ValueNotifier(null);
  final ValueNotifier<Duration?> loopEnd = ValueNotifier(null);
  final ValueNotifier<String?> error = ValueNotifier(null);

  final List<StreamSubscription<dynamic>> _subs = [];
  DateTime _lastLoopSeek = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastDiag = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _sizeTimer;
  double? _beforeMute;

  bool get hasLoop => loopStart.value != null && loopEnd.value != null;

  void _bind() {
    _subs.addAll([
      player.stream.position.listen((v) {
        position.value = v;
        final now = DateTime.now();
        if (now.difference(_lastDiag).inMilliseconds > 400) {
          _lastDiag = now;
          Diag.put('positionMs', v.inMilliseconds);
        }
        _enforceLoop(v);
      }),
      player.stream.duration.listen((v) {
        duration.value = v;
        if (v > Duration.zero) Diag.put('durationMs', v.inMilliseconds);
      }),
      player.stream.playing.listen((v) => playing.value = v),
      player.stream.buffering.listen((v) {
        buffering.value = v;
        Diag.put('buffering', v);
      }),
      player.stream.rate.listen((v) => rate.value = v),
      player.stream.volume.listen((v) => volume.value = v),
      player.stream.error.listen((v) {
        if (v.trim().isEmpty) return;
        error.value = v.trim();
        Diag.append('errors', v.trim());
      }),
      player.stream.completed.listen((v) {
        completed.value = v;
        if (v && !_disposed && hasLoop) unawaited(player.seek(loopStart.value!));
      }),
      player.stream.videoParams.listen((p) {
        final w = p.dw ?? p.w ?? 0, h = p.dh ?? p.h ?? 0;
        if (w <= 0 || h <= 0) return;
        Diag.put('videoParams', {'w': w, 'h': h, 'aspect': p.aspect});
        // media_kit 收到 videoParams 会把纹理改回视频原始尺寸，所以每次都要重新套档位。
        _scheduleSize();
      }),
    ]);
  }

  /// 4K 平滑相关的 mpv 参数；未知属性/构建差异一律忽略。
  Future<void> _tune() async {
    if (_tuned) return;
    _tuned = true;
    Diag.put('outputHeight', _outputHeight);
    final platform = player.platform;
    if (platform is! NativePlayer) return;
    final props = {
      'cache': 'yes', 'cache-secs': '60',
      'demuxer-max-bytes': '268435456', 'demuxer-max-back-bytes': '67108864',
      'demuxer-readahead-secs': '30', 'demuxer-lavf-buffersize': '4194304',
      'hwdec': _hwdec ? 'auto-safe' : 'no', 'vd-lavc-dr': 'yes',
      'hr-seek': 'yes', 'hr-seek-framedrop': 'yes',
      'cache-pause-initial': 'no', 'force-seekable': 'yes',
    };
    for (final e in props.entries) {
      try {
        await platform.setProperty(e.key, e.value);
      } catch (_) {}
    }
    try {
      Diag.put('hwdecCurrent', await platform.getProperty('hwdec-current'));
    } catch (_) {}
  }

  /// 打开视频；[startAt] 距结尾 3 秒内视为看完，从头播。
  Future<void> open(String path, {Duration? startAt, double? initialRate, double? initialVolume}) async {
    error.value = null;
    completed.value = false;
    Diag.put('videoPath', path);
    await _tune();
    await player.open(Media(path), play: true);
    if (initialRate != null && (initialRate - 1).abs() > 0.001) await setRate(initialRate);
    if (initialVolume != null) await setVolume(initialVolume);
    if (startAt != null && startAt > const Duration(seconds: 1)) {
      var total = duration.value;
      if (total <= Duration.zero) {
        total = await player.stream.duration.firstWhere((d) => d > Duration.zero).timeout(const Duration(seconds: 2), onTimeout: () => Duration.zero);
      }
      final resume = total > Duration.zero && startAt >= total - const Duration(seconds: 3) ? Duration.zero : startAt;
      await player.seek(resume);
    }
  }

  Future<void> playOrPause() => player.playOrPause();
  Future<void> play() => player.play();
  Future<void> pause() => player.pause();

  Future<void> seek(Duration target) async {
    final total = duration.value;
    if (total > Duration.zero && target > total) target = total;
    if (target < Duration.zero) target = Duration.zero;
    await player.seek(target);
  }

  Future<void> seekRelative(Duration delta) => seek(position.value + delta);
  Future<void> setRate(double v) => player.setRate(v);

  Future<void> setVolume(double v) async {
    final value = v.clamp(0, 100).toDouble();
    volume.value = value;
    await player.setVolume(value);
  }

  Future<void> toggleMute() async {
    if (volume.value > 0) {
      _beforeMute = volume.value;
      await setVolume(0);
    } else {
      await setVolume(_beforeMute ?? 100);
    }
  }

  /// 硬解开关：更新 mpv 属性（VideoController 的 hwdec 配置需重建控制器才完全生效）。
  Future<void> setHardwareDecoding(bool v) async {
    _hwdec = v;
    _tuned = false;
    await _tune();
  }

  /// 输出分辨率上限：0=跟随视频，1080/1440/2160。
  Future<void> setOutputHeight(int h) async {
    _outputHeight = normalizeOutputHeight(h);
    Diag.put('outputHeight', _outputHeight);
    await _applySize();
  }

  void _scheduleSize() {
    _sizeTimer?.cancel();
    _sizeTimer = Timer(const Duration(milliseconds: 150), _applySize);
  }

  Future<void> _applySize() async {
    if (_disposed) return;
    final size = outputSizeFor(_outputHeight);
    try {
      // media_kit 内部记着上次尺寸，直接设相同尺寸会被短路；先归零再设。
      await controller.setSize();
      if (size != null) {
        await controller.setSize(width: size.width, height: size.height);
        Diag.put('outputSize', {'w': size.width, 'h': size.height});
      } else {
        Diag.remove('outputSize');
      }
    } catch (_) {
      // 纹理尚未就绪：下一次事件会再试。
    }
  }

  /// 逐帧；mpv 命令失败时退回 ±1/30s 的 seek。
  Future<void> frameStep({bool forward = true}) async {
    if (playing.value) await pause();
    try {
      final platform = player.platform;
      if (platform is! NativePlayer) throw UnsupportedError('frame-step 需要原生 mpv');
      await platform.command([forward ? 'frame-step' : 'frame-back-step']);
    } catch (_) {
      await seekRelative(Duration(milliseconds: forward ? 33 : -33));
    }
  }

  void setLoopStart() {
    loopStart.value = position.value;
    final b = loopEnd.value;
    if (b != null && b <= position.value) loopEnd.value = null;
  }

  /// B 点必须晚于 A 点；非法时清除区间并返回 false。
  bool setLoopEnd() {
    final a = loopStart.value, p = position.value;
    if (a != null && p <= a) {
      clearLoop();
      return false;
    }
    loopEnd.value = p;
    return true;
  }

  void clearLoop() {
    loopStart.value = null;
    loopEnd.value = null;
  }

  void _enforceLoop(Duration value) {
    final a = loopStart.value, b = loopEnd.value;
    if (a == null || b == null || _disposed || value < b) return;
    final now = DateTime.now();
    if (now.difference(_lastLoopSeek).inMilliseconds < 120) return;
    _lastLoopSeek = now;
    unawaited(player.seek(a));
  }

  Future<void> dispose() async {
    _disposed = true;
    _sizeTimer?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    for (final n in <ValueNotifier<dynamic>>[position, duration, rate, volume, playing, buffering, completed, loopStart, loopEnd, error]) {
      n.dispose();
    }
    await player.dispose();
  }
}
