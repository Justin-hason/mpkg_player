import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/library/library_entry.dart';
import '../../core/library/library_store.dart';
import '../../core/settings/app_settings.dart';
import '../../core/util/resolution.dart';
import '../../core/util/time_format.dart';
import 'player_engine.dart';

/// 播放页：视频 + 可拖动时间轴 + 倍速 + A-B 循环 + 逐帧 + 音量。
class PlayerPage extends StatefulWidget {
  const PlayerPage({
    super.key,
    required this.entry,
    required this.store,
    required this.settings,
  });

  final LibraryEntry entry;
  final LibraryStore store;
  final AppSettings settings;

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final PlayerEngine _engine;
  final FocusNode _focusNode = FocusNode(debugLabel: 'player');
  Timer? _hideTimer;
  Timer? _progressTimer;
  bool _controlsVisible = true;
  double? _dragMs;
  int _lastSavedMs = -1;
  final ValueNotifier<int> _outputHeight = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _engine = PlayerEngine(
      hardwareDecoding: widget.settings.hardwareDecoding,
      outputHeight: widget.settings.outputHeight,
    );
    _outputHeight.value = normalizeOutputHeight(widget.settings.outputHeight);
    _boot();
    // 每 5 秒落一次进度，进程被杀也不会丢太多。
    _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _saveProgress();
    });
    _scheduleHide();
  }

  Future<void> _boot() async {
    final int resumeMs = widget.entry.lastPositionMs;
    await _engine.open(
      widget.entry.videoPath,
      startAt: Duration(milliseconds: resumeMs > 3000 ? resumeMs : 0),
      initialRate: widget.settings.rate,
      initialVolume: widget.settings.volume,
    );
    await widget.store.touch(widget.entry.id);
    if (mounted) {
      _saveProgress();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _progressTimer?.cancel();
    _saveProgress();
    _outputHeight.dispose();
    _focusNode.dispose();
    _engine.dispose();
    super.dispose();
  }

  void _saveProgress() {
    final int ms = _engine.position.value.inMilliseconds;
    final int durationMs = _engine.duration.value.inMilliseconds;
    if (ms <= 0 || ms == _lastSavedMs) {
      return;
    }
    _lastSavedMs = ms;
    // 看完的片子下次从头播，不要卡在最后一秒。
    final int stored =
        durationMs > 0 && ms >= durationMs - 3000 ? 0 : ms;
    unawaited(
      widget.store.updateProgress(
        widget.entry.id,
        positionMs: stored,
        durationMs: durationMs > 0 ? durationMs : null,
      ),
    );
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _engine.playing.value) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _showControls() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _scheduleHide();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final LogicalKeyboardKey key = event.logicalKey;
    final bool shift = HardwareKeyboard.instance.isShiftPressed;

    if (key == LogicalKeyboardKey.space) {
      _engine.playOrPause();
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _engine.seekRelative(Duration(seconds: shift ? -30 : -5));
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _engine.seekRelative(Duration(seconds: shift ? 30 : 5));
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.comma) {
      _engine.frameStep(forward: false);
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.period) {
      _engine.frameStep();
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyA) {
      _engine.setLoopStart();
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyB) {
      _engine.setLoopEnd();
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyC) {
      _engine.clearLoop();
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      _engine.toggleMute();
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.bracketLeft) {
      _engine.setVolume((_engine.volume.value - 5).clamp(0, 100));
      _showControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.bracketRight) {
      _engine.setVolume((_engine.volume.value + 5).clamp(0, 100));
      _showControls();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKey,
        child: MouseRegion(
          onHover: (_) => _showControls(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              setState(() => _controlsVisible = !_controlsVisible);
              _scheduleHide();
            },
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Center(
                  child: Video(
                    controller: _engine.controller,
                    controls: NoVideoControls,
                    fit: BoxFit.contain,
                  ),
                ),
                _buildTopBar(context),
                if (_controlsVisible) _buildControls(context),
                _buildBuffering(),
                _buildErrorBanner(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBuffering() {
    return ValueListenableBuilder<bool>(
      valueListenable: _engine.buffering,
      builder: (BuildContext context, bool buffering, _) {
        final bool show = buffering && _engine.duration.value > Duration.zero;
        if (!show) {
          return const SizedBox.shrink();
        }
        return const IgnorePointer(
          child: Center(
            child: SizedBox(
              width: 42,
              height: 42,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
          ),
        );
      },
    );
  }

  Widget _buildErrorBanner() {
    return ValueListenableBuilder<String?>(
      valueListenable: _engine.error,
      builder: (BuildContext context, String? message, _) {
        if (message == null) {
          return const SizedBox.shrink();
        }
        return Align(
          alignment: Alignment.topCenter,
          child: Container(
            margin: const EdgeInsets.only(top: 64),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              message,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: IgnorePointer(
        ignoring: !_controlsVisible,
        child: AnimatedOpacity(
          opacity: _controlsVisible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 16, 24),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xCC000000), Color(0x00000000)],
              ),
            ),
            child: Row(
              children: <Widget>[
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back),
                  color: Colors.white,
                  tooltip: '返回媒体库',
                ),
                Expanded(
                  child: Text(
                    widget.entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                ValueListenableBuilder<Duration>(
                  valueListenable: _engine.duration,
                  builder: (BuildContext context, Duration value, _) {
                    return Text(
                      '${(widget.entry.videoBytes / 1048576).toStringAsFixed(1)} MB · ${formatDuration(value)}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControls(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: IgnorePointer(
        ignoring: !_controlsVisible,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 32, 12, 12),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: <Color>[Color(0xE6000000), Color(0x00000000)],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _buildTimeline(context),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  IconButton(
                    onPressed: () => _engine.frameStep(forward: false),
                    icon: const Icon(Icons.first_page),
                    color: Colors.white,
                    tooltip: '上一帧（,）',
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: _engine.playing,
                    builder: (BuildContext context, bool playing, _) {
                      return IconButton(
                        iconSize: 40,
                        onPressed: () {
                          _engine.playOrPause();
                          _showControls();
                        },
                        icon: Icon(
                          playing
                              ? Icons.pause_circle_filled
                              : Icons.play_circle_filled,
                        ),
                        color: Colors.white,
                        tooltip: '播放/暂停（空格）',
                      );
                    },
                  ),
                  IconButton(
                    onPressed: () => _engine.frameStep(),
                    icon: const Icon(Icons.last_page),
                    color: Colors.white,
                    tooltip: '下一帧（.）',
                  ),
                  const SizedBox(width: 4),
                  _buildVolume(),
                  const Spacer(),
                  _buildLoopChip(),
                  const SizedBox(width: 8),
                  _buildResolutionMenu(),
                  const SizedBox(width: 4),
                  _buildRateMenu(),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildVolume() {
    return ValueListenableBuilder<double>(
      valueListenable: _engine.volume,
      builder: (BuildContext context, double value, _) {
        return Row(
          children: <Widget>[
            ValueListenableBuilder<bool>(
              valueListenable: _engine.muted,
              builder: (BuildContext context, bool muted, _) {
                return IconButton(
                  onPressed: () {
                    _engine.toggleMute();
                    _showControls();
                  },
                  icon: Icon(
                    muted
                        ? Icons.volume_off
                        : (value <= 0 ? Icons.volume_mute : Icons.volume_up),
                  ),
                  color: Colors.white,
                  tooltip: '静音（M）',
                );
              },
            ),
            SizedBox(
              width: 96,
              child: Slider(
                min: 0,
                max: 100,
                value: value.clamp(0, 100),
                onChanged: (double next) {
                  _engine.setVolume(next);
                  _showControls();
                },
                onChangeEnd: (double next) {
                  widget.settings.setVolume(next);
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTimeline(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: _engine.duration,
      builder: (BuildContext context, Duration total, _) {
        return ValueListenableBuilder<Duration>(
          valueListenable: _engine.position,
          builder: (BuildContext context, Duration current, _) {
            final double maxMs = total.inMilliseconds.toDouble().clamp(
              1,
              double.infinity,
            );
            final double currentMs = (_dragMs ?? current.inMilliseconds
                    .toDouble())
                .clamp(0, maxMs);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                  ),
                  child: Slider(
                    min: 0,
                    max: maxMs,
                    value: currentMs,
                    // 拖动只更新 UI，松手才真正 seek：4K 上避免连续解码风暴。
                    onChanged: (double value) {
                      setState(() => _dragMs = value);
                      _showControls();
                    },
                    onChangeEnd: (double value) {
                      _engine.seek(Duration(milliseconds: value.round()));
                      setState(() => _dragMs = null);
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: <Widget>[
                      Text(
                        formatDuration(
                          Duration(milliseconds: currentMs.round()),
                        ),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        formatDuration(total),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildLoopChip() {
    return ValueListenableBuilder<Duration?>(
      valueListenable: _engine.loopStart,
      builder: (BuildContext context, Duration? a, _) {
        return ValueListenableBuilder<Duration?>(
          valueListenable: _engine.loopEnd,
          builder: (BuildContext context, Duration? b, _) {
            final bool active = a != null && b != null;
            return Row(
              children: <Widget>[
                ActionChip(
                  backgroundColor: a == null ? Colors.white12 : Colors.teal,
                  label: Text(
                    a == null ? '设 A' : 'A ${formatDuration(a)}',
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                  ),
                  onPressed: () {
                    _engine.setLoopStart();
                    _showControls();
                  },
                ),
                const SizedBox(width: 6),
                ActionChip(
                  backgroundColor: b == null ? Colors.white12 : Colors.teal,
                  label: Text(
                    b == null ? '设 B' : 'B ${formatDuration(b)}',
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                  ),
                  onPressed: () {
                    _engine.setLoopEnd();
                    _showControls();
                  },
                ),
                if (active) ...<Widget>[
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: _engine.clearLoop,
                    icon: const Icon(Icons.repeat, color: Colors.tealAccent),
                    tooltip: '清除区间（C）',
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildRateMenu() {
    return ValueListenableBuilder<double>(
      valueListenable: _engine.rate,
      builder: (BuildContext context, double value, _) {
        return PopupMenuButton<double>(
          tooltip: '倍速',
          onSelected: (double rate) {
            _engine.setRate(rate);
            widget.settings.setRate(rate);
            _showControls();
          },
          itemBuilder: (BuildContext context) => kRatePresets
              .map(
                (double rate) => PopupMenuItem<double>(
                  value: rate,
                  child: Row(
                    children: <Widget>[
                      if ((rate - value).abs() < 0.001)
                        const Icon(Icons.check, size: 16)
                      else
                        const SizedBox(width: 16),
                      const SizedBox(width: 8),
                      Text('${rate}x'),
                    ],
                  ),
                ),
              )
              .toList(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Text(
              '${value}x',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      },
    );
  }

  /// 输出分辨率菜单：原始 / 1080p / 2K / 4K。
  Widget _buildResolutionMenu() {
    return ValueListenableBuilder<int>(
      valueListenable: _outputHeight,
      builder: (BuildContext context, int value, _) {
        return PopupMenuButton<int>(
          tooltip: '输出分辨率',
          onSelected: (int height) async {
            _outputHeight.value = height;
            await _engine.setOutputHeight(height);
            await widget.settings.setOutputHeight(height);
            _showControls();
          },
          itemBuilder: (BuildContext context) => kOutputHeightPresets
              .map(
                (int height) => PopupMenuItem<int>(
                  value: height,
                  child: Row(
                    children: <Widget>[
                      if (value == height)
                        const Icon(Icons.check, size: 16)
                      else
                        const SizedBox(width: 16),
                      const SizedBox(width: 8),
                      Text(
                        height == 0
                            ? '原始（跟随视频）'
                            : '${outputHeightLabel(height)}（${_presetSizeLabel(height)}）',
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Text(
              outputHeightLabel(value),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        );
      },
    );
  }

  String _presetSizeLabel(int height) {
    final ({int width, int height})? size = outputSizeFor(height);
    return size == null ? '跟随视频' : '${size.width}×${size.height}';
  }
}
