// lib/pages/home_page.dart — خانه: حالت قطع / در حال اتصال / متصل (با تأیید واقعی تونل)
import 'dart:math';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/controller.dart';
import '../core/vpn_engine.dart';
import '../core/version.dart';
import '../ui/cyber.dart';
import '../ui/theme.dart';
import '../ui/zeus_rive_hero.dart';

class HomePage extends StatefulWidget {
  final VoidCallback onGoServers;
  final VoidCallback onGoSettings;
  const HomePage({super.key, required this.onGoServers, required this.onGoSettings});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  final c = ZeusController.I;
  void _snack(String m, {bool err = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m),
      backgroundColor: err ? kRed.withValues(alpha: 0.9) : kSurface2,
    ));
  }

  Future<void> _toggle() async {
    if (!c.connected && !c.connecting && c.selUri == null && !c.warpReady) {
      widget.onGoServers();
      return;
    }
    final err = await c.toggle();
    if (err != null) _snack(err, err: true);
  }

  /// لمس دکمهٔ گل: تم رنگیِ بعدی (سبز ← نعنایی ← کهربایی ← قرمز)
  void _nextTheme() {
    HapticFeedback.selectionClick();
    setThemeIdx((zeusThemeIdx.value + 1) % kPalettes.length);
  }

  /// راهنمای رنگ‌های تم (معنی هر رنگ در وضعیت اتصال)
  void _showPalette() {
    Widget row(Color col, String title, String sub) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(color: col, shape: BoxShape.circle, boxShadow: neonGlow(col, blur: 10, alpha: .7)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(color: col, fontWeight: FontWeight.w800, fontSize: 14)),
                    Text(sub, style: TextStyle(color: kMuted, fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        );
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kSurface2,
      shape: BeveledRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        side: BorderSide(color: kBorder),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionLabel('پالت رنگ تم', icon: Icons.palette_outlined),
              row(kGreen, 'رنگ اصلی تم — امن', 'تونل سالم است و ترافیک رمزگذاری می‌شود'),
              row(kAmber, 'زرد — در حال اتصال', 'منتظر برقراری یا بررسی تونل'),
              row(kMagenta, 'قرمز — قطع / خطا', 'محافظت فعال نیست یا اتصال مشکل دارد'),
              row(kBlue, 'رنگ دوم تم — ترافیک', 'آپلود و آمار لحظه‌ای'),
            ],
          ),
        ),
      ),
    );
  }

  /// دکمهٔ بزرگ «اتصال سریع» با آیکون نئونی هم‌رنگ تم
  Widget _quickButton() {
    final off = c.busy || c.pinging;
    final col = off ? kMuted : kGreen;
    return CyberBox(
      color: col.withValues(alpha: .9),
      fill: col.withValues(alpha: .14),
      cut: 9,
      glow: !off,
      onTap: off ? null : _quickConnect,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(c.pinging ? Icons.network_check : Icons.bolt, color: col, size: 26, shadows: [Shadow(color: col, blurRadius: 12)]),
          const SizedBox(width: 6),
          Text(
            c.pinging ? 'سنجش…' : 'سریع',
            style: TextStyle(color: col, fontSize: 13.5, fontWeight: FontWeight.w800, shadows: [Shadow(color: col.withValues(alpha: .6), blurRadius: 8)]),
          ),
        ],
      ),
    );
  }

  /// اتصال سریع: اگر پینگی گرفته نشده «پینگ همه» می‌زند، سریع‌ترین سرور را انتخاب می‌کند و وصل می‌شود
  Future<void> _quickConnect() async {
    // قبل از نمایش اسنک وضعیت را چک کن؛ quickConnect در حالت busy/pinging بی‌صدا null
    // برمی‌گرداند و قبلاً پیام «در حال یافتن سریع‌ترین سرور...» بی‌نتیجه نمایش داده می‌شد
    if (c.busy || c.pinging) return;
    _snack('در حال یافتن سریع‌ترین سرور…');
    final msg = await c.quickConnect();
    if (msg != null) _snack(msg, err: !msg.startsWith('همین'));
  }

  // ───────── وضعیت واقعی (نه فقط CONNECTED پلاگین) ─────────
  bool get _transition => c.connecting || c.conn == ConnState.disconnecting;

  Color get _stateColor {
    if (c.connected) {
      return switch (c.tunnel) {
        TunnelState.ok => kGreen,
        TunnelState.failed => kRed,
        _ => kAmber,
      };
    }
    return _transition ? kAmber : kMagenta;
  }

  String get _stateText {
    if (c.connected) {
      return switch (c.tunnel) {
        TunnelState.ok => 'اتصال برقرار است',
        TunnelState.failed => 'تونل خراب',
        _ => 'تأیید تونل…',
      };
    }
    if (c.conn == ConnState.disconnecting) return 'قطع می‌شود…';
    return c.connecting ? 'در حال اتصال…' : 'قطع';
  }

  String get _title {
    if (!c.connected) return _transition ? 'در حال اتصال' : '';
    return switch (c.tunnel) {
      TunnelState.ok => 'اتصال برقرار است',
      TunnelState.failed => 'اتصال ناسالم',
      _ => 'بررسی اتصال',
    };
  }

  @override
  Widget build(BuildContext context) {
    // ✅ D1: ورود/خروج ترتیبی (نیمهٔ اول خروج، نیمهٔ دوم ورود) → هیچ overlap بین دو حالت
    const seq = Interval(0.5, 1.0, curve: Curves.easeOutCubic);
    return ListenableBuilder(
      listenable: c,
      builder: (_, __) => ZeusBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: ZeusHeader(
            title: 'ZEUS VPN',
            leading: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: Icon(Icons.bolt_rounded, color: kCyan, size: 26),
            ),
            actions: [
              Center(child: PaletteFlower(onTap: _nextTheme, onLongPress: _showPalette)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: _quickButton(),
              ),
            ],
          ),
          body: AnimatedSwitcher(
            duration: const Duration(milliseconds: 520),
            switchInCurve: seq,
            switchOutCurve: seq,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(begin: const Offset(0, .03), end: Offset.zero).animate(a),
                child: child,
              ),
            ),
            child: c.connected ? _connectedView() : _idleView(),
          ),
        ),
      ),
    );
  }

  // ───────────── حالت قطع / در حال اتصال ─────────────
  
  Widget _engineChip() {
    final e = c.engine;
    final label = switch (e) {
      VpnEngine.xray => 'موتور Xray',
      VpnEngine.hybrid => 'موتور ترکیبی · Xray+WARP',
      VpnEngine.wireguard => 'موتور WARP',
    };
    final icon = switch (e) {
      VpnEngine.xray => Icons.bolt,
      VpnEngine.hybrid => Icons.hub_outlined,
      VpnEngine.wireguard => Icons.cloud_outlined,
    };
    String? warn;
    if (e == VpnEngine.hybrid && !c.warpReady) {
      warn = 'برای ترکیبی باید WARP ثبت شود';
    } else if (e == VpnEngine.wireguard && !c.warpReady) {
      warn = 'WARP هنوز ثبت نشده — برو تنظیمات';
    } else if (e == VpnEngine.hybrid && c.selected == null) {
      warn = 'یک سرور انتخاب کنید';
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: widget.onGoSettings,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: kSurface2,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: warn != null ? kAmber : kBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: warn != null ? kAmber : kGreen),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: kText,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_left, size: 14, color: kMuted),
                ],
              ),
            ),
          ),
        ),
        if (warn != null) ...[
          const SizedBox(height: 6),
          Text(
            warn,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: kAmber, fontWeight: FontWeight.w600),
          ),
        ],
      ],
    );
  }

  Widget _connectedView() {
    final sel = c.selected;
    final col = _stateColor;
    final proto = sel == null ? 'WARP' : sel.subtitle.replaceAll(' • ', ' · ');
    final checking = c.tunnel == TunnelState.checking || c.tunnel == TunnelState.idle;
    return ListView(
      key: const ValueKey('connected'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
      children: [
        const SizedBox(height: 8),
        // دکمهٔ پاور مرکزی
        Center(
          child: _ring(
            child: const SizedBox.shrink(),
          ),
        ),
        const SizedBox(height: 10),
        Center(child: _engineChip()),
        const SizedBox(height: 12),
        // وضعیت + تایمر
        Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: kSurface2,
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(color: const Color(0xFF30251D).withValues(alpha: .08), blurRadius: 10, offset: const Offset(2, 4)),
                BoxShadow(color: Colors.white.withValues(alpha: .6), blurRadius: 8, offset: const Offset(-2, -2)),
              ],
            ),
            child: Column(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _stateText,
                      style: TextStyle(color: kText, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  c.duration,
                  style: TextStyle(
                    color: kText,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        // کارت سرور
        GlassCard(
          onTap: widget.onGoServers,
          child: Row(
            children: [
              Text(sel?.flag ?? '☁', style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sel?.displayName ?? 'Cloudflare WARP',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    Text(proto, style: TextStyle(color: kMuted, fontSize: 12)),
                  ],
                ),
              ),
              Icon(Icons.chevron_left, color: kMuted),
            ],
          ),
        ),
        if (c.tunnel != TunnelState.ok) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: col.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: col.withValues(alpha: .4)),
            ),
            child: Row(
              children: [
                if (checking)
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: kAmber))
                else
                  const Icon(Icons.warning_amber_rounded, color: kRed, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    checking
                        ? 'در حال بررسی عبور ترافیک از تونل…'
                        : 'ترافیک از تونل عبور نمی‌کند.',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        // چهار متریک در یک ردیف (مثل عکس)
        _softMetricRow(),
        const SizedBox(height: 12),
        // وضعیت سیستم
        GlassCard(
          child: Row(
            children: [
              Icon(Icons.verified_user_rounded, color: col, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('وضعیت سیستم', style: TextStyle(color: kMuted, fontSize: 11)),
                    const SizedBox(height: 4),
                    _sysDot('VPN Engine', col),
                    _sysDot('Security', col),
                    _sysDot('Network', col),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _speedPanel(),
        const SizedBox(height: 10),
        Center(
          child: Text(
            'برای قطع اتصال، دکمهٔ پاور را لمس کنید',
            style: TextStyle(color: kMuted, fontSize: 11.5),
          ),
        ),
        _credit(),
      ],
    );
  }

  Widget _sysDot(String label, Color col) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Row(
          children: [
            Text(label, style: TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w600)),
            const Spacer(),
            Container(width: 7, height: 7, decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
          ],
        ),
      );

  Widget _softMetricRow() {
    final sel = c.selected;
    final pingStr = c.pingingUris.contains(sel?.rawUri ?? '')
        ? '…'
        : (sel?.pingText ?? (c.speedTtfbMs >= 0 ? '${c.speedTtfbMs.round()} ms' : '--'));
    final totalBytes = c.downTotal + c.upTotal;
    Widget cell(IconData icon, String value, String label, Color col) => Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 4),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            decoration: BoxDecoration(
              color: kSurface2,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: const Color(0xFF30251D).withValues(alpha: .08), blurRadius: 8, offset: const Offset(2, 3)),
                BoxShadow(color: Colors.white.withValues(alpha: .55), blurRadius: 6, offset: const Offset(-1, -2)),
              ],
            ),
            child: Column(
              children: [
                Icon(icon, size: 18, color: col),
                const SizedBox(height: 6),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: kText, fontWeight: FontWeight.w800, fontSize: 13),
                ),
                Text(label, style: TextStyle(color: kMuted, fontSize: 10)),
              ],
            ),
          ),
        );
    return Row(
      children: [
        cell(Icons.download_rounded, fmtRate(c.downSpeed), 'دانلود', kGreen),
        cell(Icons.upload_rounded, fmtRate(c.upSpeed), 'آپلود', kBlue),
        cell(Icons.speed_rounded, pingStr, 'پینگ', kAmber),
        cell(Icons.data_usage_rounded, fmtSize(totalBytes), 'مصرف', kCyan),
      ],
    );
  }

  // ───────── پنل تست سرعت حرفه‌ای (پینگ → دانلود → آپلود + نمودار زنده + نمره) ─────────
  String _mbpsText(double v) => v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

  String _speedPhaseText() => switch (c.speedPhase) {
        SpeedPhase.ping => 'اندازه‌گیری پینگ سرور تست…',
        SpeedPhase.download => 'دانلود استریمی… ${_mbpsText(c.speedLiveMbps)} Mbps',
        SpeedPhase.upload => 'آپلود… ${_mbpsText(c.speedLiveMbps)} Mbps',
        SpeedPhase.done => 'تست کامل شد',
        SpeedPhase.failed => 'تست ناموفق بود',
        SpeedPhase.idle =>
            c.tunnel == TunnelState.ok ? 'آمادهٔ اندازه‌گیری دانلود و آپلود' : 'برای تست، اتصال باید سالم باشد',
      };

  Color _gradeColor() {
    final v = c.speedDownMbps;
    if (v >= 10) return kGreen;
    if (v >= 4) return kAmber;
    return kRed;
  }

  Widget _speedPanel() {
    final testing = c.testingSpeed;
    final hasResult = c.speedPhase == SpeedPhase.done;
    final ready = c.tunnel == TunnelState.ok;
    return GlassCard(
      hud: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              NeonIconBox(Icons.speed, color: ready ? kGreen : kMuted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('تست سرعت', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    Text(_speedPhaseText(), style: TextStyle(color: kMuted, fontSize: 11)),
                  ],
                ),
              ),
              if (hasResult) ...[
                StatusBadge(c.speedGrade, color: _gradeColor()),
                const SizedBox(width: 8),
              ],
              NeonButton(
                label: testing ? 'لغو' : (hasResult ? 'دوباره' : 'شروع'),
                icon: testing ? Icons.close : Icons.play_arrow,
                color: testing ? kRed : kGreen,
                onTap: ready ? (testing ? c.cancelSpeedTest : c.speedTest) : null,
              ),
            ],
          ),
          if (testing) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: c.speedProgress > 0 ? c.speedProgress : null,
                minHeight: 5,
                backgroundColor: kBorder,
                color: kGreen,
              ),
            ),
          ],
          if (c.speedSamples.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 64,
              child: CustomPaint(
                size: Size.infinite,
                painter: _SpeedGraph(samples: c.speedSamples, live: c.speedLiveMbps),
              ),
            ),
          ],
          if (hasResult) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                _chipResult('پینگ', c.speedTtfbMs >= 0 ? '${c.speedTtfbMs.round()} ms' : '--', kAmber),
                _chipResult('دانلود', '${_mbpsText(c.speedDownMbps)} Mbps', kGreen),
                if (c.speedUpMbps > 0) _chipResult('آپلود', '${_mbpsText(c.speedUpMbps)} Mbps', kBlue),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              c.speedResult,
              textAlign: TextAlign.center,
              style: TextStyle(color: kText, fontFamily: kMono, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ],
          if (c.speedError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(c.speedError, textAlign: TextAlign.center, style: const TextStyle(color: kRed, fontSize: 11)),
            ),
        ],
      ),
    );
  }

  Widget _chipResult(String label, String value, Color col) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: col.withValues(alpha: .08),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: col.withValues(alpha: .35)),
          ),
          child: Column(
            children: [
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: col, fontFamily: kMono, fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(label, style: TextStyle(color: kMuted, fontSize: 10.5)),
            ],
          ),
        ),
      );

  /// TITAN X — چهار کارت آمار واقعی (بدون عدد جعلی)
  Widget _apexMetricGrid() {
    final sel = c.selected;
    final pingStr = c.pingingUris.contains(sel?.rawUri ?? '')
        ? '…'
        : (sel?.pingText ?? (c.speedTtfbMs >= 0 ? '${c.speedTtfbMs.round()} ms' : '--'));
    final pingCol = sel == null ? kMuted : pingColor(sel.pingMs);
    final totalBytes = c.downTotal + c.upTotal;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _apexMetricCard(
                Icons.download_rounded,
                'دانلود',
                fmtRate(c.downSpeed),
                kGreen,
                sub: fmtSize(c.downTotal),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _apexMetricCard(
                Icons.upload_rounded,
                'آپلود',
                fmtRate(c.upSpeed),
                kBlue,
                sub: fmtSize(c.upTotal),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _apexMetricCard(
                Icons.speed_rounded,
                'پینگ',
                pingStr,
                pingCol,
                sub: 'لمس برای سنجش',
                onTap: sel == null
                    ? null
                    : () async {
                        HapticFeedback.selectionClick();
                        await c.pingOne(sel);
                        if (!mounted) return;
                        _snack('پینگ لحظه‌ای: ${sel.pingText}');
                      },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _apexMetricCard(
                Icons.data_usage_rounded,
                'مصرف',
                fmtSize(totalBytes),
                kCyan,
                sub: c.connected ? c.duration : '—',
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _apexMetricCard(
    IconData icon,
    String label,
    String value,
    Color col, {
    String? sub,
    VoidCallback? onTap,
  }) {
    final card = GlassCard(
      hud: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: col),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(color: kMuted, fontSize: 11, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: col,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (sub != null) ...[
              const SizedBox(height: 4),
              Text(sub, style: TextStyle(color: kMuted, fontSize: 10.5)),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return card;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(16), child: card);
  }

  Widget _totalCell(IconData i, String label, int total, int rate, Color col) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(i, size: 16, color: col),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(color: kMuted, fontSize: 12)),
            ]),
            const SizedBox(height: 4),
            Text(fmtSize(total),
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()])),
            Text(fmtMbps(rate), style: TextStyle(color: col, fontSize: 12)),
          ],
        ),
      );

  Widget _kv(String k, String v, IconData i, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(i, size: 12, color: kMuted),
              const SizedBox(width: 4),
              Text(k, style: TextStyle(color: kMuted, fontSize: 11)),
              if (trailing != null) ...[const Spacer(), trailing],
            ]),
            const SizedBox(height: 3),
            Text(v,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ],
        ),
      );


  // ───────────── رینگ نرم طلایی (Soft Inflated Power) ─────────────

  // ───────────── رینگ نرم طلایی ─────────────

  // ───────────── رینگ نرم طلایی ─────────────
  Widget _ring({required Widget child}) {
    final spinning = _transition ||
        c.busy ||
        (c.connected && c.tunnel != TunnelState.ok && c.tunnel != TunnelState.failed);
    final on = c.connected && c.tunnel == TunnelState.ok;
    const gold = Color(0xFFD6A344);
    const goldDeep = Color(0xFFB98532);
    const espresso = Color(0xFF30251D);
    return GestureDetector(
      onTap: c.busy
          ? null
          : () {
              HapticFeedback.mediumImpact();
              _toggle();
            },
      child: SizedBox(
        width: 200,
        height: 200,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 200,
              height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: gold.withValues(alpha: on ? 0.35 : 0.18),
                    blurRadius: 28,
                    spreadRadius: 2,
                  ),
                  BoxShadow(
                    color: espresso.withValues(alpha: 0.12),
                    blurRadius: 16,
                    offset: const Offset(6, 10),
                  ),
                  BoxShadow(
                    color: Colors.white.withValues(alpha: 0.55),
                    blurRadius: 12,
                    offset: const Offset(-4, -6),
                  ),
                ],
              ),
            ),
            Container(
              width: 168,
              height: 168,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: const [
                    Color(0xFFE8C56A),
                    Color(0xFFD6A344),
                    Color(0xFFB98532),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: goldDeep.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
            ),
            Container(
              width: 128,
              height: 128,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: espresso,
                border: Border.all(color: const Color(0xFF4A3A2A), width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Center(
                child: spinning
                    ? const SizedBox(
                        width: 36,
                        height: 36,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: Color(0xFFD6A344),
                        ),
                      )
                    : Icon(
                        Icons.power_settings_new_rounded,
                        size: 52,
                        color: on ? gold : const Color(0xFFE8C56A),
                      ),
              ),
            ),
            IgnorePointer(child: child),
          ],
        ),
      ),
    );
  }
}


// ───────────── Painters ─────────────
/// نمودار زندهٔ تست سرعت (نمونه‌های لحظه‌ای Mbps)
class _SpeedGraph extends CustomPainter {
  final List<double> samples;
  final double live;
  _SpeedGraph({required this.samples, required this.live});

  @override
  void paint(Canvas canvas, Size s) {
    if (samples.isEmpty) return;
    final grid = Paint()
      ..color = kBorder
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final y = s.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(s.width, y), grid);
    }
    final maxV = max(1.0, samples.reduce(max));
    final n = max(1, samples.length - 1);
    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = s.width * i / n;
      final y = s.height - (samples[i] / maxV) * s.height * .88;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = kGreen
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
    final fill = Path.from(path)
      ..lineTo(s.width, s.height)
      ..lineTo(0, s.height)
      ..close();
    canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [kGreen.withValues(alpha: .3), kGreen.withValues(alpha: 0)],
          ).createShader(Offset.zero & s));
    if (live > 0) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${live >= 100 ? live.toStringAsFixed(0) : live.toStringAsFixed(1)} Mbps',
          style: TextStyle(color: kText, fontSize: 10, fontFamily: kMono),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(s.width - tp.width - 2, 0));
    }
  }

  @override
  bool shouldRepaint(_SpeedGraph o) => true;
}

class _SparkPainter extends CustomPainter {
  final List<int> down, up;
  _SparkPainter({required this.down, required this.up});

  @override
  void paint(Canvas canvas, Size s) {
    final grid = Paint()
      ..color = kBorder
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = s.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(s.width, y), grid);
    }
    final maxV = max(1, [...down, ...up].reduce(max));
    void draw(List<int> d, Color col) {
      if (d.length < 2) return;
      final path = Path();
      for (var i = 0; i < d.length; i++) {
        final x = s.width * i / (d.length - 1);
        final y = s.height - (d[i] / maxV) * s.height * 0.9;
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = col
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = Colors.white.withValues(alpha: .8));
      final fill = Path.from(path)
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close();
      canvas.drawPath(
          fill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [col.withValues(alpha: 0.35), col.withValues(alpha: 0)],
            ).createShader(Offset.zero & s));
    }
    draw(up, kBlue);
    draw(down, kGreen);
  }

  @override
  bool shouldRepaint(_SparkPainter o) => true;
}

/// نقشهٔ نقطه‌ای تزئینی با یک مسیر درخشان (رنگ = وضعیت تونل)

String _fmtRate(int bps) {
    if (bps <= 0) return '0';
    if (bps < 1024) return '${bps}B';
    if (bps < 1024 * 1024) return '${(bps / 1024).toStringAsFixed(0)}K';
    return '${(bps / (1024 * 1024)).toStringAsFixed(1)}M';
  }

class _MapPainter extends CustomPainter {
  final ValueListenable<double> anim;
  final Color color;
  _MapPainter(this.anim, this.color) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size s) {
    final rnd = Random(7);
    final dot = Paint()..color = color.withValues(alpha: 0.18);
    for (var i = 0; i < 260; i++) {
      final x = rnd.nextDouble() * s.width;
      final y = rnd.nextDouble() * s.height;
      final nx = x / s.width, ny = y / s.height;
      if ((nx > 0.28 && nx < 0.45 && ny > 0.1 && ny < 0.5) || (nx > 0.33 && nx < 0.4 && ny > 0.55) || ny > 0.92) {
        continue;
      }
      canvas.drawCircle(Offset(x, y), 1.3, dot);
    }
    final a = Offset(s.width * 0.48, s.height * 0.42);
    final b = Offset(s.width * 0.62, s.height * 0.30);
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo((a.dx + b.dx) / 2, a.dy - 40, b.dx, b.dy);
    canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color.withValues(alpha: 0.7)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
    for (final p in [a, b]) {
      canvas.drawCircle(p, 4, Paint()..color = color);
      canvas.drawCircle(
          p,
          4 + 10 * ((anim.value / 3) % 1.0),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = color.withValues(alpha: 1 - ((anim.value / 3) % 1.0)));
    }
  }

  @override
  bool shouldRepaint(_MapPainter o) => o.color != color;
}


class _HudTile extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final String hint;
  final Future<void> Function()? onTap;
  const _HudTile({
    required this.label,
    required this.value,
    required this.color,
    required this.hint,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap == null ? null : () => onTap!(),
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: color.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: kMuted, fontSize: 10, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(hint, style: TextStyle(color: kMuted.withValues(alpha: 0.9), fontSize: 9)),
            ],
          ),
        ),
      ),
    );
  }
}
