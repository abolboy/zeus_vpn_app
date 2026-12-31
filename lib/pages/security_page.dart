// lib/pages/security_page.dart — امنیت، پروتکل و مانیتورینگ
import 'dart:math';

import 'package:flutter/material.dart';

import '../core/controller.dart';
import '../core/vpn_engine.dart';
import '../ui/mock.dart';
import '../ui/theme.dart';
import '../ui/transitions.dart';
import 'logs_page.dart';

class SecurityPage extends StatefulWidget {
  final VoidCallback onBack;
  const SecurityPage({super.key, required this.onBack});
  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  final c = ZeusController.I;
  bool _dirty = false;

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (c.connected || c.connecting) _dirty = true;
    });
  }

  void _core(VoidCallback change) {
    change();
    c.savePatt();
    c.refresh();
    _changed();
  }

  bool get _hasWarp => c.warp?.isValid == true;

  Future<void> _engine(VpnEngine e) async {
    final needsWarp = e == VpnEngine.wireguard || e == VpnEngine.hybrid;
    if (e == VpnEngine.hybrid && !_hasWarp) {
      _snack('اول WARP را در تنظیمات ثبت کنید');
      return;
    }
    await c.setEngine(e);
    if (needsWarp) {
      await c.setWarpOn(true);
      await c.setWarpMode(e == VpnEngine.wireguard ? 'only' : 'chain');
    }
    _changed();
  }

  Future<void> _reconnect() async {
    setState(() => _dirty = false);
    await c.disconnect();
    final err = await c.connect();
    if (err != null) _snack(err);
  }

  Widget _switch(IconData i, Color col, String title, String sub, bool value, ValueChanged<bool> onChanged) =>
      SwitchListTile(
        dense: true,
        secondary: Icon(i, color: col),
        title: Text(title, style: TextStyle(color: kText, fontWeight: FontWeight.w800)),
        subtitle: Text(sub, style: TextStyle(color: kMuted, fontSize: 11)),
        value: value,
        activeColor: const Color(0xFF19B96B),
        onChanged: onChanged,
      );

  Widget _stat(IconData i, Color col, String v, String label) => Expanded(
        child: GlassCard(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          child: Column(children: [
            Icon(i, color: col, size: 22),
            FittedBox(child: Text(v, style: TextStyle(color: kText, fontSize: 16, fontWeight: FontWeight.w900))),
            Text(label, style: TextStyle(color: kMuted, fontSize: 11)),
          ]),
        ),
      );

  Widget _legend(Color col, String name) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.circle, size: 9, color: col),
        const SizedBox(width: 4),
        Text(name, style: const TextStyle(color: Colors.white, fontSize: 11)),
        const SizedBox(width: 12),
      ]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final p = c.patt;
          final ping = c.selected?.pingMs ?? -2;
          final peak = max(c.downHistory.fold<int>(0, max), c.upHistory.fold<int>(0, max));
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: mockAppBar('امنیت و پروتکل', 'مانیتورینگ شبکه', onBack: widget.onBack, actions: [
              IconButton(
                tooltip: 'لاگ‌ها',
                icon: const Icon(Icons.article_outlined),
                onPressed: () => Navigator.of(context)
                    .pushZeus(LogsPage(onBack: () => Navigator.of(context).maybePop())),
              ),
            ]),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                if (_dirty && c.connected)
                  GlassCard(
                    margin: const EdgeInsets.only(bottom: 10),
                    onTap: c.busy ? null : _reconnect,
                    child: Text('برای اعمال تغییرات، اتصال مجدد را لمس کنید',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: kText, fontWeight: FontWeight.w800)),
                  ),
                Row(children: [
                  for (final e in VpnEngine.values)
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _engine(e),
                        child: Container(
                          height: 44,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: c.engine == e ? const Color(0xFFD6A344) : const Color(0xFFF8EBDD),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: softInflated(elev: 6),
                          ),
                          child: Text(e.labelFa,
                              style: TextStyle(color: kText, fontSize: 12, fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 6),
                Text(c.engine.hintFa, textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 11)),
                const SizedBox(height: 10),
                GlassCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Material(
                    color: Colors.transparent,
                    child: Column(children: [
                      _switch(Icons.cloud_rounded, Colors.orange, 'WARP',
                          _hasWarp ? 'تونل Cloudflare' : 'ابتدا در تنظیمات ثبت کنید', c.warpOn, (v) async {
                        if (v && !_hasWarp) {
                          _snack('اول WARP را در تنظیمات ثبت کنید');
                          return;
                        }
                        await c.setWarpOn(v);
                        _changed();
                      }),
                      _switch(Icons.dns_rounded, Colors.blue, 'DNS Protection', 'فقط DoH، بدون DNS ساده',
                          p.dnsMode == 'doh', (v) => _core(() => p.dnsMode = v ? 'doh' : 'auto')),
                      _switch(Icons.block_rounded, Colors.red, 'Ad Block', 'مسدودسازی تبلیغات و ردیاب‌ها',
                          p.blockAds, (v) => _core(() => p.blockAds = v)),
                      _switch(Icons.shield_rounded, Colors.teal, 'Block QUIC', 'اجبار به TCP به‌جای UDP 443',
                          p.blockQuic, (v) => _core(() => p.blockQuic = v)),
                      _switch(Icons.lan_rounded, Colors.brown, 'Bypass LAN', 'شبکهٔ محلی مستقیم', p.bypassLan,
                          (v) => _core(() => p.bypassLan = v)),
                      _switch(Icons.flag_rounded, const Color(0xFF19B96B), 'Bypass Iran', 'سایت‌های ایرانی مستقیم',
                          p.bypassIran, (v) => _core(() => p.bypassIran = v)),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFF17181F), borderRadius: BorderRadius.circular(20)),
                  child: Column(children: [
                    Row(children: [
                      _legend(const Color(0xFF29B6F6), 'دانلود'),
                      _legend(const Color(0xFFB45CF0), 'آپلود'),
                      const Spacer(),
                      Text('اوج ${(peak * 8 / 1e6).toStringAsFixed(1)} Mbps',
                          style: const TextStyle(color: Colors.white70, fontSize: 11)),
                    ]),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 130,
                      width: double.infinity,
                      child: CustomPaint(painter: _Chart(List.of(c.downHistory), List.of(c.upHistory), max(1, peak))),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  _stat(Icons.arrow_downward_rounded, Colors.blue, (c.downSpeed * 8 / 1e6).toStringAsFixed(1), 'دانلود'),
                  _stat(Icons.arrow_upward_rounded, Colors.purple, (c.upSpeed * 8 / 1e6).toStringAsFixed(1), 'آپلود'),
                  _stat(Icons.schedule_rounded, const Color(0xFF19B96B), ping >= 0 ? '$ping' : '—', 'پینگ'),
                  _stat(Icons.storage_rounded, Colors.orange, fmtSize(c.downTotal + c.upTotal), 'مصرف'),
                ]),
              ],
            ),
          );
        },
      );
}

class _Chart extends CustomPainter {
  final List<int> down, up;
  final int peak;
  _Chart(this.down, this.up, this.peak);

  @override
  void paint(Canvas canvas, Size s) {
    final grid = Paint()..color = Colors.white12;
    for (var i = 0; i <= 3; i++) {
      final y = s.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(s.width, y), grid);
    }
    void line(List<int> d, Color col) {
      if (d.length < 2) return;
      final path = Path();
      for (var i = 0; i < d.length; i++) {
        final x = s.width * i / (d.length - 1);
        final y = s.height - d[i] / peak * s.height * .9;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      final area = Path.from(path)
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close();
      canvas.drawPath(area, Paint()..color = col.withValues(alpha: .18));
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5
            ..color = col);
    }

    line(down, const Color(0xFF29B6F6));
    line(up, const Color(0xFFB45CF0));
  }

  @override
  bool shouldRepaint(_Chart oldDelegate) => true;
}
