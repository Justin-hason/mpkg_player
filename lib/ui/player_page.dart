import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/common.dart';
import '../core/library.dart';
import '../player/engine.dart';
import 'style.dart';

const _onAccent = Color(0xFF1A1228);

/// 播放页：视频 + 时间轴 + 倍速 + A-B 循环 + 逐帧 + 音量 + 输出分辨率。
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.entry, required this.store, required this.settings});
  final LibraryEntry entry;
  final LibraryStore store;
  final AppSettings settings;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> with WidgetsBindingObserver {
  late final PlayerEngine _e;
  final FocusNode _focus = FocusNode(debugLabel: 'player');
  final ValueNotifier<int> _outH = ValueNotifier(0);
  Timer? _hideTimer, _saveTimer;
  bool _show = true;
  double? _dragMs;
  int _saved = -1;
  bool _pausedByLifecycle = false;

  @override
  void initState() {
    super.initState();
    _e = PlayerEngine(hardwareDecoding: widget.settings.hardwareDecoding, outputHeight: widget.settings.outputHeight);
    _outH.value = normalizeOutputHeight(widget.settings.outputHeight);
    WidgetsBinding.instance.addObserver(this);
    _boot();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _save());
    _scheduleHide();
  }

  Future<void> _boot() async {
    try {
      final ms = widget.entry.lastPositionMs;
      await _e.open(
        widget.entry.videoPath,
        startAt: ms > 3000 ? Duration(milliseconds: ms) : null,
        initialRate: widget.settings.rate,
        initialVolume: widget.settings.volume,
      );
      if (!mounted) return;
      _save();
      await widget.store.touch(widget.entry.id);
    } catch (e) {
      // 文件损坏 / 编码不支持 / 权限问题：给出明确提示，而不是静默黑屏。
      if (mounted) {
        _e.error.value = '打开失败：${e.toString().replaceFirst(RegExp(r'^(MpkgException|Exception): '), '')}';
      }
      debugPrint('[mpkg] open failed: $e');
    }
  }

  /// 切到后台自动暂停（避免锁屏后还在放声音/耗电），回到前台再继续。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (_e.playing.value && !_pausedByLifecycle) {
        _pausedByLifecycle = true;
        _e.pause();
        _save();
      }
    } else if (state == AppLifecycleState.resumed && _pausedByLifecycle) {
      _pausedByLifecycle = false;
      _e.play();
    }
  }

  void _save() {
    final ms = _e.position.value.inMilliseconds, total = _e.duration.value.inMilliseconds;
    if (ms <= 0 || ms == _saved) return;
    _saved = ms;
    // 看完的片子下次从头播。
    final stored = total > 0 && ms >= total - 3000 ? 0 : ms;
    unawaited(widget.store.updateProgress(widget.entry.id, positionMs: stored, durationMs: total > 0 ? total : null));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _save();
    _outH.dispose();
    _focus.dispose();
    _e.dispose();
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _e.playing.value) setState(() => _show = false);
    });
  }

  void _showControls() {
    if (!_show) setState(() => _show = true);
    _scheduleHide();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final k = event.logicalKey, shift = HardwareKeyboard.instance.isShiftPressed;
    if (k == LogicalKeyboardKey.space) {
      _e.playOrPause();
    } else if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      final s = (shift ? 30 : 5) * (k == LogicalKeyboardKey.arrowRight ? 1 : -1);
      _e.seekRelative(Duration(seconds: s));
    } else if (k == LogicalKeyboardKey.comma) {
      _e.frameStep(forward: false);
    } else if (k == LogicalKeyboardKey.period) {
      _e.frameStep();
    } else if (k == LogicalKeyboardKey.keyA) {
      _e.setLoopStart();
    } else if (k == LogicalKeyboardKey.keyB) {
      _markB();
    } else if (k == LogicalKeyboardKey.keyC) {
      _e.clearLoop();
    } else if (k == LogicalKeyboardKey.keyM) {
      _e.toggleMute();
    } else if (k == LogicalKeyboardKey.bracketLeft || k == LogicalKeyboardKey.bracketRight) {
      _e.setVolume(_e.volume.value + (k == LogicalKeyboardKey.bracketRight ? 5 : -5));
    } else {
      return KeyEventResult.ignored;
    }
    _showControls();
    return KeyEventResult.handled;
  }

  void _markB() {
    if (!_e.setLoopEnd()) {
      ScaffoldMessenger.of(context)..clearSnackBars()..showSnackBar(const SnackBar(content: Text('B 点必须在 A 点之后，已清除区间')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: p.playerBase,
        body: Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: MouseRegion(
            onHover: (_) => _showControls(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() => _show = !_show);
                _scheduleHide();
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(decoration: BoxDecoration(gradient: playerGradient(p))),
                  Center(child: Video(controller: _e.controller, controls: NoVideoControls, fit: BoxFit.contain)),
                  _topBar(p),
                  if (_show) _bottomControls(p),
                  ValueListenableBuilder<bool>(
                    valueListenable: _e.buffering,
                    builder: (_, b, _) => b && _e.duration.value > Duration.zero
                        ? Center(child: SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3, color: p.pink)))
                        : const SizedBox.shrink(),
                  ),
                  ValueListenableBuilder<String?>(
                    valueListenable: _e.error,
                    builder: (_, msg, _) => msg == null
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topCenter,
                            child: GestureDetector(
                              onTap: () => _e.error.value = null,
                              child: Container(
                                margin: const EdgeInsets.only(top: 64),
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                                decoration: BoxDecoration(color: p.pinkDeep.withValues(alpha: .94), borderRadius: BorderRadius.circular(999)),
                                child: Text(msg, style: const TextStyle(color: _onAccent, fontWeight: FontWeight.w600, fontSize: 13)),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(AppPalette p) => Align(
    alignment: Alignment.topCenter,
    child: IgnorePointer(
      ignoring: !_show,
      child: AnimatedOpacity(
        opacity: _show ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 16, 26),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [p.playerBase.withValues(alpha: .88), p.playerBase.withValues(alpha: 0)],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded, size: 21),
                  color: p.onPlayer,
                  tooltip: '返回媒体库',
                  style: IconButton.styleFrom(backgroundColor: p.onPlayer.withValues(alpha: .12)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(widget.entry.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.onPlayer, fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -.2)),
                ),
                ValueListenableBuilder<Duration>(
                  valueListenable: _e.duration,
                  builder: (_, d, _) => Text('${(widget.entry.videoBytes / 1048576).toStringAsFixed(1)} MB · ${formatDuration(d)}',
                      style: TextStyle(color: p.onPlayerMuted, fontSize: 12, fontWeight: FontWeight.w500)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _bottomControls(AppPalette p) => Align(
    alignment: Alignment.bottomCenter,
    child: Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.of(context).padding.bottom),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(
          color: p.panel,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: p.panelBorder),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .32), blurRadius: 26, offset: const Offset(0, 10))],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 手机竖屏宽度不够：拆两行，避免横向溢出（桌面/平板维持单行）。
            final compact = constraints.maxWidth < 600;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _timeline(p),
                if (compact) ...[
                  Row(children: [_frameBack(p), _playButton(p), _frameForward(p), const Spacer(), _resolutionMenu(p), _rateMenu(p)]),
                  Row(children: [_muteButton(p), Expanded(child: _volumeSlider(p)), _loopChips(p)]),
                ] else
                  Row(
                    children: [
                      _frameBack(p),
                      _playButton(p),
                      _frameForward(p),
                      const SizedBox(width: 4),
                      _muteButton(p),
                      SizedBox(width: 92, child: _volumeSlider(p)),
                      const Spacer(),
                      _loopChips(p),
                      const SizedBox(width: 8),
                      _resolutionMenu(p),
                      const SizedBox(width: 4),
                      _rateMenu(p),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _frameBack(AppPalette p) => _icon(Icons.first_page_rounded, '上一帧（,）', () => _e.frameStep(forward: false), p);
  Widget _frameForward(AppPalette p) => _icon(Icons.last_page_rounded, '下一帧（.）', () => _e.frameStep(), p);
  Widget _playButton(AppPalette p) => ValueListenableBuilder<bool>(
    valueListenable: _e.playing,
    builder: (_, playing, _) => GestureDetector(
      onTap: () {
        _e.playOrPause();
        _showControls();
      },
      child: Container(
        width: 54,
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: accentGradient(p),
          boxShadow: [BoxShadow(color: p.pink.withValues(alpha: .45), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: _onAccent, size: 30),
      ),
    ),
  );

  Widget _icon(IconData icon, String tip, VoidCallback onTap, AppPalette p) =>
      IconButton(onPressed: onTap, icon: Icon(icon), color: p.onPlayer.withValues(alpha: .88), tooltip: tip);

  Widget _muteButton(AppPalette p) => ValueListenableBuilder<double>(
    valueListenable: _e.volume,
    builder: (_, v, _) => IconButton(
      onPressed: () {
        _e.toggleMute();
        _showControls();
      },
      icon: Icon(v <= 0 ? Icons.volume_off_rounded : (v < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded)),
      color: p.onPlayer.withValues(alpha: .88),
      tooltip: '静音（M）',
    ),
  );

  Widget _volumeSlider(AppPalette p) => ValueListenableBuilder<double>(
    valueListenable: _e.volume,
    builder: (_, v, _) => SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4,
        activeTrackColor: p.pink,
        inactiveTrackColor: p.onPlayer.withValues(alpha: .16),
        thumbColor: p.onPlayer,
        overlayColor: p.pink.withValues(alpha: .20),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      ),
      child: Slider(
        min: 0,
        max: 100,
        value: v.clamp(0, 100),
        onChanged: (x) {
          _e.setVolume(x);
          _showControls();
        },
        onChangeEnd: (x) => widget.settings.setVolume(x),
      ),
    ),
  );

  Widget _timeline(AppPalette p) => ValueListenableBuilder<Duration>(
    valueListenable: _e.duration,
    builder: (_, total, _) => ValueListenableBuilder<Duration>(
      valueListenable: _e.position,
      builder: (_, cur, _) {
        final maxMs = total.inMilliseconds.toDouble().clamp(1.0, double.maxFinite);
        final curMs = (_dragMs ?? cur.inMilliseconds.toDouble()).clamp(0.0, maxMs);
        final timeStyle = TextStyle(color: p.onPlayerMuted, fontSize: 12, fontWeight: FontWeight.w500);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: p.pink,
                inactiveTrackColor: p.onPlayer.withValues(alpha: .16),
                thumbColor: p.onPlayer,
                overlayColor: p.pink.withValues(alpha: .20),
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              ),
              child: Slider(
                min: 0,
                max: maxMs,
                value: curMs,
                // 拖动只更新 UI，松手才 seek：避免 4K 连续解码风暴。
                onChanged: (x) {
                  setState(() => _dragMs = x);
                  _showControls();
                },
                onChangeEnd: (x) {
                  _e.seek(Duration(milliseconds: x.round()));
                  setState(() => _dragMs = null);
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(children: [
                Text(formatDuration(Duration(milliseconds: curMs.round())), style: timeStyle),
                const Spacer(),
                Text(formatDuration(total), style: timeStyle),
              ]),
            ),
          ],
        );
      },
    ),
  );

  Widget _loopChip(AppPalette p, String label, bool active, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
        gradient: active ? accentGradient(p) : null,
        color: active ? null : p.onPlayer.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: active ? Colors.transparent : p.onPlayer.withValues(alpha: .10)),
      ),
      child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: active ? _onAccent : p.onPlayer)),
    ),
  );

  Widget _loopChips(AppPalette p) => ValueListenableBuilder<Duration?>(
    valueListenable: _e.loopStart,
    builder: (_, a, _) => ValueListenableBuilder<Duration?>(
      valueListenable: _e.loopEnd,
      builder: (_, b, _) => Row(children: [
        _loopChip(p, a == null ? '设 A' : 'A ${formatDuration(a)}', a != null, () {
          _e.setLoopStart();
          _showControls();
        }),
        const SizedBox(width: 6),
        _loopChip(p, b == null ? '设 B' : 'B ${formatDuration(b)}', b != null, () {
          _markB();
          _showControls();
        }),
        if (a != null && b != null) ...[
          const SizedBox(width: 4),
          IconButton(onPressed: _e.clearLoop, icon: Icon(Icons.repeat_rounded, color: p.mint, size: 20), tooltip: '清除区间（C）'),
        ],
      ]),
    ),
  );

  Widget _menuPill(AppPalette p, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: p.onPlayer.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: p.onPlayer.withValues(alpha: .08)),
    ),
    child: Text(text, style: TextStyle(color: p.onPlayer, fontSize: 12, fontWeight: FontWeight.w600)),
  );

  Widget _resolutionMenu(AppPalette p) => ValueListenableBuilder<int>(
    valueListenable: _outH,
    builder: (_, value, _) => PopupMenuButton<int>(
      tooltip: '输出分辨率',
      onSelected: (h) async {
        _outH.value = h;
        await _e.setOutputHeight(h);
        await widget.settings.setOutputHeight(h);
        _showControls();
      },
      itemBuilder: (_) => kOutputHeightPresets
          .map((h) => PopupMenuItem<int>(
                value: h,
                child: Row(children: [
                  if (value == h) const Icon(Icons.check, size: 16) else const SizedBox(width: 16),
                  const SizedBox(width: 8),
                  Text(h == 0 ? '原始（跟随视频）' : '${outputHeightLabel(h)}（${outputSizeFor(h)!.width}×${outputSizeFor(h)!.height}）'),
                ]),
              ))
          .toList(),
      child: _menuPill(p, outputHeightLabel(value)),
    ),
  );

  Widget _rateMenu(AppPalette p) => ValueListenableBuilder<double>(
    valueListenable: _e.rate,
    builder: (_, value, _) => PopupMenuButton<double>(
      tooltip: '倍速',
      onSelected: (r) {
        _e.setRate(r);
        widget.settings.setRate(r);
        _showControls();
      },
      itemBuilder: (_) => kRatePresets
          .map((r) => PopupMenuItem<double>(
                value: r,
                child: Row(children: [
                  if ((r - value).abs() < .001) const Icon(Icons.check, size: 16) else const SizedBox(width: 16),
                  const SizedBox(width: 8),
                  Text('${r}x'),
                ]),
              ))
          .toList(),
      child: _menuPill(p, '${value}x'),
    ),
  );
}
