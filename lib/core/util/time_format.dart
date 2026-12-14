/// 时间显示相关的纯函数（不依赖 Flutter / 播放内核，方便单测）。
library;

/// 常用倍速档位：0.25x ~ 2x。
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
