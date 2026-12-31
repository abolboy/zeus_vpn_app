// lib/ui/theme.dart — ZEUS VPN LEGENDARY CARTOON CYBER design system + shared widgets
import 'dart:math';
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart' show ValueListenable;

// ───────────── پالت‌های تم (با لمس دکمهٔ گل عوض می‌شوند) ─────────────
// نام‌های kCyan/kGreen/kBlue/kPurple/kSurface/kText/… حالا getter هستند و رنگ تم فعلی را برمی‌گردانند.
// رنگ‌های معنایی (قطع=قرمز، هشدار=زرد، خطا) ثابت‌اند.
class ZeusPalette {
  final String name;
  final Color primary; // رنگ اصلی
  final Color secondary; // رنگ دوم (آپلود/ترافیک)
  final Color deep; // هالهٔ دوم
  final Color text;
  final Color muted;
  final Color surface;
  final Color surface2;
  const ZeusPalette(this.name, this.primary, this.secondary, this.deep, this.text, this.muted, this.surface, this.surface2);
}

// ZEUS TITAN X — APEX ULTIMATE design tokens
// ZEUS VPN — LEGENDARY CARTOON CYBER palette
// Deep black #03060B | Navy #071426 | Cyan #00E5FF | Emerald #00FF9D
// Royal #176BFF | Purple #873BFF | Silver #C8D6E5 | White #F5FAFF
const List<ZeusPalette> kPalettes = [
  // Soft Inflated Cream — PREMIUM (default)
  ZeusPalette(
    'کرم لوکس',
    Color(0xFFD6A344), // champagne gold primary
    Color(0xFF19B96B), // emerald secondary
    Color(0xFFB98532), // metallic gold deep
    Color(0xFF30251D), // espresso text
    Color(0xFF8A735A), // muted sand
    Color(0xFFF5E6D5), // ivory cream surface
    Color(0xFFF8EBDD), // vanilla surface2
  ),
  ZeusPalette(
    'وانیل طلایی',
    Color(0xFFB98532),
    Color(0xFF19B96B),
    Color(0xFFD6A344),
    Color(0xFF30251D),
    Color(0xFF9A8068),
    Color(0xFFF8EBDD),
    Color(0xFFEED9C2),
  ),
  ZeusPalette(
    'ماسه گرم',
    Color(0xFFC49A4A),
    Color(0xFF438BCB),
    Color(0xFFB98532),
    Color(0xFF30251D),
    Color(0xFF8A735A),
    Color(0xFFEED9C2),
    Color(0xFFE5CDB4),
  ),
  ZeusPalette(
    'بادامی',
    Color(0xFFD6A344),
    Color(0xFF19B96B),
    Color(0xFF17243A),
    Color(0xFF30251D),
    Color(0xFF8A735A),
    Color(0xFFF2DDC7),
    Color(0xFFF5E6D5),
  ),
  ZeusPalette('مشکی طلایی', Color(0xFFD6A344), Color(0xFF19B96B), Color(0xFFB98532),
      Color(0xFFF3E9DC), Color(0xFFA89A88), Color(0xFF121214), Color(0xFF1C1C1F)),
];

const List<Color> kThemeSwatches = [
  Color(0xFFD6A344),
  Color(0xFFB98532),
  Color(0xFFC49A4A),
  Color(0xFF19B96B),
];

final ValueNotifier<int> zeusThemeIdx = ValueNotifier<int>(0);

ZeusPalette get zeusPalette => kPalettes[zeusThemeIdx.value.clamp(0, kPalettes.length - 1).toInt()];

Future<void> loadThemeIdx() async {
  try {
    final p = await SharedPreferences.getInstance();
    final v = p.getInt('theme_idx') ?? 0;
    zeusThemeIdx.value = v < 0 ? 0 : (v >= kPalettes.length ? 0 : v);
  } catch (_) {}
}

Future<void> setThemeIdx(int v) async {
  zeusThemeIdx.value = v;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setInt('theme_idx', v);
  } catch (_) {}
}

Color get kCyan => zeusPalette.primary;
Color get kGreen => zeusPalette.primary;
Color get kBlue => zeusPalette.secondary;
Color get kPurple => zeusPalette.deep;
Color get kText => zeusPalette.text;
Color get kMuted => zeusPalette.muted;
Color get kSurface => zeusPalette.surface;
Color get kSurface2 => zeusPalette.surface2;
Color get kBorder => zeusPalette.primary.withValues(alpha: .28);
Color get kGreenDim => zeusPalette.primary.withValues(alpha: .12);
Color get kGraphite => const Color(0xFF151D27);
Color get kGunmetal => const Color(0xFF252F3B);
Color get kNavy => const Color(0xFF091321);

const Color kMagenta = Color(0xFFD95D55); // soft red disconnected
const Color kAmber = Color(0xFFE8A23A); // warm amber
const Color kRed = Color(0xFFD95D55);

LinearGradient get kNeonGradient => LinearGradient(
      colors: [kCyan, Color.lerp(kCyan, Colors.black, .3) ?? kCyan],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

List<BoxShadow> neonGlow(Color c, {double blur = 12, double alpha = .22}) => [
      // Soft inflated: warm ambient + light highlight (no neon)
      BoxShadow(color: const Color(0xFF30251D).withValues(alpha: .10), blurRadius: blur, offset: const Offset(4, 6)),
      BoxShadow(color: zc(0xFFFFFFFF).withValues(alpha: .55), blurRadius: blur * .6, offset: const Offset(-3, -3)),
      BoxShadow(color: c.withValues(alpha: alpha * .35), blurRadius: blur * .8, spreadRadius: 0),
    ];

List<BoxShadow> softInflated({double elev = 8}) => [
      BoxShadow(color: const Color(0xFF30251D).withValues(alpha: .12), blurRadius: elev, offset: Offset(elev * .4, elev * .55)),
      BoxShadow(color: zc(0xFFFFFFFF).withValues(alpha: .70), blurRadius: elev * .85, offset: Offset(-elev * .35, -elev * .4)),
    ];

/// رنگ پینگ: -2 تست‌نشده، -1 timeout
Color pingColor(int ms) {
  if (ms == -2) return kMuted;
  if (ms < 0) return kRed;
  if (ms < 150) return kGreen;
  if (ms < 400) return kAmber;
  return kRed;
}

// ───────────────────────── پس‌زمینهٔ متحرک ─────────────────────────
/// وقتی enabled=false فقط child را برمی‌گرداند (پس‌زمینهٔ واحد در ریشهٔ اپ رندر می‌شود — رفع D1)
class ZeusBackground extends StatefulWidget {
  final Widget child;
  final bool enabled;
  const ZeusBackground({super.key, required this.child, this.enabled = false});
  @override
  State<ZeusBackground> createState() => _ZeusBackgroundState();
}

class _ZeusBackgroundState extends State<ZeusBackground> with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Duration _last = Duration.zero;
  double _speed = 1;
  double _acc = 0;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) {
      zeusFx.addListener(_applyFx);
      _applyFx();
    }
  }

  /// کیفیت ۰ = هیچ Ticker‌ای نیست (صفر مصرف)؛ ۱ و ۲ = یک Ticker با نرخ محدود
  void _applyFx() {
    if (zeusFx.value == 0) {
      _ticker?.stop();
    } else if (_ticker == null) {
      _ticker = createTicker(_tick)..start();
    } else if (!_ticker!.isActive) {
      _last = Duration.zero;
      _acc = 0;
      _ticker!.start();
    }
  }

  /// ساعت سراسری فقط ۲۰ یا ۳۰ بار در ثانیه به‌روز می‌شود (نه ۶۰)؛ همهٔ انیمیشن‌های تزئینی
  /// (پس‌زمینه، رآکتور، گلیچ) از همین یک ساعت می‌خوانند و فقط وقتی تیک بخورد دوباره رسم می‌شوند.
  void _tick(Duration e) {
    final dt = ((e - _last).inMicroseconds / 1e6).clamp(0.0, 0.25).toDouble();
    _last = e;
    final target = zeusActive.value ? 1.9 : 1.0;
    _speed += (target - _speed) * min(1.0, dt * 2.0);
    _acc += dt;
    final interval = zeusFx.value >= 2 ? 1 / 30 : 1 / 20;
    if (_acc < interval) return;
    zeusClock.value += _acc * _speed;
    _acc = 0;
  }

  @override
  void dispose() {
    if (widget.enabled) zeusFx.removeListener(_applyFx);
    _ticker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: kSurface),
        RepaintBoundary(
          child: ValueListenableBuilder<Color>(
            valueListenable: zeusAccent,
            builder: (_, accent, __) => TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: accent),
              duration: const Duration(milliseconds: 700),
              builder: (_, col, __) {
                final a = col ?? accent;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // لایهٔ ثابت (گرادیان + هاله): فقط با تغییر رنگ لهجه دوباره رسم می‌شود
                    RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _BgStaticPainter(a))),
                    // لایهٔ پویا (گرید + بارش): فقط با تیک ساعت
                    RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: _BgPainter(zeusClock, a))),
                  ],
                );
              },
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _BgStaticPainter extends CustomPainter {
  final Color accent;
  const _BgStaticPainter(this.accent);

  void _glow(Canvas c, Offset o, double r, Color col) => c.drawCircle(
        o,
        r,
        Paint()..shader = RadialGradient(colors: [col, Colors.transparent]).createShader(Rect.fromCircle(center: o, radius: r)),
      );

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [kSurface, Color.lerp(kSurface, kCyan, .09) ?? kSurface, kSurface],
        ).createShader(rect),
    );
    _glow(canvas, Offset(s.width * .12, s.height * .10), s.width * .7, accent.withValues(alpha: .20));
    _glow(canvas, Offset(s.width * .92, s.height * .90), s.width * .65, kPurple.withValues(alpha: .18));
  }

  @override
  bool shouldRepaint(_BgStaticPainter o) => o.accent != accent;
}

/// لایهٔ پویا: بدون shader و بدون blur (فقط خط و مستطیل) تا روی گوشی‌های ضعیف هم سبک باشد
class _BgPainter extends CustomPainter {
  final ValueListenable<double> clock;
  final Color accent;
  _BgPainter(this.clock, this.accent) : super(repaint: clock);

  @override
  void paint(Canvas canvas, Size s) {
    // Soft cream: no cyber grid / matrix rain
    final rect = Offset.zero & s;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            kSurface,
            Color.lerp(kSurface, kSurface2, .55) ?? kSurface2,
            kSurface,
          ],
        ).createShader(rect),
    );
    final g = Paint()
      ..shader = RadialGradient(
        colors: [accent.withValues(alpha: .10), Colors.transparent],
      ).createShader(Rect.fromCircle(center: Offset(s.width * .5, s.height * .18), radius: s.width * .55));
    canvas.drawCircle(Offset(s.width * .5, s.height * .18), s.width * .55, g);
  }

  @override
  bool shouldRepaint(_BgPainter o) => o.accent != accent;
}

// ───────────── وضعیت سراسری افکت‌ها ─────────────
/// ساعت سراسری انیمیشن‌های تزئینی (ثانیه)؛ فقط ZeusBackground آن را به‌روز می‌کند
final ValueNotifier<double> zeusClock = ValueNotifier<double>(0);

/// کیفیت افکت‌ها: ۰ خاموش (بدون هیچ انیمیشن)، ۱ متعادل (۲۰fps)، ۲ کامل (۳۰fps)
final ValueNotifier<int> zeusFx = ValueNotifier<int>(1);

Future<void> loadFxLevel() async {
  try {
    final p = await SharedPreferences.getInstance();
    final v = p.getInt('fx_level') ?? 1;
    zeusFx.value = v < 0 ? 0 : (v > 2 ? 2 : v);
  } catch (_) {}
}

Future<void> setFxLevel(int v) async {
  zeusFx.value = v;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setInt('fx_level', v);
  } catch (_) {}
}

/// رنگ لهجهٔ محیط: مجنتا=قطع، زرد=در حال اتصال، سایان=امن، قرمز=خطا
final ValueNotifier<Color> zeusAccent = ValueNotifier<Color>(kMagenta);

/// وقتی تونل سالم است بارش سریع‌تر می‌شود
final ValueNotifier<bool> zeusActive = ValueNotifier<bool>(false);

/// فونت تک‌فاصلهٔ داخل اپ (JetBrains Mono در pubspec ثبت شده)
const String kMono = 'JetBrainsMono';

bool isAscii(String s) => s.isNotEmpty && s.codeUnits.every((u) => u < 128);

// ───────────── پنل گوشه‌بریده (Chamfer) ─────────────
Path chamferPath(Size s, double c) {
  final k = min(c, min(s.width, s.height) / 2);
  return Path()
    ..moveTo(k, 0)
    ..lineTo(s.width, 0)
    ..lineTo(s.width, s.height - k)
    ..lineTo(s.width - k, s.height)
    ..lineTo(0, s.height)
    ..lineTo(0, k)
    ..close();
}

class _ChamferClipper extends CustomClipper<Path> {
  final double cut;
  const _ChamferClipper(this.cut);
  @override
  Path getClip(Size s) => chamferPath(s, cut);
  @override
  bool shouldReclip(_ChamferClipper o) => o.cut != cut;
}

class _CyberBorderPainter extends CustomPainter {
  final Color color;
  final double cut;
  final double width;
  final bool glow;
  final bool brackets;
  const _CyberBorderPainter({required this.color, required this.cut, required this.width, required this.glow, required this.brackets});

  @override
  void paint(Canvas canvas, Size s) {
    final path = chamferPath(s, cut);
    if (glow) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width + 3
          ..color = color.withValues(alpha: .35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = color,
    );
    if (brackets) {
      // براکت‌های HUD روی دو گوشهٔ بدون برش
      final bc = color == kBorder ? kCyan.withValues(alpha: .75) : color.withValues(alpha: .95);
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = bc;
      const l = 12.0;
      canvas.drawLine(Offset(s.width - l, 0), Offset(s.width, 0), p);
      canvas.drawLine(Offset(s.width, 0), Offset(s.width, l), p);
      canvas.drawLine(Offset(0, s.height - l), Offset(0, s.height), p);
      canvas.drawLine(Offset(0, s.height), Offset(l, s.height), p);
    }
  }

  @override
  bool shouldRepaint(_CyberBorderPainter o) =>
      o.color != color || o.cut != cut || o.width != width || o.glow != glow || o.brackets != brackets;
}

/// پایهٔ همهٔ المان‌های «پنل‌مانند» برنامه: گوشه‌های بریده، حاشیهٔ نئونی، بلور اختیاری
class CyberBox extends StatelessWidget {
  final Widget child;
  final Color? _color;
  Color get color => _color ?? kBorder;
  final Color? fill;
  final double cut;
  final double borderWidth;
  final bool glow;
  final bool blur;
  final bool brackets;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  const CyberBox({
    super.key,
    required this.child,
    Color? color,
    this.fill,
    this.cut = 12,
    this.borderWidth = 1,
    this.glow = false,
    this.blur = false,
    this.brackets = false,
    this.onTap,
    this.padding = EdgeInsets.zero,
  }) : _color = color;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(cut.clamp(12.0, 24.0).toDouble());
    Widget body = Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: fill ?? kSurface2,
          borderRadius: radius,
          border: Border.all(color: color.withValues(alpha: .24), width: borderWidth),
          boxShadow: softInflated(elev: glow ? 11 : 7),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          splashColor: color.withValues(alpha: .12),
          highlightColor: color.withValues(alpha: .06),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    if (blur) {
      body = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: body,
        ),
      );
    }
    return body;
  }
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final Color? borderColor;
  final bool glow;
  final bool hud;
  final VoidCallback? onTap;
  final double radius;
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = EdgeInsets.zero,
    this.borderColor,
    this.glow = false,
    this.hud = false,
    this.onTap,
    this.radius = 20,
  });

  @override
  Widget build(BuildContext context) {
    final r = radius.clamp(14.0, 28.0).toDouble();
    final shape = BorderRadius.circular(r);
    final card = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [zc(0xFFFFF7ED), zc(0xFFF1DDC8)],
        ),
        border: Border.all(
          color: (borderColor ?? const Color(0xFFD6A344)).withValues(alpha: .22),
          width: 1,
        ),
        boxShadow: softInflated(elev: glow || hud ? 13 : 9),
      ),
      child: child,
    );
    return Padding(
      padding: margin,
      child: onTap == null
          ? card
          : Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                borderRadius: shape,
                child: card,
              ),
            ),
    );
  }
}

class ZeusHeader extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final Widget? leading;
  final List<Widget>? actions;
  const ZeusHeader({super.key, this.title = '', this.leading, this.actions});

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) => AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        automaticallyImplyLeading: false,
        leading: leading,
        actions: actions,
        title: title.isEmpty ? null : NeonText(title, size: 16),
      );
}

// ───────────────────────── عنوان بخش ─────────────────────────
class SectionLabel extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Color? _color;
  Color get color => _color ?? kText;
  const SectionLabel(this.text, {super.key, this.icon, Color? color}) : _color = color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 17, color: kCyan),
              const SizedBox(width: 8),
            ],
            Text(
              text,
              style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                height: 1,
                color: const Color(0xFFDCC7AF).withValues(alpha: .65),
              ),
            ),
          ],
        ),
      );
}

class NeonText extends StatelessWidget {
  final String text;
  final double size;
  final Color? _color;
  Color get color => _color ?? kText;
  final FontWeight weight;
  const NeonText(this.text, {super.key, this.size = 20, Color? color, this.weight = FontWeight.w900}) : _color = color;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: TextStyle(
          fontSize: size,
          fontWeight: weight,
          letterSpacing: 0,
          color: kText,
        ),
      );
}

class PulseDot extends StatefulWidget {
  final Color color;
  final double size;
  const PulseDot({super.key, required this.color, this.size = 8});
  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Container(
          width: widget.size + 8,
          height: widget.size + 8,
          alignment: Alignment.center,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: widget.color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: widget.color.withValues(alpha: .3 + .5 * _c.value),
                  blurRadius: 4 + 8 * _c.value,
                  spreadRadius: 1 + 2 * _c.value,
                ),
              ],
            ),
          ),
        ),
      );
}

// ───────────────────────── دکمهٔ نئونی ─────────────────────────
class NeonButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? _color;
  Color get color => _color ?? kCyan;
  final VoidCallback? onTap;
  final bool outlined;
  const NeonButton({
    super.key,
    required this.label,
    this.icon,
    Color? color,
    this.onTap,
    this.outlined = false,
  }) : _color = color;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fill = outlined ? zc(0xFFF8EBDD) : const Color(0xFFD6A344);
    final foreground = outlined ? color : const Color(0xFF30251D);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: enabled ? 1 : .48,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 280),
        child: CyberBox(
          color: color.withValues(alpha: .34),
          fill: fill,
          cut: 18,
          glow: false,
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: foreground),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String text;
  final Color? _color;
  Color get color => _color ?? kCyan;
  final bool pulse;
  const StatusBadge(this.text, {super.key, Color? color, this.pulse = false}) : _color = color;

  @override
  Widget build(BuildContext context) => CyberBox(
        color: color.withValues(alpha: .65),
        fill: color.withValues(alpha: .12),
        cut: 5,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pulse) ...[PulseDot(color: color, size: 5), const SizedBox(width: 2)],
            Text(
              text,
              style: TextStyle(
                color: color,
                fontFamily: isAscii(text) ? kMono : null,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
}

// ───────────────────────── جعبهٔ آمار ─────────────────────────
class StatBox extends StatelessWidget {
  final String value;
  final String label;
  final Color? _color;
  Color get color => _color ?? kCyan;
  const StatBox({super.key, required this.value, required this.label, Color? color}) : _color = color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: GlassCard(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Column(
            children: [
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontFamily: kMono,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    shadows: [Shadow(color: color.withValues(alpha: .7), blurRadius: 8)],
                  )),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(color: kMuted, fontSize: 10.5)),
            ],
          ),
        ),
      );
}

// ───────────────────────── تب‌های قرصی ─────────────────────────
class PillTabs extends StatelessWidget {
  final List<String> items;
  final int index;
  final ValueChanged<int> onChanged;
  const PillTabs({super.key, required this.items, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: List.generate(items.length, (i) {
            final selected = i == index;
            return Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => onChanged(i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    decoration: BoxDecoration(
                      color: selected ? const Color(0xFFD6A344) : zc(0xFFF8EBDD),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFD6A344).withValues(alpha: selected ? .65 : .20)),
                      boxShadow: softInflated(elev: selected ? 7 : 5),
                    ),
                    child: Text(
                      items[i],
                      style: TextStyle(
                        color: selected ? const Color(0xFF30251D) : kMuted,
                        fontSize: 12,
                        fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      );
}

class NeonIconBox extends StatelessWidget {
  final IconData icon;
  final Color? _color;
  Color get color => _color ?? kCyan;
  final double size;
  const NeonIconBox(this.icon, {super.key, Color? color, this.size = 40}) : _color = color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [zc(0xFFFFF8EF), zc(0xFFEED8C0)],
            ),
            border: Border.all(color: color.withValues(alpha: .24)),
            boxShadow: softInflated(elev: 7),
          ),
          child: Center(child: Icon(icon, color: color, size: size * .48)),
        ),
      );
}

class ZeusTile extends StatelessWidget {
  final IconData? icon;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? _color;
  Color get color => _color ?? kCyan;
  const ZeusTile({
    super.key,
    required this.title,
    this.icon,
    this.leading,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    Color? color,
  }) : _color = color;

  @override
  Widget build(BuildContext context) => GlassCard(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        onTap: onTap,
        child: GestureDetector(
          onLongPress: onLongPress,
          child: Row(
            children: [
              leading ?? (icon != null ? NeonIconBox(icon!, color: color, size: 36) : const SizedBox.shrink()),
              if (leading != null || icon != null) const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: kMuted, fontSize: 11)),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      );
}

// ───────────────────────── قالب‌بندی حجم/سرعت ─────────────────────────
String fmtSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const u = ['KB', 'MB', 'GB', 'TB'];
  double v = bytes / 1024;
  int i = 0;
  while (v >= 1024 && i < u.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 100 ? 0 : 1)} ${u[i]}';
}

String fmtRate(int bps) => '${fmtSize(bps)}/s';
String fmtMbps(int bps) => '${(bps * 8 / 1e6).toStringAsFixed(2)} Mbps';

const int kDarkThemeIdx = 4;
bool get zeusDark => zeusThemeIdx.value == kDarkThemeIdx;

const Map<int, int> _darkMap = {
  0xFFF8EBDD: 0xFF1C1C1F, 0xFFFBF0E3: 0xFF18181B, 0xFFF5E6D5: 0xFF121214,
  0xFFEFD9C3: 0xFF09090A, 0xFFFFF4E8: 0xFF151518, 0xFFFFF7ED: 0xFF222226,
  0xFFF1DDC8: 0xFF17171A, 0xFFFFF8EF: 0xFF222226, 0xFFEED8C0: 0xFF17171A,
  0xFFFFF0D2: 0xFF2A2415, 0xFFEED9C2: 0xFF141416, 0xFF2A1F16: 0xFFF3E9DC,
  0xFF30251D: 0xFFF3E9DC, 0xFFFFFFFF: 0xFF2A2A2E,
};

/// رنگ تم روشن؛ در تم مشکی معادل تیرهٔ آن
Color zc(int light) => Color(zeusDark ? (_darkMap[light] ?? light) : light);
