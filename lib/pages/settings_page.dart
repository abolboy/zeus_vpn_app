import '../core/vpn_engine.dart';
// lib/pages/settings_page.dart — تنظیمات اپ + ZEUS + WARP
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/controller.dart';
import '../core/version.dart';
import '../ui/mock.dart';
import '../ui/theme.dart';
import 'diagnose_page.dart';
import 'power_page.dart';
import '../ui/transitions.dart';
import 'subs_page.dart';
import '../warp.dart';

class SettingsPage extends StatefulWidget {
  final VoidCallback onBack;
  final bool embed;
  final VoidCallback onGoLogs;
  final VoidCallback onGoApps;
  const SettingsPage({super.key, required this.onBack, required this.onGoLogs, required this.onGoApps, this.embed = false});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final c = ZeusController.I;
  bool _showAdvanced = false;
  bool _dirty = false; // تغییری انجام شده که نیاز به اتصال مجدد دارد
  int _resetGen = 0; // با هر بازنشانی، فیلدهای متنی دوباره ساخته می‌شوند

  static const _fragPackets = ['none', 'tlshello', '1-1', '1-2', '1-3', '1-5', '5-10', '10-20'];
  static const _noiseTypes = ['rand', 'str', 'base64'];
  static const _fps = ['', 'chrome', 'firefox', 'safari', 'ios', 'android', 'edge', 'random', 'randomized'];
  static const _networks = ['tcp', 'ws', 'grpc', 'httpupgrade', 'xhttp'];
  static const _flows = ['', 'xtls-rprx-vision', 'xtls-rprx-vision-udp443'];
  static const _logLevels = ['none', 'error', 'warning', 'info']; // debug عمداً حذف شده (حریم خصوصی)

  String _chainLabel() {
    final u = c.settings.chainUri;
    if (u.isEmpty) return 'غیرفعال — ترافیک مستقیم به سرور انتخابی می‌رود';
    final m = c.nodes.where((n) => n.rawUri == u);
    return m.isEmpty ? 'سرور واسطهٔ انتخاب‌شده (در لیست فعلی نیست)' : 'ابتدا از ${m.first.displayName} عبور می‌کند';
  }

  Future<void> _editPingUrl() async {
    final ctl = TextEditingController(text: c.settings.pingUrl);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('آدرس تست اتصال'),
        content: TextField(
          controller: ctl,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(hintText: kPingUrl),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ذخیره')),
        ],
      ),
    );
    final text = ctl.text.trim();
    Future.delayed(const Duration(milliseconds: 500), ctl.dispose);
    if (ok != true) return;
    _app(() => c.settings.pingUrl = text.isEmpty || text.startsWith('http') ? text : c.settings.pingUrl);
    if (text.isNotEmpty && !text.startsWith('http')) _snack('آدرس باید با http شروع شود', err: true);
  }

  Future<void> _pickChain() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('سرور واسطه (زنجیره)'),
        content: SizedBox(
          width: double.maxFinite,
          height: 380,
          child: c.nodes.isEmpty
              ? const Center(child: Text('اول یک پروفایل اضافه کنید'))
              : ListView(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.link_off),
                      title: const Text('بدون زنجیره (غیرفعال)'),
                      selected: c.settings.chainUri.isEmpty,
                      onTap: () => Navigator.pop(ctx, ''),
                    ),
                    for (final n in c.nodes)
                      ListTile(
                        dense: true,
                        title: Text(n.displayName, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${n.protocol} • ${n.pingText}', style: const TextStyle(fontSize: 11)),
                        selected: n.rawUri == c.settings.chainUri,
                        onTap: () => Navigator.pop(ctx, n.rawUri),
                      ),
                  ],
                ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('بستن'))],
      ),
    );
    if (picked == null) return;
    await c.setChain(picked);
    if (c.connected) _dirty = true;
    if (mounted) setState(() {});
  }

  Future<void> _importWarp() async {
    final ctl = TextEditingController();
    final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (clip.contains('[Interface]')) ctl.text = clip; // اگر کانفیگ کپی شده بود، خودکار پر می‌شود
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('وارد کردن کانفیگ WARP'),
        content: SizedBox(
          width: double.maxFinite,
          child: TextField(
            controller: ctl,
            minLines: 5,
            maxLines: 9,
            style: TextStyle(fontFamily: kMono, fontSize: 11.5),
            decoration: const InputDecoration(
              hintText: '[Interface]\nPrivateKey = ...\nAddress = 172.16.0.2/32\nDNS = 1.1.1.1\n\n[Peer]\nPublicKey = ...\nEndpoint = engage.cloudflareclient.com:2408\nAllowedIPs = 0.0.0.0/0',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('وارد کردن')),
        ],
      ),
    );
    final text = ctl.text;
    Future.delayed(const Duration(milliseconds: 500), ctl.dispose);
    if (ok != true) return;
    final err = await c.importWarpConf(text);
    _snack(err ?? 'کانفیگ WARP ذخیره شد — از سوییچ بالا موتور WARP را انتخاب کنید', err: err != null);
    if (err == null && c.connected) setState(() => _dirty = true);
  }

  void _snack(String m, {bool err = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m),
      backgroundColor: err ? kRed.withValues(alpha: 0.9) : kSurface2,
    ));
  }

  /// ذخیرهٔ تنظیمات هسته + علامت‌گذاری برای اتصال مجدد
  void _patt(VoidCallback change) {
    change();
    c.savePatt();
    if (c.connected || c.connecting) _dirty = true;
    c.refresh();
    setState(() {});
  }

  void _app(VoidCallback change) {
    change();
    c.saveSettings();
    c.refresh();
    setState(() {});
  }

  Future<void> _reconnect() async {
    _dirty = false;
    await c.disconnect();
    final err = await c.connect();
    if (err != null) _snack(err, err: true);
  }

  Future<void> _registerWarp() async {
    final err = await c.warpRegister();
    if (err != null) {
      _snack(err, err: true);
    } else {
      _snack('WARP ثبت و روشن شد');
      setState(() {});
      if (c.connected) setState(() => _dirty = true);
    }
  }

  @override

  Widget _engineGrid(ZeusController c) {
    final e = c.engine;
    Widget tile({
      required VpnEngine value,
      required String title,
      required String sub,
      required IconData icon,
      required Color color,
    }) {
      final sel = e == value;
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            if (value == VpnEngine.wireguard || value == VpnEngine.hybrid) {
              if (c.warp?.isValid != true) {
                _snack(
                  value == VpnEngine.hybrid
                      ? 'موتور ترکیبی نیاز به ثبت WARP دارد'
                      : 'اول WARP را در همین صفحه ثبت کنید',
                  err: true,
                );
                return;
              }
            }
            await c.setEngine(value);
            if (value == VpnEngine.wireguard) {
              await c.setWarpOn(true);
              await c.setWarpMode('only');
            } else if (value == VpnEngine.hybrid) {
              await c.setWarpOn(true);
              await c.setWarpMode('chain');
            }
            if (mounted) setState(() {});
            _snack('موتور: ' + title);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: sel ? color : kBorder,
                width: sel ? 1.6 : 1,
              ),
              color: sel ? color.withOpacity(0.12) : kSurface.withOpacity(0.35),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: sel ? color : kMuted, size: 22),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: sel ? color : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(fontSize: 10, color: kMuted, height: 1.25)),
              ],
            ),
          ),
        ),
      );
    }

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.35,
      children: [
        tile(
          value: VpnEngine.xray,
          title: 'Xray',
          sub: 'سرورهای پروفایلی و تکی',
          icon: Icons.bolt,
          color: kCyan,
        ),
        tile(
          value: VpnEngine.wireguard,
          title: 'WARP',
          sub: 'فقط Cloudflare — بدون سرور',
          icon: Icons.cloud,
          color: const Color(0xFFF48120),
        ),
        tile(
          value: VpnEngine.hybrid,
          title: 'ترکیبی',
          sub: 'سرور از داخل تونل WARP',
          icon: Icons.hub_outlined,
          color: kGreen,
        ),
        tile(
          value: VpnEngine.singbox,
          title: 'Sing-box',
          sub: 'هسته جایگزین',
          icon: Icons.construction_outlined,
          color: const Color(0xFF9B59B6),
        ),
      ],
    );
  }

  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (_, __) {
        final p = c.patt;
        final s = c.settings;
        return ZeusBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: mockAppBar('تنظیمات', 'پیکربندی برنامه', onBack: widget.onBack),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                if (_dirty && c.connected) _reconnectBanner(),

                // هدر کاربر — مثل موکاپ
                GlassCard(
                  onTap: () => Navigator.of(context)
                      .pushZeus(SubsPage(onBack: () => Navigator.of(context).maybePop())),
                  child: Row(children: [
                    const MockIcon(Icons.person_rounded, Color(0xFF1E5AA8)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('ZEUS User', style: TextStyle(color: kText, fontSize: 16, fontWeight: FontWeight.w900)),
                        Text('پروفایل‌ها و کانفیگ‌ها', style: TextStyle(color: kMuted, fontSize: 12)),
                      ]),
                    ),
                    Icon(Icons.chevron_left, color: kText),
                  ]),
                ),
                
                const SectionLabel('موتور اتصال'),
                GlassCard(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'هر موتور مستقل است — یکی را انتخاب کنید',
                          style: TextStyle(fontSize: 12, color: kMuted),
                        ),
                        const SizedBox(height: 12),
                        _engineGrid(c),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // ───────── WARP ─────────
                const SectionLabel('Cloudflare WARP'),
                GlassCard(
                  child: Column(
                    children: [
                      _switch(
                        icon: Icons.cloud_outlined,
                        title: 'فعال‌سازی WARP',
                        subtitle: c.warp?.isValid == true
                            ? (c.warpOn
                                ? 'فعال • ${c.warp!.addressV4}'
                                : 'ثبت‌شده ولی خاموش • ${c.warp!.addressV4}')
                            : 'ثبت نشده — اول «ثبت WARP» را بزنید',
                        value: c.warpOn,
                        onChanged: (v) async {
                          if (v && c.warp?.isValid != true) {
                            _snack('اول WARP را ثبت کنید', err: true);
                            return;
                          }
                          await c.setWarpOn(v);
                          setState(() {});
                          if (c.connected) setState(() => _dirty = true);
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(Icons.how_to_reg_outlined, color: kGreen),
                        title: Text(c.warp?.isValid == true ? 'ثبت مجدد WARP' : 'ثبت WARP'),
                        subtitle: Text(c.connected ? 'از طریق تونل فعلی ثبت می‌شود' : 'به اینترنت آزاد یا اتصال فعال نیاز دارد',
                            style: const TextStyle(fontSize: 11)),
                        trailing: c.busy
                            ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: kGreen))
                            : Icon(Icons.chevron_left, color: kMuted),
                        onTap: c.busy ? null : _registerWarp,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(Icons.vpn_key_outlined, color: kGreen),
                        title: Text(
                          c.warp?.isValid == true
                              ? 'تعویض کانفیگ WARP (دستی)'
                              : 'وارد کردن کانفیگ WARP (دستی)',
                        ),
                        subtitle: Text(
                          c.warp?.isValid == true
                              ? 'کانفیگ فعلی فعال است — در صورت نیاز فایل wgcf را جایگزین کنید'
                              : 'اگر «ثبت WARP» خطا داد، متن کامل profile.conf را جای‌گذاری کنید',
                          style: TextStyle(fontSize: 11, color: kMuted),
                        ),
                        trailing: Icon(Icons.chevron_left, color: kMuted),
                        onTap: _importWarp,
                      ),
                                          ],
                  ),
                ),

                // ───────── DNS / Routing ─────────
                const SectionLabel('امنیت و مسیریابی'),
                GlassCard(
                  child: Column(
                    children: [
                      _dropdown<String>(
                        icon: Icons.dns_outlined,
                        title: 'DNS',
                        value: const ['default', 'doh', 'custom'].contains(p.dnsMode) ? p.dnsMode : 'default',
                        items: const ['default', 'doh', 'custom'],
                        label: (v) => {'default': 'پیش‌فرض (1.1.1.1 / 8.8.8.8)', 'doh': 'DNS over HTTPS', 'custom': 'دلخواه'}[v]!,
                        onChanged: (v) => _patt(() => p.dnsMode = v),
                      ),
                      if (p.dnsMode == 'custom')
                        _text('سرورهای DNS (با کاما)', p.customDns, (v) => _patt(() => p.customDns = v), hint: '1.1.1.1,9.9.9.9'),
                      const Divider(height: 1),
                      _switch(
                        icon: Icons.home_outlined,
                        title: 'Bypass LAN',
                        subtitle: 'آدرس‌های محلی از تونل رد نمی‌شوند',
                        value: p.bypassLan,
                        onChanged: (v) => _patt(() => p.bypassLan = v),
                      ),
                      _switch(
                        icon: Icons.flag_outlined,
                        title: 'Bypass Iran',
                        subtitle: 'سایت‌ها و IPهای ایران مستقیم باز می‌شوند',
                        value: p.bypassIran,
                        onChanged: (v) => _patt(() => p.bypassIran = v),
                      ),
                                          ],
                  ),
                ),

                // ───────── App ─────────
                GlassCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PowerPage())),
                  child: Row(children: [
                    const Icon(Icons.battery_saver_rounded, color: Color(0xFF19B96B)),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text('باتری و هوشمندسازی',
                            style: TextStyle(color: kText, fontWeight: FontWeight.w800))),
                    Icon(Icons.chevron_left, color: kMuted),
                  ]),
                ),
                GlassCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DiagnosePage())),
                  child: Row(children: [
                    Icon(Icons.troubleshoot_rounded, color: kGreen),
                    const SizedBox(width: 12),
                    Expanded(
                        child: Text('عیب‌یاب اتصال و پیشنهاد سرور',
                            style: TextStyle(color: kText, fontWeight: FontWeight.w800))),
                    Icon(Icons.chevron_left, color: kMuted),
                  ]),
                ),
                const SectionLabel('رفتار اتصال'),
                GlassCard(
                  child: Column(
                    children: [
                                            _switch(
                        icon: Icons.bolt,
                        title: 'اتصال خودکار هنگام باز شدن اپ',
                        subtitle: 'به آخرین سرور انتخابی خودتان وصل می‌شود',
                        value: s.autoConnect,
                        onChanged: (v) => _app(() => s.autoConnect = v),
                      ),
                                            _switch(
                        icon: Icons.flag_outlined,
                        title: 'مستثنی‌کردن خودکار اپ‌های ایرانی',
                        subtitle: 'اسنپ، دیجی‌کالا، بازار، بانک‌ها و… بدون VPN',
                        value: s.autoBypassIranApps,
                        onChanged: (v) {
                          _app(() => s.autoBypassIranApps = v);
                          if (c.connected || c.connecting) _snack('از اتصال بعدی اعمال می‌شود');
                        },
                      ),
                      ListTile(
                        leading: Icon(Icons.alt_route, color: kGreen),
                        title: const Text('برنامه‌های مستثنی از VPN'),
                        subtitle: Text(
                          s.bypassApps.isEmpty
                              ? (s.autoBypassIranApps ? 'لیست خودکار ایرانی + انتخاب دستی' : 'همهٔ برنامه‌ها از VPN عبور می‌کنند')
                              : '${s.bypassApps.length} برنامه دستی${s.autoBypassIranApps ? ' + ایرانی' : ''}',
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: Icon(Icons.chevron_left, color: kMuted),
                        onTap: widget.onGoApps,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(Icons.article_outlined, color: kGreen),
                        title: const Text('مشاهدهٔ لاگ‌ها'),
                        subtitle: Text('${c.logs.length} رکورد', style: const TextStyle(fontSize: 11)),
                        trailing: Icon(Icons.chevron_left, color: kMuted),
                        onTap: widget.onGoLogs,
                      ),
                      ListTile(
                        leading: const Icon(Icons.restart_alt, color: kAmber),
                        title: const Text('بازنشانی هسته'),
                        subtitle: const Text('همهٔ تنظیمات هسته به پیش‌فرض برمی‌گردند', style: TextStyle(fontSize: 11)),
                        onTap: _confirmReset,
                      ),
                    ],
                  ),
                ),


                const SectionLabel('درباره و به‌روزرسانی'),
                GlassCard(
                  child: Column(
                    children: [
                      ListTile(
                        leading: Icon(Icons.system_update_alt, color: kGreen),
                        title: const Text('بررسی به‌روزرسانی'),
                        subtitle: Text(
                          c.update == null ? 'نسخه فعلی: $kAppVersion' : 'نسخهٔ جدید آماده است',
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: Icon(Icons.chevron_left, color: kMuted),
                        onTap: () async {
                          final msg = await c.checkUpdate(manual: true);
                          if (!mounted) return;
                          if (msg != null) _snack(msg);
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(Icons.gavel_rounded, color: kGreen),
                        title: const Text('مجوزها'),
                        trailing: Icon(Icons.chevron_left, color: kMuted),
                        onTap: () => showLicensePage(
                            context: context, applicationName: 'ZEUS VPN', applicationVersion: kAppVersion),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(Icons.info_outline, color: kGreen),
                        title: const Text('درباره ZEUS VPN'),
                        subtitle: Text('نسخه $kAppVersion', style: const TextStyle(fontSize: 11)),
                        trailing: Icon(Icons.chevron_left, color: kMuted),
                        onTap: () {
                          showDialog<void>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('ZEUS VPN'),
                              content: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('نسخه $kAppVersion', style: TextStyle(color: kMuted)),
                                  const SizedBox(height: 8),
                                  const Text('هسته: Xray-core v26.12.22 (AAR pipeline)'),
                                  const SizedBox(height: 8),
                                  Text('No logs. No limits. Your rules.',
                                      style: TextStyle(color: kGreen, fontSize: 12, letterSpacing: 1)),
                                ],
                              ),
                              actions: [
                                FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('باشه')),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),
                Center(
                  child: Text('ZEUS VPN  •  No logs. No limits. Your rules.',
                      style: TextStyle(color: kMuted, fontSize: 11, letterSpacing: 1)),
                ),

                // ───────── Advanced core: switch is the card header ─────────
                GlassCard(
                  child: Column(
                    children: [
                      _switch(
                        icon: Icons.science_outlined,
                        title: 'تنظیمات پیشرفته هسته',
                        subtitle: _showAdvanced
                            ? 'باز — گزینه‌ها همین‌جا، زیر همین سوئیچ'
                            : 'بسته — برای اکثر کاربران لازم نیست',
                        value: _showAdvanced,
                        onChanged: (v) => setState(() => _showAdvanced = v),
                      ),
                      if (_showAdvanced) ...[
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Text('WARP', style: TextStyle(color: kMuted, fontSize: 11)),
                          ),
                        ),
                        if (c.warp?.isValid == true) ...[
                        _dropdown<String>(
                          icon: Icons.router_outlined,
                          title: 'آدرس Endpoint',
                          value: kWarpEndpoints.contains(c.warp!.endpoint) ? c.warp!.endpoint : kWarpEndpoints.first,
                          items: kWarpEndpoints,
                          onChanged: (v) async {
                            await c.setWarpEndpoint(v);
                            if (c.connected) setState(() => _dirty = true);
                          },
                        ),
                        const Divider(height: 1),
                        _dropdown<String>(
                          icon: Icons.alt_route,
                          title: 'حالت WARP',
                          value: s.warpMode == 'only' ? 'only' : 'chain',
                          items: const ['chain', 'only'],
                          label: (v) => v == 'only' ? 'فقط WARP — بدون سرور' : 'روی سرور فعال (زنجیره)',
                          onChanged: (v) {
                            c.setWarpMode(v);
                            if (c.connected) setState(() => _dirty = true);
                          },
                        ),
                        const Divider(height: 1),
                        _dropdown<int>(
                          icon: Icons.settings_ethernet,
                          title: 'MTU تونل WARP',
                          value: s.warpMtu,
                          items: const [1280, 1380, 1420],
                          // اگر WARP وصل نمی‌شود، ۱۳۸۰ را امتحان کنید
                          label: (v) => '$v',
                          onChanged: (v) {
                            c.setWarpMtu(v);
                            if (c.connected) setState(() => _dirty = true);
                          },
                        ),
                        const Divider(height: 1),
                        _switch(
                          icon: Icons.auto_fix_high,
                          title: 'تعویض خودکار Endpoint',
                          subtitle: 'اگر بعد از اتصال تونل تأیید نشد، endpoint بعدی خودکار امتحان می‌شود',
                          value: s.warpAutoFix,
                          onChanged: (v) => c.setWarpAutoFix(v),
                        ),
                                              ] else
                          ListTile(
                            leading: Icon(Icons.cloud_off, color: kMuted),
                            title: const Text('تنظیمات WARP'),
                            subtitle: const Text('بعد از ثبت WARP اینجا ظاهر می‌شود', style: TextStyle(fontSize: 11)),
                          ),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Text('DNS و مسیریابی', style: TextStyle(color: kMuted, fontSize: 11)),
                          ),
                        ),

                      _switch(
                        icon: Icons.public,
                        title: 'Bypass China',
                        subtitle: 'سایت‌ها و IPهای چین مستقیم باز می‌شوند',
                        value: p.bypassCn,
                        onChanged: (v) => _patt(() => p.bypassCn = v),
                      ),
                      _switch(
                        icon: Icons.public,
                        title: 'Bypass Russia',
                        subtitle: 'سایت‌ها و IPهای روسیه مستقیم باز می‌شوند',
                        value: p.bypassRu,
                        onChanged: (v) => _patt(() => p.bypassRu = v),
                      ),
                      _switch(
                        icon: Icons.shield_moon_outlined,
                        title: 'مسدودساز تبلیغات و ردیاب‌ها',
                        subtitle: 'دامنه‌های تبلیغاتی مسدود می‌شوند؛ شروع اتصال کمی کندتر می‌شود',
                        value: p.blockAds,
                        onChanged: (v) => _patt(() => p.blockAds = v),
                      ),
                      _switch(
                        icon: Icons.block,
                        title: 'مسدود کردن QUIC (UDP 443)',
                        subtitle: 'برنامه‌ها به TCP برمی‌گردند و از تونل راحت‌تر عبور می‌کنند',
                        value: p.blockQuic,
                        onChanged: (v) => _patt(() => p.blockQuic = v),
                      ),
                      _switch(
                        icon: Icons.swap_vert,
                        title: 'BitTorrent مستقیم',
                        subtitle: 'ترافیک تورنت از تونل عبور نمی‌کند',
                        value: p.bypassTorrent,
                        onChanged: (v) => _patt(() => p.bypassTorrent = v),
                      ),
                      _switch(
                        icon: Icons.text_fields,
                        title: 'SNI با حروف ترکیبی',
                        subtitle: 'حروف بزرگ/کوچک SNI تصادفی می‌شود (ترفند TLS؛ فقط با امنیت TLS)',
                        value: p.mixedSni,
                        onChanged: (v) => _patt(() => p.mixedSni = v),
                      ),
                      _dropdown<String>(
                        icon: Icons.alt_route,
                        title: 'استراتژی دامنهٔ مسیریابی',
                        value: ['AsIs', 'IPIfNonMatch', 'IPOnDemand'].contains(p.domainStrategy) ? p.domainStrategy : 'IPIfNonMatch',
                        items: const ['AsIs', 'IPIfNonMatch', 'IPOnDemand'],
                        onChanged: (v) => _patt(() => p.domainStrategy = v),
                      ),
                      ListTile(
                        leading: Icon(Icons.link, color: c.settings.chainUri.isEmpty ? kMuted : kGreen),
                        title: const Text('سرور واسطه'),
                        subtitle: Text(_chainLabel(), style: const TextStyle(fontSize: 11)),
                        trailing: Icon(Icons.chevron_left, color: kMuted),
                        onTap: _pickChain,
                      ),
                                              const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Text('برنامه', style: TextStyle(color: kMuted, fontSize: 11)),
                          ),
                        ),

                      _dropdown<int>(
                        icon: Icons.network_check,
                        title: 'روش پینگ',
                        value: s.delayMode == 1 ? 1 : 0,
                        items: const [0, 1],
                        label: (v) => v == 0 ? 'واقعی (از طریق هسته) — دقیق‌تر' : 'TCP — سریع‌تر',
                        onChanged: (v) => _app(() => s.delayMode = v),
                      ),
                      _switch(
                        icon: Icons.receipt_long_outlined,
                        title: 'ذخیرهٔ لاگ',
                        subtitle: 'لاگ‌های اطلاعاتی در صفحهٔ لاگ نگه داشته شوند',
                        value: s.saveLogs,
                        onChanged: (v) => _app(() => s.saveLogs = v),
                      ),
                      _dropdown<String>(
                        icon: Icons.bug_report_outlined,
                        title: 'سطح لاگ هسته',
                        value: _logLevels.contains(p.logLevel) ? p.logLevel : 'warning',
                        items: _logLevels,
                        onChanged: (v) => _patt(() => p.logLevel = v),
                      ),
                      const Divider(height: 1),
                      _dropdown<int>(
                        icon: Icons.speed,
                        title: 'کیفیت افکت‌ها',
                        value: zeusFx.value,
                        items: const [0, 1, 2],
                        label: (v) => const {0: 'خاموش (سبک‌ترین)', 1: 'متعادل', 2: 'کامل'}[v]!,
                        onChanged: (v) {
                          setFxLevel(v);
                          setState(() {});
                        },
                      ),
                      const Divider(height: 1),
                      
                      _switch(
                        icon: Icons.speed,
                        title: 'پینگ خودکار بعد از به‌روزرسانی پروفایل',
                        subtitle: 'بعد از هر به‌روزرسانی پروفایل، همهٔ سرورها سنجیده می‌شوند',
                        value: s.autoTestAfterSync,
                        onChanged: (v) => _app(() => s.autoTestAfterSync = v),
                      ),
                      _switch(
                        icon: Icons.cleaning_services_outlined,
                        title: 'حذف خودکار سرورهای بی‌پاسخ',
                        subtitle: 'بعد از پینگ خودکار، سرورهای timeout از لیست پاک می‌شوند',
                        value: s.autoRemoveDead,
                        onChanged: (v) => _app(() => s.autoRemoveDead = v),
                      ),
                      _dropdown<int>(
                        icon: Icons.tune,
                        title: 'تعداد پینگ همزمان',
                        value: const [2, 4, 6, 8, 12].contains(s.pingConcurrency) ? s.pingConcurrency : 6,
                        items: const [2, 4, 6, 8, 12],
                        onChanged: (v) => _app(() => s.pingConcurrency = v),
                      ),
                      ListTile(
                        leading: Icon(Icons.network_ping, color: kGreen),
                        title: const Text('آدرس تست پینگ'),
                        subtitle: Text(c.pingUrl, style: TextStyle(fontSize: 11, fontFamily: kMono), textDirection: TextDirection.ltr),
                        trailing: Icon(Icons.chevron_left, color: kMuted),
                        onTap: _editPingUrl,
                      ),
                                              const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Text('Fragment و Noise', style: TextStyle(color: kMuted, fontSize: 11)),
                          ),
                        ),
                      _dropdown<String>(
                        icon: Icons.call_split,
                        title: 'قطعه‌بندی بسته',
                        value: _fragPackets.contains(p.frag) ? p.frag : 'none',
                        items: _fragPackets,
                        onChanged: (v) => _patt(() => p.frag = v),
                      ),
                      if (p.frag != 'none') ...[
                        _text('Fragment length', p.fragLen, (v) => _patt(() => p.fragLen = v), hint: '100-200'),
                        _text('Fragment interval (ms)', p.fragInt, (v) => _patt(() => p.fragInt = v), hint: '10-20'),
                      ],
                      const Divider(height: 1),
                      _switch(
                        icon: Icons.graphic_eq,
                        title: 'Noise',
                        subtitle: 'ارسال بسته‌های تصادفی پیش از هندشیک (مناسب UDP/WireGuard)',
                        value: p.noise,
                        onChanged: (v) => _patt(() => p.noise = v),
                      ),
                      if (p.noise) ...[
                        _dropdown<String>(
                          icon: Icons.shuffle,
                          title: 'Noise type',
                          value: _noiseTypes.contains(p.noiseType) ? p.noiseType : 'rand',
                          items: _noiseTypes,
                          onChanged: (v) => _patt(() => p.noiseType = v),
                        ),
                        _text('Noise packet', p.noisePacket, (v) => _patt(() => p.noisePacket = v),
                            hint: p.noiseType == 'rand' ? '10-20 (بازهٔ بایت)' : 'متن یا base64'),
                        _text('Noise delay (ms)', p.noiseDelay, (v) => _patt(() => p.noiseDelay = v), hint: '10-16'),
                      ],
                      const Divider(height: 1),
                      _switch(
                        icon: Icons.layers_outlined,
                        title: 'Mux',
                        subtitle: 'چند اتصال روی یک کانال',
                        value: p.mux,
                        onChanged: (v) => _patt(() => p.mux = v),
                      ),
                      if (p.mux) _text('Mux concurrency', p.muxConc, (v) => _patt(() => p.muxConc = v), hint: '8', number: true),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Text('TLS و REALITY', style: TextStyle(color: kMuted, fontSize: 11)),
                          ),
                        ),
                      _dropdown<String>(
                        icon: Icons.fingerprint,
                        title: 'uTLS Fingerprint',
                        value: _fps.contains(p.fp) ? p.fp : '',
                        items: _fps,
                        label: (v) => v.isEmpty ? 'پیش‌فرض لینک' : v,
                        onChanged: (v) => _patt(() => p.fp = v),
                      ),
                      _text('SNI (خالی = از لینک)', p.sni, (v) => _patt(() => p.sni = v), hint: 'example.com'),
                      _text('ALPN (با کاما)', p.alpn, (v) => _patt(() => p.alpn = v), hint: 'h2,http/1.1'),
                      const Divider(height: 1),
                      _switch(
                        icon: Icons.verified_user_outlined,
                        title: 'اجبار REALITY',
                        subtitle: 'امنیت لینک به REALITY تغییر می‌کند (برای لینک‌های VLESS)',
                        value: p.reality,
                        onChanged: (v) => _patt(() => p.reality = v),
                      ),
                      if (p.reality) ...[
                        _text('Public key (pbk)', p.pbk, (v) => _patt(() => p.pbk = v)),
                        _text('Short ID (sid)', p.sid, (v) => _patt(() => p.sid = v)),
                        _text('SpiderX (spx)', p.spx, (v) => _patt(() => p.spx = v), hint: '/'),
                        _dropdown<String>(
                          icon: Icons.bolt,
                          title: 'Flow',
                          value: _flows.contains(p.flow) ? p.flow : '',
                          items: _flows,
                          label: (v) => v.isEmpty ? 'بدون flow' : v,
                          onChanged: (v) => _patt(() => p.flow = v),
                        ),
                      ],
                      ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                        title: const Text('پیشرفته', style: TextStyle(fontSize: 14)),
                        iconColor: kMuted,
                        collapsedIconColor: kMuted,
                        children: [
                          _text('Cipher suites', p.cs, (v) => _patt(() => p.cs = v)),
                          _text('Pinned cert SHA256 (با کاما)', p.pcs, (v) => _patt(() => p.pcs = v)),
                          _text('Verify peer cert names (با کاما)', p.vcn, (v) => _patt(() => p.vcn = v)),
                        ],
                      ),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Text('Transport', style: TextStyle(color: kMuted, fontSize: 11)),
                          ),
                        ),
                      _switch(
                        icon: Icons.swap_horiz,
                        title: 'بازنویسی Transport لینک',
                        subtitle: 'network / path / host لینک با مقادیر زیر جایگزین می‌شوند',
                        value: p.overrideStream,
                        onChanged: (v) => _patt(() => p.overrideStream = v),
                      ),
                      if (p.overrideStream) ...[
                        _dropdown<String>(
                          icon: Icons.lan_outlined,
                          title: 'Network',
                          value: _networks.contains(p.network) ? p.network : 'tcp',
                          items: _networks,
                          onChanged: (v) => _patt(() => p.network = v),
                        ),
                        _text('Path / serviceName', p.path, (v) => _patt(() => p.path = v), hint: '/'),
                        _text('Host header', p.host, (v) => _patt(() => p.host = v), hint: 'cdn.example.com'),
                        if (p.network == 'tcp')
                          _dropdown<String>(
                            icon: Icons.http,
                            title: 'TCP header',
                            value: p.headerType == 'http' ? 'http' : 'none',
                            items: const ['none', 'http'],
                            onChanged: (v) => _patt(() => p.headerType = v),
                          ),
                      ],
                      ],
                    ],
                  ),
                ),

                
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _confirmReset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('بازنشانی تنظیمات'),
        content: const Text('Fragment، Noise، TLS، Transport و DNS به حالت پیش‌فرض برگردند؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('انصراف', style: TextStyle(color: kMuted))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('بازنشانی')),
        ],
      ),
    );
    if (ok == true) {
      // قبلاً loadJson(const {}) مقادیر فعلی را نگه می‌داشت و هیچ چیز بازنشانی نمی‌شد
      _patt(() {
        c.patt.resetDefaults();
        _resetGen++;
      });
      _snack('تنظیمات بازنشانی شد');
    }
  }

  // ───────── widgets ─────────
  Widget _reconnectBanner() => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: kAmber.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kAmber.withValues(alpha: 0.5)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline, color: kAmber, size: 18),
            const SizedBox(width: 8),
            const Expanded(child: Text('تغییرات بعد از اتصال مجدد اعمال می‌شوند', style: TextStyle(fontSize: 12))),
            TextButton(
              onPressed: c.busy ? null : _reconnect,
              child: const Text('اتصال مجدد', style: TextStyle(color: kAmber, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );

  Widget _switch({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) =>
      SwitchListTile(
        secondary: Icon(icon, color: value ? kGreen : kMuted),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle, style: const TextStyle(fontSize: 11)),
        value: value,
        activeColor: kGreen,
        onChanged: onChanged,
      );

  Widget _dropdown<T>({
    required IconData icon,
    required String title,
    required T value,
    required List<T> items,
    required ValueChanged<T> onChanged,
    String Function(T)? label,
  }) =>
      ListTile(
        leading: Icon(icon, color: kGreen),
        title: Text(title),
        // عرض ثابت برای منو: قبلاً Dropdown تمام عرض را می‌گرفت و عنوان حرف‌به‌حرف می‌شکست («DN S»)
        trailing: SizedBox(
          width: 150,
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            underline: const SizedBox(),
            dropdownColor: kSurface2,
            style: TextStyle(color: kText, fontSize: 13),
            items: items
                .map((e) => DropdownMenuItem<T>(
                      value: e,
                      child: Text(label == null ? '$e' : label(e), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ))
                .toList(),
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ),
      );

  Widget _text(String label, String value, ValueChanged<String> onChanged, {String? hint, bool number = false}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
        child: TextFormField(
          key: ValueKey('f_${label}_$_resetGen'),
          initialValue: value,
          textDirection: TextDirection.ltr,
          keyboardType: number ? TextInputType.number : TextInputType.text,
          inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            isDense: true,
            labelStyle: TextStyle(color: kMuted, fontSize: 12),
          ),
          onChanged: onChanged,
        ),
      );
}
