// lib/pages/aether_page.dart — کانفیگ دستی Aether: کلید، اسکن، لاگ
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/aether_bridge.dart';
import '../core/aether_options.dart';
import '../core/controller.dart';
import '../core/vpn_engine.dart';
import '../ui/theme.dart';

class AetherPage extends StatefulWidget {
  const AetherPage({super.key});
  @override
  State<AetherPage> createState() => _AetherPageState();
}

class _AetherPageState extends State<AetherPage> {
  final c = ZeusController.I;
  AetherOptions o = AetherOptions();
  final _addr = TextEditingController();
  final _port = TextEditingController();
  String _log = '';
  String _status = '';
  bool _busy = false;
  bool _active = false; // پردازهٔ خود این صفحه در حال اجراست
  bool _saved = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    if (_active) AetherBridge.stop();
    _addr.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    try {
      final raw = p.getString('aether_options');
      if (raw != null) o = AetherOptions.fromJson(jsonDecode(raw) as Map);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _addr.text = o.address;
      _port.text = o.port;
      _saved = p.getStringList('aether_args') != null;
    });
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<bool> _persist() async {
    o.address = _addr.text;
    o.port = _port.text;
    final err = o.validate();
    if (err != null) {
      _snack(err);
      return false;
    }
    final p = await SharedPreferences.getInstance();
    await p.setString('aether_options', jsonEncode(o.toJson()));
    return true;
  }

  Future<void> _save() async {
    if (!await _persist()) return;
    final p = await SharedPreferences.getInstance();
    await p.setStringList('aether_args', o.args());
    if (mounted) setState(() => _saved = true);
    _snack('ذخیره شد؛ موتور WARP اول همین تنظیمات را امتحان می‌کند');
  }

  Future<void> _reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('aether_args');
    if (mounted) setState(() => _saved = false);
    _snack('حالت خودکار فعال شد');
  }

  /// پردازه را اجرا می‌کند و لاگ را زنده نشان می‌دهد
  Future<void> _runProcess(List<String> args, Future<String> Function() wait) async {
    if (c.connected || c.connecting) {
      _snack('اول اتصال را قطع کنید');
      return;
    }
    setState(() {
      _busy = true;
      _log = '';
      _status = 'در حال اجرا…';
    });
    try {
      if (!await AetherBridge.ensureBinary()) {
        _status = 'فایل Aether داخل APK پیدا نشد';
        return;
      }
      _active = true;
      if (!await AetherBridge.start(args: args)) {
        _status = 'اجرا نشد';
        _log = await AetherBridge.lastError();
        return;
      }
      _poll = Timer.periodic(const Duration(seconds: 1), (_) async {
        final text = await AetherBridge.lastError();
        if (mounted && _active) setState(() => _log = text);
      });
      _status = await wait();
      _log = await AetherBridge.lastError();
    } finally {
      _poll?.cancel();
      if (_active) await AetherBridge.stop();
      _active = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    if (!await _persist()) return;
    await _runProcess(
      ['--bind', '127.0.0.1:${AetherBridge.socksPort}', ...o.args(freshScan: true)],
      () async => await AetherBridge.waitTunnelReady(timeoutSec: 180)
          ? 'endpoint پیدا شد و داده از WARP رد شد ✓'
          : 'endpoint سالمی پیدا نشد؛ پروتکل یا مبهم‌سازی را عوض کنید',
    );
  }

  Future<void> _register() async {
    await _runProcess(['--register', 'all'], () async {
      for (var i = 0; i < 60 && await AetherBridge.isRunning(); i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      return 'پایان ثبت کلید؛ نتیجه را در لاگ ببینید';
    });
  }

  Future<void> _connect() async {
    if (!await _persist()) return;
    await _save();
    await c.setEngine(VpnEngine.wireguard);
    if (c.connected || c.connecting) await c.disconnect();
    final err = await c.toggle();
    if (err != null) {
      _snack(err);
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  Widget _pick(String title, String value, List<String> items, ValueChanged<String> onChanged) => ListTile(
        title: Text(title),
        trailing: DropdownButton<String>(
          value: value,
          items: [for (final e in items) DropdownMenuItem(value: e, child: Text(e))],
          onChanged: _busy ? null : (v) => setState(() => onChanged(v!)),
        ),
      );

  Widget _field(TextEditingController ctl, String label, {bool number = false}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: TextField(
          controller: ctl,
          enabled: !_busy,
          textDirection: TextDirection.ltr,
          keyboardType: number ? TextInputType.number : TextInputType.url,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    o.address = _addr.text;
    o.port = _port.text;
    final command = 'aether --bind 127.0.0.1:${AetherBridge.socksPort} ${o.args().join(' ')}';
    return Scaffold(
      backgroundColor: kSurface,
      appBar: AppBar(
        title: const Text('Aether — تنظیم دستی'),
        actions: [IconButton(tooltip: 'ذخیره', icon: const Icon(Icons.check_rounded), onPressed: _busy ? null : _save)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          OutlinedButton.icon(
              onPressed: _busy ? null : _register,
              icon: const Icon(Icons.vpn_key_rounded),
              label: const Text('دریافت کلید WARP جدید')),
          _pick('پروتکل', o.protocol, AetherOptions.protocols, (v) => o.protocol = v),
          _pick('حالت اسکن', o.scan, AetherOptions.scans, (v) => o.scan = v),
          _pick('مبهم‌سازی', o.noize, AetherOptions.noizes, (v) => o.noize = v),
          _pick('نسخهٔ IP', o.ip, AetherOptions.ips, (v) => o.ip = v),
          if (o.protocol == 'masque')
            SwitchListTile(
              title: const Text('HTTP/2 (اگر UDP بسته است)'),
              value: o.h2,
              onChanged: _busy ? null : (v) => setState(() => o.h2 = v),
            ),
          _field(_addr, 'آدرس endpoint (خالی = اسکن)'),
          _field(_port, 'پورت', number: true),
          const SizedBox(height: 8),
          FilledButton.icon(
              onPressed: _busy ? () => AetherBridge.stop() : _scan,
              icon: Icon(_busy ? Icons.stop_rounded : Icons.radar_rounded),
              label: Text(_busy ? 'توقف' : 'اسکن endpoint')),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
              onPressed: _busy ? null : _connect,
              icon: const Icon(Icons.power_settings_new_rounded),
              label: const Text('ذخیره و اتصال')),
          if (_saved) TextButton(onPressed: _busy ? null : _reset, child: const Text('برگشت به حالت خودکار')),
          if (_status.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(_status,
                  textAlign: TextAlign.center, style: TextStyle(color: kText, fontWeight: FontWeight.w800)),
            ),
          GlassCard(
            margin: const EdgeInsets.only(top: 8),
            child: SelectableText(command, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12)),
          ),
          if (_log.isNotEmpty) ...[
            TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _log));
                  _snack('لاگ کپی شد');
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('کپی لاگ')),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: const Color(0xFF17181F), borderRadius: BorderRadius.circular(14)),
              child: SelectableText(_log,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white70, fontSize: 11, fontFamily: 'monospace')),
            ),
          ],
        ],
      ),
    );
  }
}
