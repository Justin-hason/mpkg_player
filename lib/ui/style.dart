import 'package:material_ui/material_ui.dart';

/// 宣传片视觉规范：粉绿 Apple 风（奶油白 → 粉 → 薄荷绿），深色段用墨绿底。
/// 取色自 promo/stage/full.css。
const kInk = Color(0xFF2B2124);
const kInkMuted = Color(0xFF7A626B);
const kInkFaint = Color(0xFF9B7F85);
const kInkGreen = Color(0xFF0F1613);
const kInkGreen2 = Color(0xFF18211D);
const kInkGreen3 = Color(0xFF26332D);
const kPink = Color(0xFFF29CB4);
const kPinkDeep = Color(0xFFE8879F);
const kPinkSoft = Color(0xFFF7C7D4);
const kMint = Color(0xFF8FD9BF);
const kMintSoft = Color(0xFFA8E1CF);
const kCream = Color(0xFFF9F2F2);
const kBlush = Color(0xFFFBF1F0);

/// 浅色场景：122° 奶油白 → 粉 → 薄荷绿。
const kLightBg = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFFBF1F0), Color(0xFFF9F2F2), Color(0xFFE9F0EB), Color(0xFFF5E5EA)],
  stops: [0, .34, .72, 1],
);

/// 深色场景：墨绿径向光。
const kDarkBg = RadialGradient(
  center: Alignment(-0.35, -0.15),
  radius: 1.5,
  colors: [Color(0xFF26332D), Color(0xFF18211D), Color(0xFF0F1613)],
  stops: [0, .55, 1],
);

/// 宣传片高亮条 / 激活态：粉 → 薄荷。
const kPinkMint = LinearGradient(
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
  colors: [Color(0xFFF7C7D4), Color(0xFFF3B0C4), Color(0xFFA8E1CF)],
);

/// 小图标底 / 次高亮：粉绿柔和渐变。
const kPinkMintSoft = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFF9E5EB), Color(0xFFDDF1E9)],
);

/// 卡片柔和投影。
const kSoftShadow = [
  BoxShadow(color: Color(0x1F5A3844), blurRadius: 28, offset: Offset(0, 12)),
];

/// 宣传片里的“小圆点 + 拉开字距的 kicker”。
class Kicker extends StatelessWidget {
  const Kicker(this.text, {super.key, this.color = kInkMuted, this.dot = kPink});
  final String text;
  final Color color, dot;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
    const SizedBox(width: 8),
    Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 2.2)),
  ]);
}

/// 宣传片里的 pill 标签（浅色底、细描边、小彩点）。
class PillTag extends StatelessWidget {
  const PillTag(this.text, {super.key, this.dot});
  final String text;
  final Color? dot;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .62),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: kInk.withValues(alpha: .10)),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      if (dot != null) ...[
        Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
        const SizedBox(width: 7),
      ],
      Text(text, style: const TextStyle(color: Color(0xFF4E3D44), fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: .6)),
    ]),
  );
}

/// 粉 → 薄荷的进度条（替代 Material 单色进度条）。
class PastelBar extends StatelessWidget {
  const PastelBar({super.key, required this.value, this.height = 4, this.track});
  final double value;
  final double height;
  final Color? track;
  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(children: [
          Positioned.fill(child: ColoredBox(color: track ?? kInk.withValues(alpha: .10))),
          FractionallySizedBox(
            widthFactor: v,
            child: Container(
              decoration: const BoxDecoration(gradient: kPinkMint),
            ),
          ),
        ]),
      ),
    );
  }
}
