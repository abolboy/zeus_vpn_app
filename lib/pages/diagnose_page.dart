// lib/pages/diagnose_page.dart — عیب‌یاب اتصال و پیشنهاد سرور
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../core/config_builder.dart';
import '../core/controller.dart';
import '../core/models.dart';
import '../core/singbox_core.dart';
import '../ui/theme.dart';

class DiagnosePage extends StatefulWidget {
  const DiagnosePage({super.key});
  @override
  State<DiagnosePage> createState() => _DiagnosePageState();
}

class _DiagnosePageState extends State<DiagnosePage> {
  final c = ZeusController.I;
  final List<(bool?, String, String)> _rows = []; // null = فقط اطلاع
  String _verdict = '';
  ServerNode? _better;
  bool _busy = false;

  void _add(bool? ok, String title, String detail) {
    if (mounted) setState(() => _rows.add((ok, title, detail)));
  }

  Future<bool> _port(String host, int port) async {
    try {
      final s = await Socket.connect(host, port, timeout: const Duration(seconds: 4));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// خروجی واقعی تونل را از داخل پروکسی محلی می‌پرسد
  Future<Map<String, String>?> _trace() async {
    final client = HttpClient()
      ..findProxy = ((_) => 'PROXY 127.0.0.1:$kHttpPort')
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client
          .getUrl(Uri.parse('https://www.cloudflare.com/cdn-cgi/trace'))
          .timeout(const Duration(seconds: 8));
      final res = await req.close().timeout(const Duration(seconds: 8));
      final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
      return {
        for (final l in body.split('\n'))
          if (l.contains('=')) l.split('=').first: l.substring(l.indexOf('=') + 1),
      };
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _rows.clear();
      _verdict = '';
      _better = null;
    });
    try {
      var dns = false;
      try {
        final r = await InternetAddress.lookup('www.gstatic.com').timeout(const Duration(seconds: 5));
        dns = r.isNotEmpty;
      } catch (_) {}
      _add(dns, 'DNS و اینترنت', dns ? 'نام دامنه پاسخ داد' : 'پاسخی نیامد');

      final node = c.selected;
      _add(null, 'موتور انتخابی', c.engine.short);

      if (!c.connected) {
        if (node != null && !isSingboxOnly(node.rawUri) && !node.rawUri.startsWith('wireguard://')) {
          final ok = await _port(node.host, node.port);
          _add(ok, 'دسترسی به سرور انتخابی', ok ? 'پورت سرور باز است' : 'سرور از این اینترنت در دسترس نیست');
        }
        _verdict = !dns ? 'مشکل از اینترنت گوشی است.' : 'برای بررسی تونل، اول وصل شوید و دوباره اجرا کنید.';
        return;
      }

      // مدرک واقعی اجرای Sing-box: پورت محلی آن
      final sbox = await _port('127.0.0.1', kSingboxPort);
      _add(null, 'هستهٔ در حال اجرا', sbox ? 'Sing-box (پشت Xray TUN)' : 'Xray');

      if (c.engineNote != null) _add(null, 'توجه', c.engineNote!);

      final ms = await c.probeTunnel();
      _add(ms >= 0, 'تأخیر تونل', ms >= 0 ? '$ms ms' : 'بدون پاسخ');

      final t = await _trace();
      _add(t != null, 'خروجی تونل',
          t == null ? 'IP خروجی دریافت نشد' : 'IP: ${t['ip']} · کشور: ${t['loc']} · WARP: ${t['warp']}');

      _verdict = t != null && ms >= 0
          ? 'اتصال سالم است.'
          : (!dns ? 'مشکل از اینترنت گوشی است.' : 'اینترنت هست ولی تونل جواب نمی‌دهد: سرور یا تنظیمات را عوض کنید.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// فقط پیشنهاد می‌دهد؛ بدون لمس کاربر سرور عوض نمی‌شود
  Future<void> _suggest() async {
    setState(() {
      _busy = true;
      _better = null;
    });
    try {
      await c.pingAll();
      final good = c.nodes.where((n) => n.pingMs >= 0).toList()..sort((a, b) => a.pingMs.compareTo(b.pingMs));
      if (!mounted) return;
      setState(() {
        if (good.isEmpty) {
          _verdict = 'هیچ سروری پاسخ نداد.';
        } else if (good.first.rawUri == c.selUri) {
          _verdict = 'سرور فعلی شما سریع‌ترین است.';
        } else {
          _better = good.first;
          _verdict = 'سرور سریع‌تر پیدا شد.';
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: kSurface,
        appBar: AppBar(title: const Text('عیب‌یاب اتصال')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            FilledButton.icon(
                onPressed: _busy ? null : _run,
                icon: const Icon(Icons.troubleshoot_rounded),
                label: const Text('بررسی اتصال')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: _busy || c.connected || c.connecting ? null : _suggest,
                icon: const Icon(Icons.bolt_rounded),
                label: Text(c.connected ? 'برای پیشنهاد سرور، اول قطع کنید' : 'پیشنهاد سرور بهتر')),
            if (_busy) const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator()),
            for (final r in _rows)
              ListTile(
                leading: Icon(
                    r.$1 == null ? Icons.info_outline : (r.$1! ? Icons.check_circle : Icons.cancel),
                    color: r.$1 == null ? kMuted : (r.$1! ? const Color(0xFF19B96B) : Colors.red)),
                title: Text(r.$2),
                subtitle: Text(r.$3),
              ),
            if (_verdict.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_verdict,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: kText, fontSize: 15, fontWeight: FontWeight.w900)),
              ),
            if (_better != null)
              GlassCard(
                onTap: () async {
                  await c.selectNode(_better!, reconnect: false);
                  if (mounted) {
                    setState(() {
                      _better = null;
                      _verdict = 'سرور انتخاب شد؛ حالا وصل شوید.';
                    });
                  }
                },
                child: Text('انتخاب ${_better!.displayName} — ${_better!.pingMs} ms',
                    textAlign: TextAlign.center, style: TextStyle(color: kText)),
              ),
          ],
        ),
      );
}
