// lib/pages/home_page.dart — خانه (مطابق طرح کرم‌ـ‌طلایی)
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/controller.dart';
import '../core/version.dart';
import '../core/vpn_engine.dart';
import '../ui/theme.dart';

const _ink = Color(0xFF30251D);
const _gold = Color(0xFFD6A344);
const _ok = Color(0xFF19B96B);

class HomePage extends StatefulWidget {
  final VoidCallback onGoServers;
  final VoidCallback onGoSettings;
  final VoidCallback? onGoLogs;
  const HomePage({super.key, required this.onGoServers, required this.onGoSettings, this.onGoLogs});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final c = ZeusController.I;
  bool _updateHidden = false;

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _toggle() async {
    if (!c.connected && !c.connecting && c.selUri == null && !c.warpReady && c.engine != VpnEngine.wireguard) {
      widget.onGoServers();
      return;
    }
    final err = await c.toggle();
    if (err != null) _snack(err);
  }

  bool _isNewer(String v) {
    List<int> p(String s) {
      final x = s.split('.').map((e) => int.tryParse(e) ?? 0).toList();
      while (x.length < 3) {
        x.add(0);
      }
      return x;
    }

    final a = p(v), b = p(kAppVersion);
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] > b[i];
    }
    return false;
  }

  BoxDecoration _card([double r = 20]) => BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFF4E8), Color(0xFFEFD9C3)],
        ),
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: Colors.white70),
        boxShadow: softInflated(elev: 9),
      );

  Widget _txt(String s, double z, [Color col = _ink, FontWeight w = FontWeight.w700]) => Text(s,
      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: z, color: col, fontWeight: w));

  Widget _square(IconData i, VoidCallback onTap, {bool badge = false}) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 44,
          height: 44,
          decoration: _card(14),
          child: Stack(alignment: Alignment.center, children: [
            Icon(i, color: _ink, size: 24),
            if (badge) const Positioned(top: 7, right: 8, child: Icon(Icons.circle, size: 9, color: _gold)),
          ]),
        ),
      );

  Widget _power(bool up) => SizedBox(
        height: 200,
        child: Stack(alignment: Alignment.center, children: [
          const Positioned.fill(child: CustomPaint(painter: _DotWorld())),
          GestureDetector(
            onTap: _toggle,
            child: Container(
              width: 180,
              height: 180,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFFFFE9A8), Color(0xFFD6A344), Color(0xFF8A5F1C)],
                ),
                boxShadow: [BoxShadow(color: _gold.withValues(alpha: up ? .7 : .35), blurRadius: up ? 36 : 18)],
              ),
              child: Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [Color(0xFF3A2D20), Color(0xFF120E0A)]),
                ),
                child: c.connecting
                    ? const Padding(padding: EdgeInsets.all(42), child: CircularProgressIndicator(color: _gold))
                    : const Icon(Icons.power_settings_new_rounded, size: 78, color: Color(0xFFFFD36A)),
              ),
            ),
          ),
        ]),
      );

  Widget _tile(IconData i, Color col, String value, String unit) => Expanded(
        child: Container(
          height: 92,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          decoration: _card(18),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(i, color: col, size: 26),
            FittedBox(child: _txt(value, 18, _ink, FontWeight.w900)),
            _txt(unit, 11, kMuted),
          ]),
        ),
      );

  Widget _dot(String name, bool on) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          _txt(name, 13),
          const SizedBox(width: 10),
          Icon(Icons.circle, size: 12, color: on ? _ok : kMuted),
        ]),
      );

  Widget _banner(IconData i, String text, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: _card(16),
            child: Row(children: [
              Icon(i, color: _gold),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: _ink))),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final up = c.connected && c.tunnel == TunnelState.ok;
          final warp = c.engine == VpnEngine.wireguard;
          final node = c.selected;
          final ping = node?.pingMs ?? -2;
          final flag = node?.flag ?? '';
          final news = c.announcements;
          final u = c.update;
          final state = up
              ? 'اتصال برقرار است'
              : c.connecting || (c.connected && c.tunnel == TunnelState.checking)
                  ? 'در حال اتصال…'
                  : c.connected
                      ? 'تونل مشکل دارد'
                      : 'برای اتصال لمس کنید';
          return SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              children: [
                Row(textDirection: TextDirection.ltr, children: [
                  _txt('Z', 44, _gold, FontWeight.w900),
                  const SizedBox(width: 10),
                  _txt('ZEUS VPN', 22, _ink, FontWeight.w900),
                  const Spacer(),
                  _square(Icons.notifications_rounded,
                      () => _snack(news.isEmpty ? 'اعلان جدیدی نیست' : news.join('\n')),
                      badge: news.isNotEmpty),
                  const SizedBox(width: 10),
                  _square(Icons.person_rounded, widget.onGoSettings),
                ]),
                if (u != null && !_updateHidden && (u.version.isEmpty || _isNewer(u.version)))
                  _banner(Icons.system_update_alt, 'نسخهٔ جدید آماده است — دانلود', () {
                    setState(() => _updateHidden = true);
                    launchUrl(Uri.parse(u.url), mode: LaunchMode.externalApplication);
                  }),
                if (c.engineNote != null && c.connected) _banner(Icons.info_outline, c.engineNote!, () {}),
                const SizedBox(height: 8),
                _power(up),
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 10),
                    decoration: _card(),
                    child: Column(children: [
                      _txt(state, 17, _ink, FontWeight.w900),
                      Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                        Icon(Icons.circle, size: 12, color: up ? _ok : kMuted),
                        const SizedBox(width: 8),
                        _txt(c.duration, 21, _ink, FontWeight.w900),
                      ]),
                    ]),
                  ),
                ),
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: warp ? widget.onGoSettings : widget.onGoServers,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: _card(),
                    child: Row(textDirection: TextDirection.ltr, children: [
                      SizedBox(
                        width: 48,
                        child: Center(
                          child: !warp && flag.isNotEmpty
                              ? Text(flag, style: const TextStyle(fontSize: 34))
                              : const Icon(Icons.public, size: 40, color: _gold),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          _txt(warp ? 'Cloudflare WARP' : (node?.displayName ?? 'انتخاب سرور'), 15),
                          _txt(warp ? 'MASQUE' : c.engine.short, 12, kMuted),
                        ]),
                      ),
                      const Icon(Icons.chevron_right, color: _ink, size: 30),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                Row(textDirection: TextDirection.ltr, children: [
                  _tile(Icons.arrow_downward_rounded, Colors.blue, (c.downSpeed * 8 / 1e6).toStringAsFixed(1), 'Mbps'),
                  _tile(Icons.arrow_upward_rounded, Colors.red, (c.upSpeed * 8 / 1e6).toStringAsFixed(1), 'Mbps'),
                  _tile(Icons.speed_rounded, Colors.blue, ping >= 0 ? '$ping' : '—', 'ms'),
                  _tile(Icons.storage_rounded, Colors.blue,
                      ((c.downTotal + c.upTotal) / 1073741824).toStringAsFixed(2), 'GB'),
                ]),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: widget.onGoLogs,
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: _card(),
                    child: Column(children: [
                      _txt('وضعیت سیستم', 14, _ink, FontWeight.w900),
                      const SizedBox(height: 8),
                      Row(textDirection: TextDirection.ltr, children: [
                        Icon(Icons.verified_user_rounded, size: 60, color: up ? _ok : kMuted),
                        const Spacer(),
                        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Directionality(textDirection: TextDirection.ltr, child: _dot('VPN Engine', c.connected)),
                          Directionality(textDirection: TextDirection.ltr, child: _dot('Security', up)),
                          Directionality(textDirection: TextDirection.ltr, child: _dot('Network', up)),
                        ]),
                      ]),
                    ]),
                  ),
                ),
              ],
            ),
          );
        },
      );
}

/// نقشهٔ نقطه‌چین تزئینی پشت دکمهٔ اتصال
class _DotWorld extends CustomPainter {
  const _DotWorld();

  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()..color = const Color(0xFFB98532).withValues(alpha: .28);
    // هر قاره یک بیضی: x, y, rx, ry (نسبت به اندازهٔ کادر)
    const lands = [
      [.17, .28, .15, .20], [.28, .70, .07, .24], [.50, .24, .08, .12],
      [.53, .60, .09, .24], [.72, .30, .21, .22], [.85, .75, .09, .11],
    ];
    for (var x = 0.0; x < s.width; x += 6) {
      for (var y = 0.0; y < s.height; y += 6) {
        final inside = lands.any((l) =>
            pow((x / s.width - l[0]) / l[2], 2) + pow((y / s.height - l[1]) / l[3], 2) <= 1);
        if (inside) canvas.drawCircle(Offset(x, y), 1.5, p);
      }
    }
  }

  @override
  bool shouldRepaint(_DotWorld oldDelegate) => false;
}
