import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/util/diag.dart';
import '../../core/util/resolution.dart';

/// 播放内核封装：把 media_kit(libmpv) 的能力收敛成播放器需要的几个动作。
///
/// 关键点：
/// * `hwdec=auto-safe` 走硬解（Windows → d3d11va，Android → mediacodec）；
/// * 逐帧用 mpv 的 `frame-step` / `frame-back-step`，不触发整段重解码；
/// * A-B 循环在 position 流里判断，命中即 seek 回 A；
/// * 4K 大码率靠 mpv 预读缓存 + 直通渲染，避免解码饥饿造成的卡顿；
/// * 所有状态用 ValueNotifier 暴露，UI 只重绘需要的部分，避免视频层重建掉帧。
class PlayerEngine {
  PlayerEngine({bool hardwareDecoding = true, int outputHeight = 0})
    : _hardwareDecoding = hardwareDecoding,
      _outputHeight = normalizeOutputHeight(outputHeight),
      player = Player(
        configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn),
      ) {
    controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: hardwareDecoding,
        hwdec: hardwareDecoding ? 'auto-safe' : 'no',
        // 输出纹理尺寸不在这里固定：media_kit 收到视频参数后会把纹理改回视频原始尺寸，
        // 所以在 videoParams 事件之后由 _scheduleOutputSize() 统一设置（见下）。
      ),
    );
    _bind();
  }

  final Player player;
  late final VideoController controller;

  bool _hardwareDecoding;
  bool get hardwareDecoding => _hardwareDecoding;

  int _outputHeight;

  /// 当前输出分辨率上限：0=跟随视频，1080/1440/2160。
  int get outputHeight => _outputHeight;

  final ValueNotifier<Duration> position = ValueNotifier<Duration>(
    Duration.zero,
  );
  final ValueNotifier<Duration> duration = ValueNotifier<Duration>(
    Duration.zero,
  );
  final ValueNotifier<bool> playing = ValueNotifier<bool>(false);
  final ValueNotifier<bool> buffering = ValueNotifier<bool>(false);
  final ValueNotifier<bool> completed = ValueNotifier<bool>(false);
  final ValueNotifier<double> rate = ValueNotifier<double>(1.0);
  final ValueNotifier<double> volume = ValueNotifier<double>(100);
  final ValueNotifier<bool> muted = ValueNotifier<bool>(false);
  final ValueNotifier<Duration?> loopStart = ValueNotifier<Duration?>(null);
  final ValueNotifier<Duration?> loopEnd = ValueNotifier<Duration?>(null);
  final ValueNotifier<String?> error = ValueNotifier<String?>(null);

  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];
  bool _disposed = false;
  DateTime _lastLoopSeek = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastDiagWrite = DateTime.fromMillisecondsSinceEpoch(0);
  bool _tuned = false;
  Timer? _outputSizeTimer;
  int _lastVideoWidth = 0;
  int _lastVideoHeight = 0;

  bool get hasLoop => loopStart.value != null && loopEnd.value != null;

  void _bind() {
    _subs.add(
      player.stream.position.listen((Duration value) {
        position.value = value;
        final DateTime now = DateTime.now();
        if (now.difference(_lastDiagWrite).inMilliseconds > 400) {
          _lastDiagWrite = now;
          Diag.put('positionMs', value.inMilliseconds);
        }
        _enforceLoop(value);
      }),
    );
    _subs.add(
      player.stream.duration.listen((Duration value) {
        duration.value = value;
        if (value > Duration.zero) {
          Diag.put('durationMs', value.inMilliseconds);
        }
      }),
    );
    _subs.add(
      player.stream.playing.listen((bool value) {
        playing.value = value;
      }),
    );
    _subs.add(
      player.stream.buffering.listen((bool value) {
        buffering.value = value;
        Diag.put('buffering', value);
      }),
    );
    _subs.add(
      player.stream.videoParams.listen((VideoParams params) {
        final int w = params.dw ?? params.w ?? 0;
        final int h = params.dh ?? params.h ?? 0;
        if (w > 0 && h > 0) {
          Diag.put('videoParams', <String, Object?>{
            'w': w,
            'h': h,
            'aspect': params.aspect,
          });
          if (w != _lastVideoWidth || h != _lastVideoHeight) {
            _lastVideoWidth = w;
            _lastVideoHeight = h;
          }
          // media_kit 每次收到 videoParams 都会把纹理改回视频原始尺寸，
          // 所以每次事件后都要重新套一次我们的档位（哪怕宽高没变）。
          _scheduleOutputSize();
        }
      }),
    );
    _subs.add(
      player.stream.rate.listen((double value) {
        rate.value = value;
      }),
    );
    _subs.add(
      player.stream.volume.listen((double value) {
        volume.value = value;
      }),
    );
    _subs.add(
      player.stream.error.listen((String value) {
        if (value.trim().isNotEmpty) {
          error.value = value.trim();
          Diag.append('errors', value.trim());
        }
      }),
    );
    _subs.add(
      player.stream.completed.listen((bool value) {
        completed.value = value;
        if (!value || _disposed) {
          return;
        }
        final Duration? a = loopStart.value;
        final Duration? b = loopEnd.value;
        if (a != null && b != null) {
          unawaited(player.seek(a));
        }
      }),
    );
  }

  /// 4K 平滑相关的 mpv 参数。
  ///
  /// 这些属性在部分 mpv 构建上不存在，全部吞掉失败：调参失败也要能播。
  Future<void> _tuneMpv() async {
    if (_tuned) {
      return;
    }
    _tuned = true;
    Diag.put('outputHeight', _outputHeight);

    // mpv 属性只存在于原生实现（media_kit 的 NativePlayer）上。
    final PlatformPlayer? platform = player.platform;
    if (platform is! NativePlayer) {
      return;
    }
    final Map<String, String> props = <String, String>{
      // 给解复用器留足预读，避免 4K 高码率时的解码饥饿。
      'cache': 'yes',
      'cache-secs': '60',
      'demuxer-max-bytes': '268435456', // 256 MiB
      'demuxer-max-back-bytes': '67108864', // 64 MiB
      'demuxer-readahead-secs': '30',
      'demuxer-lavf-buffersize': '4194304',
      // 硬解 + 直通渲染：帧不进系统内存，少一次拷贝。
      'hwdec': _hardwareDecoding ? 'auto-safe' : 'no',
      'vd-lavc-dr': 'yes',
      // 时间轴精确定位，拖动后不出现“先旧画面再跳”的错觉。
      'hr-seek': 'yes',
      'hr-seek-framedrop': 'yes',
      // 低延迟起播，首帧更快。
      'cache-pause-initial': 'no',
      'force-seekable': 'yes',
    };
    for (final MapEntry<String, String> entry in props.entries) {
      try {
        await platform.setProperty(entry.key, entry.value);
      } catch (_) {
        // 未知属性/构建差异，忽略。
      }
    }
    // 记录实际生效的硬解模式（诊断用）：d3d11va / mediacodec / no ...
    try {
      final String current = await platform.getProperty('hwdec-current');
      Diag.put('hwdecCurrent', current);
    } catch (_) {
      // 老版本 mpv 可能没有这个属性。
    }
  }

  /// 打开缓存里的视频文件。
  ///
  /// [startAt] 是上次播放位置：距结尾 3 秒内视为"看完了"，从头开始。
  Future<void> open(
    String videoPath, {
    Duration? startAt,
    double? initialRate,
    double? initialVolume,
  }) async {
    error.value = null;
    completed.value = false;
    Diag.put('videoPath', videoPath);
    await _tuneMpv();
    await player.open(Media(videoPath), play: true);
    if (initialRate != null && (initialRate - 1.0).abs() > 0.001) {
      await setRate(initialRate);
    }
    if (initialVolume != null) {
      await setVolume(initialVolume);
    }
    final Duration? start = startAt;
    if (start != null && start > const Duration(seconds: 1)) {
      final Duration total = duration.value;
      final bool finished =
          total > Duration.zero && start >= total - const Duration(seconds: 3);
      if (finished) {
        await player.seek(Duration.zero);
      } else {
        // 大文件首帧偏慢，允许先出画面再定位。
        await player.seek(start);
      }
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

  Future<void> setVolume(double value) async {
    await player.setVolume(value.clamp(0, 100));
    if (value > 0 && muted.value) {
      await player.setVolume(value);
      muted.value = false;
    }
  }

  Future<void> toggleMute() async {
    muted.value = !muted.value;
    await player.setVolume(muted.value ? 0 : volume.value);
  }

  /// 切换硬解需要重建 VideoController，因此这里只记录状态并返回是否需要重启播放。
  Future<void> setHardwareDecoding(bool value) async {
    _hardwareDecoding = value;
    _tuned = false;
    await _tuneMpv();
  }

  /// 切换输出分辨率上限：0=跟随视频，1080=1080p，1440=2K，2160=4K。
  ///
  /// 只改视频输出纹理的大小（media_kit 的 VideoController.setSize），
  /// 解码分辨率不变；弱 GPU/小屏上能显著降低合成开销。
  Future<void> setOutputHeight(int height) async {
    final int normalized = normalizeOutputHeight(height);
    _outputHeight = normalized;
    Diag.put('outputHeight', normalized);
    await _applyOutputSize();
  }

  /// media_kit 在收到 videoParams 后会把输出纹理重置成视频原始尺寸，
  /// 这里稍等一拍再改回用户选的档位（同一次事件里我们的回调比它晚）。
  void _scheduleOutputSize() {
    _outputSizeTimer?.cancel();
    _outputSizeTimer = Timer(const Duration(milliseconds: 150), () {
      _applyOutputSize();
    });
  }

  Future<void> _applyOutputSize() async {
    if (_disposed) {
      return;
    }
    final ({int width, int height})? size = outputSizeFor(_outputHeight);
    try {
      if (size == null) {
        await controller.setSize();
        Diag.remove('outputSize');
        return;
      }
      // media_kit 内部记录着上次设置的尺寸，直接 setSize 相同尺寸会被短路；
      // 先归零（回到视频原始尺寸）再设置目标尺寸，确保它真的生效。
      await controller.setSize();
      await controller.setSize(width: size.width, height: size.height);
      Diag.put('outputSize', <String, int>{
        'w': size.width,
        'h': size.height,
      });
    } catch (_) {
      // 纹理还没创建好时忽略，下一次事件会再试。
    }
  }

  /// 逐帧：mpv 原生命令，精确且不重解码；失败时退回 ±1/30s 的 seek。
  Future<void> frameStep({bool forward = true}) async {
    if (playing.value) {
      await pause();
    }
    try {
      final PlatformPlayer? platform = player.platform;
      if (platform is! NativePlayer) {
        throw UnsupportedError('frame-step 需要原生 mpv');
      }
      await platform.command(<String>[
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
    _outputSizeTimer?.cancel();
    for (final StreamSubscription<dynamic> sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    position.dispose();
    duration.dispose();
    playing.dispose();
    buffering.dispose();
    completed.dispose();
    rate.dispose();
    volume.dispose();
    muted.dispose();
    loopStart.dispose();
    loopEnd.dispose();
    error.dispose();
    await player.dispose();
  }
}
