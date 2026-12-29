// lib/pages/power_page.dart — باتری و هوشمندسازی
import 'package:flutter/material.dart';

import '../core/smart.dart';
import '../ui/theme.dart';

class PowerPage extends StatefulWidget {
  const PowerPage({super.key});
  @override
  State<PowerPage> createState() => _PowerPageState();
}

class _PowerPageState extends State<PowerPage> with WidgetsBindingObserver {
  final g = SmartGuard.I;
  bool _free = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final v = await g.batteryUnrestricted();
    if (mounted) setState(() => _free = v);
  }

  Future<void> _request() async {
    final ok = await g.requestUnrestricted();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('از تنظیمات گوشی ← برنامه‌ها ← ZEUS VPN ← باتری، گزینهٔ «بدون محدودیت» را بزنید')));
    }
  }

  Widget _card(Widget child) => GlassCard(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Material(color: Colors.transparent, child: child),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: kSurface,
        appBar: AppBar(title: const Text('باتری و هوشمندسازی')),
        body: ListenableBuilder(
          listenable: g,
          builder: (_, __) => ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _card(ListTile(
                leading: Icon(_free ? Icons.battery_charging_full_rounded : Icons.battery_alert_rounded,
                    color: _free ? const Color(0xFF19B96B) : kAmber),
                title: const Text('اجرای بدون محدودیت در پس‌زمینه'),
                subtitle: Text(_free ? 'فعال است' : 'برای قطع نشدن VPN لمس کنید'),
                onTap: _free ? null : _request,
              )),
              _card(SwitchListTile(
                title: const Text('حالت کم‌مصرف'),
                subtitle: const Text('اعلان سرعت در پس‌زمینه کمتر به‌روز می‌شود و بررسی اتصال دیرتر انجام می‌شود'),
                value: g.saver,
                onChanged: g.setSaver,
              )),
              _card(SwitchListTile(
                title: const Text('نگهبان هوشمند اتصال'),
                subtitle: Text('اگر تونل از کار افتاد به همان سرور دوباره وصل می‌شود · بازیابی‌ها: ${g.recoveries}'),
                value: g.guard,
                onChanged: g.setGuard,
              )),
              Text('اندروید ممکن است در خواب عمیق، بررسی‌های اپ را به تأخیر بیندازد.',
                  textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 11)),
            ],
          ),
        ),
      );
}
