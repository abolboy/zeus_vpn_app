// lib/core/config_builder.dart — ساخت کانفیگ Xray از لینک + ZEUS + WARP
import 'dart:convert';
import 'dart:math';


import 'package:flutter_v2ray_client/flutter_v2ray.dart';

import '../warp.dart';
import 'models.dart';
import 'wireguard.dart';

const int kSocksPort = 10808;
const int kHttpPort = 10809;

class ConfigBuilder {
  final Patt patt;
  final WarpConfig? warp;
  final bool warpOn;
  final int warpMtu; // MTU تونل WireGuard برای outboundهای WARP
  final String? chainUri; // سرور واسطه: ترافیک اول از آن عبور می‌کند، بعد به سرور انتخابی می‌رسد
  ConfigBuilder({required this.patt, this.warp, this.warpOn = false, this.warpMtu = 1280, this.chainUri});

  bool get _warpReady => warpOn && (warp?.isValid ?? false);

  // ───────── public ─────────

  /// کانفیگ کامل برای یک لینک سرور
  Map<String, dynamic> build(String uri) {
    // WireGuard لینک‌پارسر پلاگین ندارد و مستقیم ساخته می‌شود (بدون fragment/WARP/زنجیره)
    if (isWireGuardLink(uri)) {
      final wg = WgConfig.fromLink(uri);
      // اگر «سرور واسطه» (مثلاً VLESS REALITY) تنظیم شده، WireGuard از داخل آن می‌رود؛ وگرنه noise
      final chain = chainUri != null && chainUri!.isNotEmpty && !isWireGuardLink(chainUri!)
          ? _chainOutbound(chainUri!, _warpReady ? 'warp' : null)
          : null;
      final viaWarp = chain == null && _warpReady;
      final noise = chain == null && !viaWarp ? wg.noiseOutbound() : null;
      return _wrap(<String, dynamic>{}, [
        wg.toXrayOutbound(
            dialer: chain != null ? 'chain-entry' : (viaWarp ? 'warp' : (noise != null ? 'wg-noise' : null))),
        if (_warpReady) warp!.toXrayOutbound(tag: 'warp', mtu: warpMtu, includeV6: false),
        if (chain != null) chain,
        if (noise != null) noise,
        _dnsOut(),
        _directOut(),
        _blockOut(),
      ]);
    }
    final parsed = V2ray.parseFromURL(uri);
    final cfg = _deepCopy(jsonDecode(parsed.getFullConfiguration()) as Map);

    final outs = ((cfg['outbounds'] as List?) ?? const [])
        .map((e) => (e as Map).cast<String, dynamic>())
        .toList();
    if (outs.isEmpty) throw Exception('کانفیگ نامعتبر است');

    final main = outs.first..['tag'] = 'proxy';
    final ss = (main['streamSettings'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    _applyTransport(ss);
    _applyTls(ss, (main['protocol'] ?? '').toString());
    _applyFlow(main);
    _applyMux(main);

    final result = <Map<String, dynamic>>[main];
    final sockopt = (ss['sockopt'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final frag = _fragmentOut();

    // پایین‌ترین حلقه‌ای که اتصال از آن شروع می‌شود (fragment یا warp)
    final String? tail = frag != null ? 'fragment' : (_warpReady ? 'warp' : null);
    if (frag != null) {
      if (_warpReady) {
        (frag['streamSettings'] as Map<String, dynamic>)['sockopt'] = {'dialerProxy': 'warp'};
      }
      result.add(frag);
    }
    if (_warpReady) result.add(warp!.toXrayOutbound(tag: 'warp', mtu: warpMtu, includeV6: false));
    // زنجیرهٔ دو سرور: سرور انتخابی از طریق سرور واسطه (chain-entry) وصل می‌شود
    final chainOut = (chainUri != null && chainUri!.isNotEmpty && chainUri != uri) ? _chainOutbound(chainUri!, tail) : null;
    if (chainOut != null) {
      sockopt['dialerProxy'] = 'chain-entry';
      result.add(chainOut);
    } else if (tail != null) {
      sockopt['dialerProxy'] = tail;
    }
    if (sockopt.isNotEmpty) ss['sockopt'] = sockopt;
    main['streamSettings'] = ss;

    result
      ..add(_dnsOut())
      ..add(_directOut())
      ..add(_blockOut());
    return _wrap(cfg, result);
  }

  /// outbound سرور واسطه؛ خودش از `tail` (fragment/warp) عبور می‌کند. اگر لینک نامعتبر باشد null.
  Map<String, dynamic>? _chainOutbound(String uri, String? tail) {
    try {
      final parsed = V2ray.parseFromURL(uri);
      final cfg = jsonDecode(parsed.getFullConfiguration()) as Map;
      final outs = (cfg['outbounds'] as List?) ?? const [];
      if (outs.isEmpty) return null;
      final o = _deepCopy(outs.first as Map)..['tag'] = 'chain-entry';
      if (tail != null) {
        final ss = (o['streamSettings'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
        final so = (ss['sockopt'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
        so['dialerProxy'] = tail;
        ss['sockopt'] = so;
        o['streamSettings'] = ss;
      }
      return o;
    } catch (_) {
      return null;
    }
  }

  /// SNI با حروف تصادفی بزرگ/کوچک (طبق RFC حساس به حروف نیست؛ فیلترهای ساده را دور می‌زند)
  static String _mixedCase(String s) {
    final r = Random();
    return String.fromCharCodes(s.codeUnits.map((u) {
      final lower = u >= 97 && u <= 122;
      final upper = u >= 65 && u <= 90;
      if (!lower && !upper) return u;
      return r.nextBool() ? (lower ? u - 32 : u) : (upper ? u + 32 : u);
    }));
  }

  /// فقط WARP (بدون سرور)
  
  /// خروجی به هستهٔ محلی (Sing-box) با همان DNS و مسیریابی معمول
  Map<String, dynamic> buildLocalSocks(int port) => _wrap(<String, dynamic>{}, [
        <String, dynamic>{
          'tag': 'proxy',
          'protocol': 'socks',
          'settings': <String, dynamic>{
            'servers': <Map<String, dynamic>>[
              <String, dynamic>{'address': '127.0.0.1', 'port': port},
            ],
          },
        },
        _dnsOut(),
        _directOut(),
        _blockOut(),
      ]);

  Map<String, dynamic> buildAetherSocks({int port = 1819}) {
    final socks = <String, dynamic>{
      "tag": "proxy",
      "protocol": "socks",
      "settings": <String, dynamic>{
        "servers": <Map<String, dynamic>>[
          <String, dynamic>{"address": "127.0.0.1", "port": port},
        ],
      },
    };
    final cfg = _wrap(<String, dynamic>{}, [socks, _dnsOut(), _directOut(), _blockOut()]);
    cfg["dns"] = <String, dynamic>{
      "servers": <dynamic>["1.1.1.1", "8.8.8.8", "https://1.1.1.1/dns-query"],
      "queryStrategy": "UseIPv4",
    };
    cfg["routing"] = <String, dynamic>{
      "domainStrategy": "AsIs",
      "rules": <Map<String, dynamic>>[
        <String, dynamic>{
          "type": "field",
          "ip": <String>[
            "127.0.0.0/8",
            "10.0.0.0/8",
            "172.16.0.0/12",
            "192.168.0.0/16",
          ],
          "outboundTag": "direct",
        },
        <String, dynamic>{"type": "field", "port": "53", "outboundTag": "proxy"},
        <String, dynamic>{"type": "field", "network": "tcp,udp", "outboundTag": "proxy"},
      ],
    };
    return cfg;
  }

Map<String, dynamic> buildWarpOnly() {
    final w = warp;
    if (w == null || !w.isValid) throw Exception('WARP ثبت نشده است');

    // کانفیگ مینیمال: بدون geosite/geoip تا روی همهٔ بیلدهای هسته کار کند
    final outbounds = <Map<String, dynamic>>[
      w.toXrayOutbound(tag: 'proxy', mtu: warpMtu, includeV6: false),
      _dnsOut(),
      _directOut(),
      _blockOut(),
    ];
    final cfg = _wrap(<String, dynamic>{}, outbounds);
    cfg['dns'] = <String, dynamic>{
      'servers': <dynamic>['https://1.1.1.1/dns-query', 'https://8.8.8.8/dns-query'],
      'queryStrategy': 'UseIPv4',
    };
    cfg['routing'] = <String, dynamic>{
      'domainStrategy': 'AsIs',
      'rules': <Map<String, dynamic>>[
        <String, dynamic>{'type': 'field', 'port': '53', 'outboundTag': 'dns-out'},
        <String, dynamic>{'type': 'field', 'network': 'tcp,udp', 'outboundTag': 'proxy'},
      ],
    };
    return cfg;
  }

  /// کانفیگ سبک برای تست پینگ (بدون WARP و بدون stats)
  Map<String, dynamic> buildForPing(String uri, {bool viaWarp = false}) {
    final cfg = ConfigBuilder(patt: patt, warp: warp, warpOn: viaWarp && warpOn, warpMtu: warpMtu).build(uri);
    cfg.remove('stats');
    cfg.remove('policy');
    // geosite/geoip در پردازهٔ سنجش لود نمی‌شود و کل کانفیگ رد می‌شود
    cfg.remove('dns');
    cfg['routing'] = <String, dynamic>{'domainStrategy': 'AsIs', 'rules': <dynamic>[]};
    return cfg;
  }

  // ───────── wrapper ─────────
  Map<String, dynamic> _wrap(Map<String, dynamic> cfg, List<Map<String, dynamic>> outbounds) {
    cfg['log'] = {'loglevel': _safeLogLevel()};
    cfg['inbounds'] = _inbounds();
    cfg['outbounds'] = outbounds;
    cfg['dns'] = _dns();
    cfg['routing'] = _routing();
    // پلاگین برای آمار حجم به stats + policy نیاز دارد
    cfg['stats'] = <String, dynamic>{};
    cfg['policy'] = {
      'levels': {'0': {'handshake': 8, 'connIdle': 300, 'uplinkOnly': 2, 'downlinkOnly': 5}},
      'system': {'statsOutboundUplink': true, 'statsOutboundDownlink': true},
    };
    return cfg;
  }

  /// سطح debug مقصد همهٔ اتصالات را در Logcat می‌نویسد؛ به‌جای حذف، به info محدود می‌شود
  String _safeLogLevel() {
    const allowed = ['none', 'error', 'warning', 'info'];
    return allowed.contains(patt.logLevel) ? patt.logLevel : 'info';
  }

  // ───────── parts ─────────
  List<Map<String, dynamic>> _inbounds() => [
        {
          'tag': 'socks',
          'port': kSocksPort,
          'listen': '127.0.0.1',
          'protocol': 'socks',
          'settings': {'auth': 'noauth', 'udp': true},
          'sniffing': {'enabled': true, 'destOverride': ['http', 'tls', 'quic'], 'routeOnly': false},
        },
        {
          'tag': 'http',
          'port': kHttpPort,
          'listen': '127.0.0.1',
          'protocol': 'http',
          'settings': <String, dynamic>{},
        },
      ];

  /// ✅ DNS از طریق ماژول Xray: DoH (TCP) اول، UDP بعد → روی سرورهای بدون UDP هم کار می‌کند
  /// و همهٔ پرس‌وجوها از تونل عبور می‌کنند (بدون نشت).
  Map<String, dynamic> _dns() {
    final servers = <dynamic>[];
    switch (patt.dnsMode) {
      case 'custom':
        final custom = _csv(patt.customDns);
        servers.addAll(custom.isEmpty ? ['https://1.1.1.1/dns-query', '1.1.1.1'] : custom);
        break;
      case 'doh':
        servers.addAll(['https://1.1.1.1/dns-query', 'https://dns.google/dns-query']);
        break;
      default: // 'default' / 'auto'
        servers.addAll(['https://1.1.1.1/dns-query', '1.1.1.1', '8.8.8.8']);
    }
    if (patt.bypassIran) {
      // DNS ایرانی فقط برای دامنه‌های ایرانی؛ خودِ سرور با geoip:ir مستقیم می‌رود
      servers.insert(0, {
        'address': '78.157.42.100',
        'domains': ['geosite:category-ir', 'regexp:.*\\.ir\$'],
        'skipFallback': true,
      });
    }
    return {'servers': servers, 'queryStrategy': 'UseIPv4', 'disableFallbackIfMatch': true};
  }

  Map<String, dynamic> _routing() {
    final rules = <Map<String, dynamic>>[
      // ✅ همهٔ پرس‌وجوهای DNS دستگاه → ماژول DNS داخلی
      {'type': 'field', 'inboundTag': ['socks', 'http'], 'port': '53', 'outboundTag': 'dns-out'},
    ];
    if (patt.bypassTorrent) {
      rules.add({'type': 'field', 'protocol': ['bittorrent'], 'outboundTag': 'direct'});
    }
    if (patt.blockQuic) {
      rules.add({'type': 'field', 'network': 'udp', 'port': '443', 'outboundTag': 'block'});
    }
    if (patt.blockAds) {
      rules.add({'type': 'field', 'domain': ['geosite:category-ads-all'], 'outboundTag': 'block'});
    }
    if (patt.bypassLan) {
      rules.add({'type': 'field', 'ip': ['geoip:private'], 'outboundTag': 'direct'});
      rules.add({'type': 'field', 'domain': ['regexp:.*\\.local\$', 'domain:localhost'], 'outboundTag': 'direct'});
    }
    if (patt.bypassIran) {
      rules.add({'type': 'field', 'domain': ['geosite:category-ir', 'regexp:.*\\.ir\$'], 'outboundTag': 'direct'});
      rules.add({'type': 'field', 'ip': ['geoip:ir'], 'outboundTag': 'direct'});
    }
    if (patt.bypassCn) {
      rules.add({'type': 'field', 'domain': ['geosite:cn'], 'outboundTag': 'direct'});
      rules.add({'type': 'field', 'ip': ['geoip:cn'], 'outboundTag': 'direct'});
    }
    if (patt.bypassRu) {
      rules.add({'type': 'field', 'domain': ['geosite:category-ru', 'domain:ru', 'domain:su', 'domain:xn--p1ai'], 'outboundTag': 'direct'});
      rules.add({'type': 'field', 'ip': ['geoip:ru'], 'outboundTag': 'direct'});
    }
    rules.add({'type': 'field', 'port': '0-65535', 'outboundTag': 'proxy'});
    return {'domainStrategy': patt.domainStrategy, 'rules': rules};
  }

  Map<String, dynamic> _dnsOut() => {
        'tag': 'dns-out',
        'protocol': 'dns',
        'settings': {'nonIPQuery': 'skip'},
      };

  Map<String, dynamic> _directOut() => {
        'tag': 'direct',
        'protocol': 'freedom',
        'settings': {'domainStrategy': 'UseIP'},
      };

  Map<String, dynamic> _blockOut() => {
        'tag': 'block',
        'protocol': 'blackhole',
        'settings': {'response': {'type': 'http'}},
      };

  Map<String, dynamic>? _fragmentOut() {
    final fragOn = patt.frag.isNotEmpty && patt.frag != 'none';
    if (!fragOn && !patt.noise) return null;
    final settings = <String, dynamic>{'domainStrategy': 'UseIP'};
    if (fragOn) {
      settings['fragment'] = {
        'packets': patt.frag,
        'length': _range(patt.fragLen, '100-200', min: 1),
        'interval': _range(patt.fragInt, '10-20'),
      };
    }
    if (patt.noise) {
      settings['noises'] = [
        {
          'type': patt.noiseType,
          // برای rand بازهٔ بایت است و باید معتبر باشد؛ برای str/base64 متن آزاد است
          'packet': patt.noiseType == 'rand' ? _range(patt.noisePacket, '10-20', min: 1) : patt.noisePacket,
          'delay': _range(patt.noiseDelay, '10-20'),
        },
      ];
    }
    return {
      'tag': 'fragment',
      'protocol': 'freedom',
      'settings': settings,
      'streamSettings': {
        'sockopt': {'tcpNoDelay': true, 'tcpKeepAliveIdle': 100},
      },
    };
  }

  void _applyTls(Map<String, dynamic> ss, String protocol) {
    final sec = (ss['security'] ?? 'none').toString();
    // REALITY فقط برای VLESS/Trojan معنا دارد؛ روی VMess/SS کانفیگ را خراب می‌کرد
    if (patt.reality && (protocol == 'vless' || protocol == 'trojan')) {
      ss['security'] = 'reality';
      ss.remove('tlsSettings');
      final old = (ss['realitySettings'] as Map?)?.cast<String, dynamic>() ?? {};
      ss['realitySettings'] = {
        ...old,
        if (patt.sni.isNotEmpty) 'serverName': patt.sni,
        if (patt.fp.isNotEmpty) 'fingerprint': patt.fp,
        if (patt.pbk.isNotEmpty) 'publicKey': patt.pbk,
        if (patt.sid.isNotEmpty) 'shortId': patt.sid,
        if (patt.spx.isNotEmpty) 'spiderX': patt.spx,
      };
      return;
    }
    if (sec == 'tls') {
      final tls = (ss['tlsSettings'] as Map?)?.cast<String, dynamic>() ?? {};
      if (patt.fp.isNotEmpty) tls['fingerprint'] = patt.fp;
      if (patt.sni.isNotEmpty) tls['serverName'] = patt.sni;
      final sn = tls['serverName'];
      if (patt.mixedSni && sn is String && sn.isNotEmpty) tls['serverName'] = _mixedCase(sn);
      if (patt.cs.isNotEmpty) tls['cipherSuites'] = patt.cs;
      if (patt.pcs.isNotEmpty) tls['pinnedPeerCertificateChainSha256'] = _csv(patt.pcs);
      if (patt.vcn.isNotEmpty) tls['verifyPeerCertInNames'] = _csv(patt.vcn);
      if (patt.overrideStream && patt.alpn.isNotEmpty) tls['alpn'] = _csv(patt.alpn);
      ss['tlsSettings'] = tls;
    } else if (sec == 'reality') {
      final r = (ss['realitySettings'] as Map?)?.cast<String, dynamic>() ?? {};
      if (patt.fp.isNotEmpty) r['fingerprint'] = patt.fp;
      if (patt.sni.isNotEmpty) r['serverName'] = patt.sni;
      ss['realitySettings'] = r;
    }
  }

  void _applyTransport(Map<String, dynamic> ss) {
    if (!patt.overrideStream) return;
    final net = patt.network;
    ss['network'] = net;
    for (final k in ['wsSettings', 'grpcSettings', 'tcpSettings', 'httpupgradeSettings', 'xhttpSettings', 'kcpSettings']) {
      ss.remove(k);
    }
    switch (net) {
      case 'ws':
        ss['wsSettings'] = {
          'path': patt.path,
          if (patt.host.isNotEmpty) 'headers': {'Host': patt.host},
        };
        break;
      case 'grpc':
        ss['grpcSettings'] = {'serviceName': patt.path.replaceFirst('/', '')};
        break;
      case 'httpupgrade':
        ss['httpupgradeSettings'] = {'path': patt.path, if (patt.host.isNotEmpty) 'host': patt.host};
        break;
      case 'xhttp':
        ss['xhttpSettings'] = {'path': patt.path, if (patt.host.isNotEmpty) 'host': patt.host};
        break;
      default:
        if (patt.headerType == 'http') {
          ss['tcpSettings'] = {
            'header': {
              'type': 'http',
              'request': {
                'path': [patt.path],
                'headers': {if (patt.host.isNotEmpty) 'Host': [patt.host]},
              },
            },
          };
        }
    }
  }

  void _applyFlow(Map<String, dynamic> main) {
    if (!patt.reality || main['protocol'] != 'vless') return;
    final vnext = ((main['settings'] as Map?)?['vnext'] as List?)?.cast<Map>();
    if (vnext == null) return;
    for (final v in vnext) {
      for (final u in ((v['users'] as List?)?.cast<Map>() ?? const [])) {
        if (patt.flow.isEmpty) {
          u.remove('flow');
        } else {
          u['flow'] = patt.flow;
        }
      }
    }
  }

  /// Xray اجازهٔ Mux همراه با XTLS Vision را نمی‌دهد
  bool _hasVisionFlow(Map<String, dynamic> main) {
    final vnext = ((main['settings'] as Map?)?['vnext'] as List?)?.cast<Map>();
    if (vnext == null) return false;
    for (final v in vnext) {
      for (final u in ((v['users'] as List?)?.cast<Map>() ?? const [])) {
        if ((u['flow'] ?? '').toString().startsWith('xtls')) return true;
      }
    }
    return false;
  }

  void _applyMux(Map<String, dynamic> main) {
    if (patt.mux && !_hasVisionFlow(main)) {
      main['mux'] = {'enabled': true, 'concurrency': int.tryParse(patt.muxConc) ?? 8};
    } else {
      main.remove('mux');
    }
  }

  // ───────── utils ─────────
  /// مقدار بازه‌ای Xray («100-200» یا «50»)؛ مقدار نامعتبر/منفی هسته را کرش می‌دهد
  static String _range(String v, String fallback, {int min = 0}) {
    final m = RegExp(r'^(\d+)(?:-(\d+))?$').firstMatch(v.trim());
    if (m == null) return fallback;
    final a = int.tryParse(m.group(1)!);
    final b = m.group(2) == null ? a : int.tryParse(m.group(2)!);
    if (a == null || b == null || a < min || a > b || b > 2147483647) return fallback;
    return v.trim();
  }

  static List<String> _csv(String s) =>
      s.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  static Map<String, dynamic> _deepCopy(Map m) => jsonDecode(jsonEncode(m)) as Map<String, dynamic>;
}
