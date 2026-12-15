import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/common.dart';
import '../core/library.dart';
import '../player/engine.dart';
import 'style.dart';

/// 播放页：视频 + 时间轴 + 倍速 + A-B 循环 + 逐帧 + 音量 + 输出分辨率。
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key, required this.entry, required this.store, required this.settings});
  final LibraryEntry entry;
  final LibraryStore store;
  final AppSettings settings;
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final PlayerEngine _e;
  final FocusNode _focus = FocusNode(debugLabel: 'player');
  final ValueNotifier<int> _outH = ValueNotifier(0);
  Timer? _hideTimer, _saveTimer;
  bool _show = true;
  double? _dragMs;
  int _saved = -1;

  @override
  void initState() {
    super.initState();
    _e = PlayerEngine(hardwareDecoding: widget.settings.hardwareDecoding, outputHeight: widget.settings.outputHeight);
    _outH.value = normalizeOutputHeight(widget.settings.outputHeight);
    _boot();
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _save());
    _scheduleHide();
  }

  Future<void> _boot() async {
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
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: kInkGreen,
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
                  const DecoratedBox(decoration: BoxDecoration(gradient: kDarkBg)),
                  Center(child: Video(controller: _e.controller, controls: NoVideoControls, fit: BoxFit.contain)),
                  _topBar(),
                  if (_show) _bottomControls(),
                  ValueListenableBuilder<bool>(
                    valueListenable: _e.buffering,
                    builder: (_, b, _) => b && _e.duration.value > Duration.zero
                        ? const Center(child: SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3, color: kPink)))
                        : const SizedBox.shrink(),
                  ),
                  ValueListenableBuilder<String?>(
                    valueListenable: _e.error,
                    builder: (_, msg, _) => msg == null
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: Alignment.topCenter,
                            child: Container(
                              margin: const EdgeInsets.only(top: 64),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                              decoration: BoxDecoration(
                                color: kPinkDeep.withValues(alpha: .94),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(msg, style: const TextStyle(color: kInk, fontWeight: FontWeight.w600, fontSize: 13)),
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

  Widget _topBar() => Align(
    alignment: Alignment.topCenter,
    child: IgnorePointer(
      ignoring: !_show,
      child: AnimatedOpacity(
        opacity: _show ? 1 : 0,
        duration: const Duration(milliseconds: 180),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 16, 26),
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xE00F1613), Color(0x000F1613)]),
          ),
          child: SafeArea(
            bottom: false,
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded, size: 21),
                  color: kCream,
                  tooltip: '返回媒体库',
                  style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: .12)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(widget.entry.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kCream, fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -.2)),
                ),
                ValueListenableBuilder<Duration>(
                  valueListenable: _e.duration,
                  builder: (_, d, _) => Text('${(widget.entry.videoBytes / 1048576).toStringAsFixed(1)} MB · ${formatDuration(d)}',
                      style: TextStyle(color: kCream.withValues(alpha: .62), fontSize: 12, fontWeight: FontWeight.w500)),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _bottomControls() => Align(
    alignment: Alignment.bottomCenter,
    child: Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, 12 + MediaQuery.of(context).padding.bottom),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(
          color: kInkGreen.withValues(alpha: .74),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Colors.white.withValues(alpha: .08)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .32), blurRadius: 26, offset: const Offset(0, 10))],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 手机竖屏宽度不够：拆两行，避免横向溢出（桌面/平板维持单行）。
            final compact = constraints.maxWidth < 600;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _timeline(),
                if (compact) ...[
                  Row(children: [_frameBack(), _playButton(), _frameForward(), const Spacer(), _resolutionMenu(), _rateMenu()]),
                  Row(children: [_muteButton(), Expanded(child: _volumeSlider()), _loopChips()]),
                ] else
                  Row(
                    children: [
                      _frameBack(),
                      _playButton(),
                      _frameForward(),
                      const SizedBox(width: 4),
                      _muteButton(),
                      SizedBox(width: 92, child: _volumeSlider()),
                      const Spacer(),
                      _loopChips(),
                      const SizedBox(width: 8),
                      _resolutionMenu(),
                      const SizedBox(width: 4),
                      _rateMenu(),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget _frameBack() => _icon(Icons.first_page_rounded, '上一帧（,）', () => _e.frameStep(forward: false));
  Widget _frameForward() => _icon(Icons.last_page_rounded, '下一帧（.）', () => _e.frameStep());
  Widget _playButton() => ValueListenableBuilder<bool>(
    valueListenable: _e.playing,
    builder: (_, p, _) => GestureDetector(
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
          gradient: kPinkMint,
          boxShadow: [BoxShadow(color: kPink.withValues(alpha: .45), blurRadius: 18, offset: const Offset(0, 6))],
        ),
        child: Icon(p ? Icons.pause_rounded : Icons.play_arrow_rounded, color: kInk, size: 30),
      ),
    ),
  );

  Widget _icon(IconData icon, String tip, VoidCallback onTap) =>
      IconButton(onPressed: onTap, icon: Icon(icon), color: kCream.withValues(alpha: .88), tooltip: tip);

  Widget _muteButton() => ValueListenableBuilder<double>(
    valueListenable: _e.volume,
    builder: (_, v, _) => IconButton(
      onPressed: () {
        _e.toggleMute();
        _showControls();
      },
      icon: Icon(v <= 0 ? Icons.volume_off_rounded : (v < 50 ? Icons.volume_down_rounded : Icons.volume_up_rounded)),
      color: kCream.withValues(alpha: .88),
      tooltip: '静音（M）',
    ),
  );

  Widget _volumeSlider() => ValueListenableBuilder<double>(
    valueListenable: _e.volume,
    builder: (_, v, _) => SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4,
        activeTrackColor: kPink,
        inactiveTrackColor: Colors.white.withValues(alpha: .16),
        thumbColor: kCream,
        overlayColor: kPink.withValues(alpha: .20),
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

  Widget _timeline() => ValueListenableBuilder<Duration>(
    valueListenable: _e.duration,
    builder: (_, total, _) => ValueListenableBuilder<Duration>(
      valueListenable: _e.position,
      builder: (_, cur, _) {
        final maxMs = total.inMilliseconds.toDouble().clamp(1.0, double.maxFinite);
        final curMs = (_dragMs ?? cur.inMilliseconds.toDouble()).clamp(0.0, maxMs);
        final timeStyle = TextStyle(color: kCream.withValues(alpha: .60), fontSize: 12, fontWeight: FontWeight.w500);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                activeTrackColor: kPink,
                inactiveTrackColor: Colors.white.withValues(alpha: .16),
                thumbColor: kCream,
                overlayColor: kPink.withValues(alpha: .20),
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

  Widget _loopChip(String label, bool active, VoidCallback onTap) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
      decoration: BoxDecoration(
        gradient: active ? kPinkMint : null,
        color: active ? null : Colors.white.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: active ? Colors.transparent : Colors.white.withValues(alpha: .10)),
      ),
      child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: active ? kInk : kCream)),
    ),
  );

  Widget _loopChips() => ValueListenableBuilder<Duration?>(
    valueListenable: _e.loopStart,
    builder: (_, a, _) => ValueListenableBuilder<Duration?>(
      valueListenable: _e.loopEnd,
      builder: (_, b, _) => Row(children: [
        _loopChip(a == null ? '设 A' : 'A ${formatDuration(a)}', a != null, () {
          _e.setLoopStart();
          _showControls();
        }),
        const SizedBox(width: 6),
        _loopChip(b == null ? '设 B' : 'B ${formatDuration(b)}', b != null, () {
          _markB();
          _showControls();
        }),
        if (a != null && b != null) ...[
          const SizedBox(width: 4),
          IconButton(onPressed: _e.clearLoop, icon: const Icon(Icons.repeat_rounded, color: kMint, size: 20), tooltip: '清除区间（C）'),
        ],
      ]),
    ),
  );

  Widget _menuPill(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .08), borderRadius: BorderRadius.circular(999), border: Border.all(color: Colors.white.withValues(alpha: .08))),
    child: Text(text, style: const TextStyle(color: kCream, fontSize: 12, fontWeight: FontWeight.w600)),
  );

  Widget _resolutionMenu() => ValueListenableBuilder<int>(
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
      child: _menuPill(outputHeightLabel(value)),
    ),
  );

  Widget _rateMenu() => ValueListenableBuilder<double>(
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
      child: _menuPill('${value}x'),
    ),
  );
}
