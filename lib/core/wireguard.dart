// lib/core/wireguard.dart — سرور WireGuard: فایل .conf و لینک wireguard://
import 'dart:convert';

bool isWireGuardLink(String s) {
  final t = s.trim().toLowerCase();
  return t.startsWith('wireguard://') || t.startsWith('wg://');
}

bool looksLikeWireGuardConf(String s) {
  final t = s.toLowerCase();
  return t.contains('[interface]') && t.contains('[peer]');
}

/// مبهم‌سازی دست‌دادن: بسته‌های تصادفی UDP پیش از اولین بستهٔ WireGuard
enum WgObfs { off, light, strong }

class WgConfig {
  final WgObfs obfs;
  final String name, privateKey, publicKey, preSharedKey, host;
  final int port, mtu, keepAlive;
  final List<String> addresses, allowedIps;
  final List<int> reserved;

  const WgConfig({
    required this.name,
    required this.privateKey,
    required this.publicKey,
    required this.preSharedKey,
    required this.host,
    required this.port,
    required this.mtu,
    required this.keepAlive,
    required this.addresses,
    required this.allowedIps,
    required this.reserved,
    required this.obfs,
  });

  static List<String> _csv(String? v) =>
      (v ?? '').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  static bool _isKey(String v) {
    try {
      return base64Decode(v).length == 32;
    } catch (_) {
      return false;
    }
  }

  /// همهٔ ورودی‌ها از این‌جا رد و اعتبارسنجی می‌شوند؛ خطا = FormatException فارسی
  static WgConfig _make(String name, Map<String, String> m) {
    final priv = m['privatekey'] ?? '';
    final pub = m['publickey'] ?? '';
    final psk = m['presharedkey'] ?? '';
    if (!_isKey(priv)) throw const FormatException('PrivateKey معتبر نیست');
    if (!_isKey(pub)) throw const FormatException('PublicKey معتبر نیست');
    if (psk.isNotEmpty && !_isKey(psk)) throw const FormatException('PresharedKey معتبر نیست');

    final ep = m['endpoint'] ?? '';
    final colon = ep.lastIndexOf(':');
    final port = colon > 0 ? int.tryParse(ep.substring(colon + 1)) ?? 0 : 0;
    var host = colon > 0 ? ep.substring(0, colon) : '';
    if (host.startsWith('[') && host.endsWith(']')) host = host.substring(1, host.length - 1);
    if (host.isEmpty || port < 1 || port > 65535) {
      throw const FormatException('Endpoint باید به شکل host:port باشد');
    }

    final addresses = [
      for (final a in _csv(m['address'])) a.contains('/') ? a : '$a/${a.contains(':') ? 128 : 32}'
    ];
    if (addresses.isEmpty) throw const FormatException('Address پیدا نشد');

    var reserved = <int>[];
    final parts = _csv(m['reserved']).map(int.tryParse).toList();
    if (parts.length == 3 && parts.every((e) => e != null && e >= 0 && e <= 255)) {
      reserved = [for (final e in parts) e!];
    }

    final allowed = _csv(m['allowedips']);
    final mtu = int.tryParse(m['mtu'] ?? '') ?? 1280;
    final keep = int.tryParse(m['persistentkeepalive'] ?? '') ?? 25;
    final obfs = WgObfs.values.firstWhere(
      (e) => e.name == (m['obfuscation'] ?? '').trim().toLowerCase(),
      orElse: () => WgObfs.light,
    );
    return WgConfig(
      obfs: obfs,
      name: name.isEmpty ? 'WireGuard $host' : name,
      privateKey: priv,
      publicKey: pub,
      preSharedKey: psk,
      host: host,
      port: port,
      mtu: mtu < 576 || mtu > 1500 ? 1280 : mtu,
      keepAlive: keep < 0 || keep > 600 ? 25 : keep,
      addresses: addresses,
      allowedIps: allowed.isEmpty ? const ['0.0.0.0/0', '::/0'] : allowed,
      reserved: reserved,
    );
  }

  factory WgConfig.fromConf(String text, {String name = ''}) {
    final m = <String, String>{};
    var section = '';
    var peers = 0;
    for (final raw in text.split(RegExp(r'[\r\n]+'))) {
      final line = raw.split('#').first.trim();
      if (line.startsWith('[') && line.endsWith(']')) {
        section = line.toLowerCase();
        if (section == '[peer]') peers++;
        continue;
      }
      final i = line.indexOf('=');
      if (i <= 0 || (section == '[peer]' && peers > 1)) continue;
      final k = line.substring(0, i).trim().toLowerCase();
      if (const ['jc', 'jmin', 'jmax', 's1', 's2', 'h1', 'h2', 'h3', 'h4'].contains(k)) {
        throw const FormatException('کانفیگ AmneziaWG پشتیبانی نمی‌شود');
      }
      m[k] = line.substring(i + 1).trim();
    }
    return _make(name, m);
  }

  factory WgConfig.fromLink(String link) {
    final u = Uri.parse(link.trim());
    // «+» خام در کلید base64 نباید به فاصله تبدیل شود
    final q = {for (final e in u.queryParameters.entries) e.key.toLowerCase(): e.value.replaceAll(' ', '+')};
    final host = u.host.contains(':') ? '[${u.host}]' : u.host;
    return _make(u.hasFragment ? Uri.decodeComponent(u.fragment) : '', {
      'privatekey': Uri.decodeComponent(u.userInfo),
      'publickey': q['publickey'] ?? '',
      'presharedkey': q['presharedkey'] ?? '',
      'endpoint': '$host:${u.port}',
      'address': q['address'] ?? '',
      'allowedips': q['allowedips'] ?? '',
      'reserved': q['reserved'] ?? '',
      'mtu': q['mtu'] ?? '',
      'persistentkeepalive': q['keepalive'] ?? '',
      'obfuscation': q['obfs'] ?? '',
    });
  }

  String get _endpoint => host.contains(':') ? '[$host]:$port' : '$host:$port';

  String toLink() {
    final q = <String, String>{
      'publickey': publicKey,
      if (preSharedKey.isNotEmpty) 'presharedkey': preSharedKey,
      'address': addresses.join(','),
      'allowedips': allowedIps.join(','),
      if (reserved.isNotEmpty) 'reserved': reserved.join(','),
      'mtu': '$mtu',
      'keepalive': '$keepAlive',
      'obfs': obfs.name,
    };
    final query = q.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
    return 'wireguard://${Uri.encodeComponent(privateKey)}@$_endpoint?$query#${Uri.encodeComponent(name)}';
  }

  /// outbound کمکی freedom با noise؛ در حالت off مقدار null
  Map<String, dynamic>? noiseOutbound() {
    if (obfs == WgObfs.off) return null;
    final sizes = obfs == WgObfs.light ? ['40-80'] : ['40-80', '80-150', '150-300'];
    return <String, dynamic>{
      'tag': 'wg-noise',
      'protocol': 'freedom',
      'settings': <String, dynamic>{
        'domainStrategy': 'UseIP',
        'noises': [
          for (final s in sizes) <String, dynamic>{'type': 'rand', 'packet': s, 'delay': '5-10'},
        ],
      },
    };
  }

  /// dialer = برچسب outboundی که بسته‌های WireGuard از داخل آن می‌روند
  Map<String, dynamic> toXrayOutbound({String tag = 'proxy', String? dialer}) => <String, dynamic>{
        'tag': tag,
        if (dialer != null)
          'streamSettings': <String, dynamic>{
            'sockopt': <String, dynamic>{'dialerProxy': dialer},
          },
        'protocol': 'wireguard',
        'settings': <String, dynamic>{
          'secretKey': privateKey,
          'address': addresses,
          'peers': <Map<String, dynamic>>[
            <String, dynamic>{
              'publicKey': publicKey,
              if (preSharedKey.isNotEmpty) 'preSharedKey': preSharedKey,
              'endpoint': _endpoint,
              'keepAlive': keepAlive,
              'allowedIPs': allowedIps,
            },
          ],
          if (reserved.isNotEmpty) 'reserved': reserved,
          // داخل تونل دیگر سربار بیشتر است
          'mtu': dialer == 'warp' && mtu > 1200 ? 1200 : (dialer == 'chain-entry' && mtu > 1280 ? 1280 : mtu),
          'domainStrategy': 'ForceIPv4',
        },
      };
}
