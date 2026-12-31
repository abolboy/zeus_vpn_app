// lib/core/singbox_core.dart — هستهٔ Sing-box به‌صورت پروسهٔ جدا (SOCKS محلی)
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

const int kSingboxPort = 2819;

/// پروتکل‌هایی که فقط Sing-box اجرا می‌کند (روی UDP)
bool isSingboxOnly(String uri) =>
    RegExp(r'^(hysteria2|hy2|tuic)://', caseSensitive: false).hasMatch(uri.trim());

/// WireGuard و پروتکل‌های مخصوص Sing-box نمی‌توانند سرور واسطه باشند
bool canBeChain(String uri) {
  final u = uri.trim().toLowerCase();
  return !isSingboxOnly(u) && !u.startsWith('wireguard://') && !u.startsWith('wg://');
}

/// null = این لینک در Sing-box پشتیبانی نمی‌شود (مثلاً XHTTP یا WireGuard)
String? buildSingboxConfig(String uri, {int port = kSingboxPort}) {
  Map<String, dynamic>? out;
  try {
    out = _outbound(uri.trim());
  } catch (_) {
    return null;
  }
  if (out == null) return null;
  return jsonEncode({
    'log': {'level': 'warn'},
    'dns': {
      'servers': [
        {'type': 'local', 'tag': 'local'}
      ]
    },
    'inbounds': [
      {'type': 'socks', 'tag': 'in', 'listen': '127.0.0.1', 'listen_port': port}
    ],
    'outbounds': [out],
    'route': {'final': 'proxy', 'default_domain_resolver': 'local'},
  });
}

String _b64(String s) {
  var t = s.replaceAll('-', '+').replaceAll('_', '/').replaceAll(RegExp(r'\s'), '');
  t += '=' * ((4 - t.length % 4) % 4);
  return utf8.decode(base64.decode(t));
}

bool _yes(String? v) => v == '1' || v == 'true';

Map<String, dynamic> _tls(Map<String, String> q, String host, {bool utls = true}) {
  String? val(String k) => (q[k] ?? '').isEmpty ? null : q[k];
  final reality = q['security'] == 'reality';
  final alpn = val('alpn')?.split(',');
  return {
    'enabled': true,
    'server_name': val('sni') ?? val('peer') ?? val('host') ?? host,
    if (_yes(q['allowInsecure']) || _yes(q['insecure']) || _yes(q['allow_insecure'])) 'insecure': true,
    if (alpn != null) 'alpn': alpn,
    if (utls && (reality || val('fp') != null)) 'utls': {'enabled': true, 'fingerprint': val('fp') ?? 'chrome'},
    if (reality) 'reality': {'enabled': true, 'public_key': q['pbk'] ?? '', 'short_id': q['sid'] ?? ''},
  };
}

/// false = ترنسپورت پشتیبانی نمی‌شود
bool _transport(Map<String, dynamic> o, String net, String path, String host, String service) {
  switch (net) {
    case '':
    case 'tcp':
    case 'raw':
      return true;
    case 'ws':
      (o['tls'] as Map?)?.remove('alpn');
      var p = path.isEmpty ? '/' : path;
      final ed = RegExp(r'\?ed=(\d+)').firstMatch(p);
      if (ed != null) p = p.substring(0, ed.start);
      o['transport'] = {
        'type': 'ws',
        'path': p,
        if (host.isNotEmpty) 'headers': {'Host': host},
        if (ed != null) 'max_early_data': int.parse(ed.group(1)!),
        if (ed != null) 'early_data_header_name': 'Sec-WebSocket-Protocol',
      };
      return true;
    case 'grpc':
      o['transport'] = {'type': 'grpc', 'service_name': service.isNotEmpty ? service : path};
      return true;
    case 'httpupgrade':
      o['transport'] = {'type': 'httpupgrade', 'path': path.isEmpty ? '/' : path, if (host.isNotEmpty) 'host': host};
      return true;
    case 'h2':
    case 'http':
      o['transport'] = {
        'type': 'http',
        'path': path.isEmpty ? '/' : path,
        if (host.isNotEmpty) 'host': host.split(','),
      };
      return true;
    default:
      return false;
  }
}

Map<String, dynamic>? _outbound(String uri) {
  final scheme = uri.split('://').first.toLowerCase();

  if (scheme == 'vmess') {
    final j = jsonDecode(_b64(uri.substring(8).split('#').first)) as Map<String, dynamic>;
    String s(String k) => (j[k] ?? '').toString();
    final o = <String, dynamic>{
      'type': 'vmess',
      'tag': 'proxy',
      'server': s('add'),
      'server_port': int.parse(s('port')),
      'uuid': s('id'),
      'security': s('scy').isEmpty ? 'auto' : s('scy'),
      'alter_id': int.tryParse(s('aid')) ?? 0,
    };
    if (s('tls') == 'tls') {
      o['tls'] = _tls({'sni': s('sni'), 'host': s('host'), 'alpn': s('alpn'), 'fp': s('fp')}, s('add'));
    }
    if (s('net') == 'tcp' && s('type') == 'http') return null;
    return _transport(o, s('net'), s('path'), s('host'), s('path')) ? o : null;
  }

  var u = Uri.parse(uri);
  // ss قدیمی: کل بخش بعد از // به‌صورت base64 است
  if (scheme == 'ss' && u.userInfo.isEmpty) {
    u = Uri.parse('ss://${_b64(uri.substring(5).split('#').first.split('?').first)}');
  }
  final q = u.queryParameters;
  // VLESS Encryption مخصوص Xray است
  if (!const ['', 'none'].contains(q['encryption'] ?? '') && scheme == 'vless') return null;
  var user = Uri.decodeComponent(u.userInfo);
  if (u.host.isEmpty || !u.hasPort) return null;
  final o = <String, dynamic>{'tag': 'proxy', 'server': u.host, 'server_port': u.port};

  switch (scheme) {
    case 'vless':
      o['type'] = 'vless';
      o['uuid'] = user;
      if ((q['flow'] ?? '').startsWith('xtls-rprx-vision')) o['flow'] = 'xtls-rprx-vision';
      if (q['security'] == 'tls' || q['security'] == 'reality') o['tls'] = _tls(q, u.host);
      break;
    case 'trojan':
      o['type'] = 'trojan';
      o['password'] = user;
      if (q['security'] != 'none') o['tls'] = _tls(q, u.host);
      break;
    case 'ss':
      if ((q['plugin'] ?? '').isNotEmpty) return null;
      if (!user.contains(':')) user = _b64(user);
      final i = user.indexOf(':');
      o['type'] = 'shadowsocks';
      o['method'] = user.substring(0, i);
      o['password'] = user.substring(i + 1);
      return o;
    case 'socks':
      o['type'] = 'socks';
      if (user.isNotEmpty) {
        if (!user.contains(':')) user = _b64(user);
        final i = user.indexOf(':');
        o['username'] = user.substring(0, i);
        o['password'] = user.substring(i + 1);
      }
      return o;
    case 'hy2':
    case 'hysteria2':
      o['type'] = 'hysteria2';
      o['password'] = user;
      o['tls'] = _tls(q, u.host, utls: false);
      if (q['obfs'] == 'salamander') {
        o['obfs'] = {'type': 'salamander', 'password': q['obfs-password'] ?? ''};
      }
      return o;
    case 'tuic':
      final i = user.indexOf(':');
      o['type'] = 'tuic';
      o['uuid'] = user.substring(0, i);
      o['password'] = user.substring(i + 1);
      o['congestion_control'] = q['congestion_control'] ?? 'bbr';
      o['udp_relay_mode'] = q['udp_relay_mode'] ?? 'native';
      o['tls'] = _tls(q, u.host, utls: false);
      return o;
    default:
      return null;
  }
  return _transport(o, q['type'] ?? '', q['path'] ?? '', q['host'] ?? '', q['serviceName'] ?? '') ? o : null;
}

class SingboxCore {
  static const _ch = MethodChannel('zeus.vpn/sbox');

  /// null = موفق؛ وگرنه متن خطا
  static Future<String?> start(String config) async {
    try {
      final err = await _ch.invokeMethod<String>('start', {'config': config}) ?? '';
      if (err.isNotEmpty) return err;
      for (var i = 0; i < 20; i++) {
        try {
          final s = await Socket.connect('127.0.0.1', kSingboxPort, timeout: const Duration(seconds: 1));
          s.destroy();
          return null;
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
      return 'پورت محلی باز نشد';
    } catch (e) {
      return '$e';
    }
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }
}
