/// 输出分辨率档位（纯函数，不依赖 Flutter / 播放内核）。
library;

/// 输出分辨率上限（视频输出纹理高度）：0=跟随视频，1080=1080p，1440=2K，2160=4K。
const List<int> kOutputHeightPresets = <int>[0, 1080, 1440, 2160];

/// 把任意输入归一到受支持的档位（不认识的按「跟随视频」处理）。
int normalizeOutputHeight(int value) {
  for (final int preset in kOutputHeightPresets) {
    if (value == preset) {
      return preset;
    }
  }
  return 0;
}

/// 档位 → 16:9 的 (宽, 高)；0 返回 null 表示跟随视频分辨率。
({int width, int height})? outputSizeFor(int height) {
  switch (height) {
    case 1080:
      return (width: 1920, height: 1080);
    case 1440:
      return (width: 2560, height: 1440);
    case 2160:
      return (width: 3840, height: 2160);
    default:
      return null;
  }
}

/// 档位显示名。
String outputHeightLabel(int height) {
  switch (height) {
    case 1080:
      return '1080p';
    case 1440:
      return '2K';
    case 2160:
      return '4K';
    default:
      return '原始';
  }
}
