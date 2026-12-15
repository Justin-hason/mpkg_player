import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 应用主题规范：日间是宣传片的「粉绿 Apple 风」，夜间是「浅蓝 + 浅粉」的低亮度配色。
/// 日间取色自 promo/stage/full.css；夜间取色自夜间立绘（浅蓝发色 + 浅粉裙饰 + 夜蓝背景）。
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.isNight,
    required this.bg,
    required this.scaffold,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.card,
    required this.cardBorder,
    required this.shadow,
    required this.pink,
    required this.pinkDeep,
    required this.mint,
    required this.gradA,
    required this.gradB,
    required this.gradC,
    required this.softA,
    required this.softB,
    required this.pillBg,
    required this.pillBorder,
    required this.chipBg,
    required this.barTrack,
    required this.sheet,
    required this.menuBg,
    required this.snackBg,
    required this.playerBg,
    required this.playerBase,
    required this.panel,
    required this.panelBorder,
    required this.onPlayer,
    required this.onPlayerMuted,
  });

  final bool isNight;
  final List<Color> bg;
  final Color scaffold, ink, muted, faint, card, cardBorder, shadow;
  final Color pink, pinkDeep, mint, gradA, gradB, gradC, softA, softB;
  final Color pillBg, pillBorder, chipBg, barTrack, sheet, menuBg, snackBg;
  final List<Color> playerBg;
  final Color playerBase, panel, panelBorder, onPlayer, onPlayerMuted;

  static const AppPalette day = AppPalette(
    isNight: false,
    bg: [Color(0xFFFBF1F0), Color(0xFFF9F2F2), Color(0xFFE9F0EB), Color(0xFFF5E5EA)],
    scaffold: Color(0xFFFBF1F0),
    ink: Color(0xFF2B2124),
    muted: Color(0xFF7A626B),
    faint: Color(0xFF9B7F85),
    card: Color(0xB8FFFFFF),
    cardBorder: Color(0xF2FFFFFF),
    shadow: Color(0x1F5A3844),
    pink: Color(0xFFF29CB4),
    pinkDeep: Color(0xFFE8879F),
    mint: Color(0xFF8FD9BF),
    gradA: Color(0xFFF7C7D4),
    gradB: Color(0xFFF3B0C4),
    gradC: Color(0xFFA8E1CF),
    softA: Color(0xFFF9E5EB),
    softB: Color(0xFFDDF1E9),
    pillBg: Color(0x9EFFFFFF),
    pillBorder: Color(0x1A2B2124),
    chipBg: Color(0x9EFFFFFF),
    barTrack: Color(0x1A2B2124),
    sheet: Color(0xFFFDF7F7),
    menuBg: Color(0xFFFDF7F7),
    snackBg: Color(0xFF18211D),
    playerBg: [Color(0xFF26332D), Color(0xFF18211D), Color(0xFF0F1613)],
    playerBase: Color(0xFF0F1613),
    panel: Color(0xBD0F1613),
    panelBorder: Color(0x14FFFFFF),
    onPlayer: Color(0xFFF9F2F2),
    onPlayerMuted: Color(0x9EF9F2F2),
  );

  static const AppPalette night = AppPalette(
    isNight: true,
    bg: [Color(0xFF151D40), Color(0xFF101736), Color(0xFF121A3C), Color(0xFF0E1532)],
    scaffold: Color(0xFF101736),
    ink: Color(0xFFD6DEFA),
    muted: Color(0xFF95A2CB),
    faint: Color(0xFF6E7BA6),
    card: Color(0xC7182145),
    cardBorder: Color(0x12C7D6FF),
    shadow: Color(0x66000000),
    pink: Color(0xFFE6A3C1),
    pinkDeep: Color(0xFFDD8FB4),
    mint: Color(0xFFA9C4F0),
    gradA: Color(0xFFA8C3EF),
    gradB: Color(0xFFC4B5EC),
    gradC: Color(0xFFE6A7C6),
    softA: Color(0xFF222C5E),
    softB: Color(0xFF33274F),
    pillBg: Color(0x8C1E274F),
    pillBorder: Color(0x1FC7D6FF),
    chipBg: Color(0x8C1E274F),
    barTrack: Color(0x1FC7D6FF),
    sheet: Color(0xFF141B3C),
    menuBg: Color(0xFF161D40),
    snackBg: Color(0xFF1B2450),
    playerBg: [Color(0xFF1A2350), Color(0xFF111838), Color(0xFF070B1D)],
    playerBase: Color(0xFF070B1D),
    panel: Color(0xD10A1029),
    panelBorder: Color(0x1AC7D6FF),
    onPlayer: Color(0xFFDFE6FB),
    onPlayerMuted: Color(0x99DFE6FB),
  );

  static AppPalette of(BuildContext context) => Theme.of(context).extension<AppPalette>() ?? day;

  @override
  AppPalette copyWith() => this;

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) => t < .5 ? this : (other is AppPalette ? other : this);
}

/// 根据调色板生成 Material 主题。
ThemeData buildAppTheme(AppPalette p) {
  final scheme = ColorScheme.fromSeed(seedColor: p.pinkDeep, brightness: p.isNight ? Brightness.dark : Brightness.light).copyWith(
    primary: p.pinkDeep,
    onPrimary: const Color(0xFF1A1228),
    secondary: p.mint,
    onSecondary: const Color(0xFF101A33),
    surface: p.scaffold,
    onSurface: p.ink,
    onSurfaceVariant: p.muted,
    outline: p.faint,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: p.isNight ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: p.scaffold,
    extensions: [p],
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      foregroundColor: p.ink,
      systemOverlayStyle: p.isNight ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      titleTextStyle: TextStyle(color: p.ink, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.6),
    ),
    cardTheme: CardThemeData(
      color: p.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.sheet,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.menuBg,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      textStyle: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w500),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.snackBg,
      contentTextStyle: TextStyle(color: p.isNight ? p.ink : const Color(0xFFF9F2F2), fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: p.pinkDeep,
      inactiveTrackColor: p.barTrack,
      thumbColor: p.pinkDeep,
      overlayColor: p.pink.withValues(alpha: .18),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.pinkDeep : (p.isNight ? p.muted : const Color(0xFFF9F2F2))),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.pink.withValues(alpha: .5) : p.barTrack),
    ),
    dividerTheme: DividerThemeData(color: p.barTrack),
  );
}

List<BoxShadow> softShadow(AppPalette p) => [BoxShadow(color: p.shadow, blurRadius: 28, offset: const Offset(0, 12))];

/// 页面背景渐变（日间粉绿 / 夜间夜蓝）。
LinearGradient pageGradient(AppPalette p) =>
    LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: p.bg, stops: const [0, .34, .72, 1]);

/// 主高亮渐变（进度条 / 播放键 / 激活态）：日间粉→薄荷，夜间浅蓝→浅粉。
LinearGradient accentGradient(AppPalette p) =>
    LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [p.gradA, p.gradB, p.gradC]);

/// 播放页深色径向底。
RadialGradient playerGradient(AppPalette p) => RadialGradient(
  center: const Alignment(-0.35, -0.15),
  radius: 1.5,
  colors: p.playerBg,
  stops: const [0, .55, 1],
);

/// 小图标底 / 次高亮柔和渐变。
LinearGradient softGradient(AppPalette p) => LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [p.softA, p.softB],
);

/// 宣传片里的“小圆点 + 拉开字距的 kicker”。
class Kicker extends StatelessWidget {
  const Kicker(this.text, {super.key, this.color, this.dot});
  final String text;
  final Color? color, dot;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 7, height: 7, decoration: BoxDecoration(color: dot ?? p.pink, shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Text(text, style: TextStyle(color: color ?? p.muted, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 2.2)),
    ]);
  }
}

/// 宣传片里的 pill 标签。
class PillTag extends StatelessWidget {
  const PillTag(this.text, {super.key, this.dot});
  final String text;
  final Color? dot;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      decoration: BoxDecoration(
        color: p.pillBg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.pillBorder),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (dot != null) ...[
          Container(width: 6, height: 6, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 7),
        ],
        Text(text, style: TextStyle(color: p.ink.withValues(alpha: .8), fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: .6)),
      ]),
    );
  }
}

/// 渐变进度条（日间粉→薄荷 / 夜间浅蓝→浅粉）。
class PastelBar extends StatelessWidget {
  const PastelBar({super.key, required this.value, this.height = 4, this.track});
  final double value;
  final double height;
  final Color? track;
  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(children: [
          Positioned.fill(child: ColoredBox(color: track ?? p.barTrack)),
          FractionallySizedBox(
            widthFactor: v,
            child: DecoratedBox(decoration: BoxDecoration(gradient: accentGradient(p))),
          ),
        ]),
      ),
    );
  }
}
