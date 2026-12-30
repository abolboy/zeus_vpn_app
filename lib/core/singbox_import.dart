// lib/core/singbox_import.dart — کانفیگ JSON سینگ‌باکس → لینک اشتراک
import 'dart:convert';

bool looksLikeSingbox(String s) {
  final t = s.trim();
  return t.startsWith('{') && t.contains('"outbounds"') && t.contains('"server_port"');
}

/// selector / urltest / direct و مانند آن نادیده گرفته می‌شوند
List<String> parseSingboxJson(String text) {
  final out = <String>[];
  try {
    final root = jsonDecode(text.trim()) as Map;
    for (final o in (root['outbounds'] as List)) {
      try {
        final link = _link(o as Map);
        if (link != null) out.add(link);
      } catch (_) {}
    }
  } catch (_) {}
  return out;
}

String? _link(Map o) {
  String s(Object? v) => v is List ? v.join(',') : (v ?? '').toString();
  final type = s(o['type']);
  final server = s(o['server']);
  final port = int.tryParse(s(o['server_port'])) ?? 0;
  if (server.isEmpty || port <= 0) return null;
  final host = server.contains(':') ? '[$server]' : server;
  final name = Uri.encodeComponent(s(o['tag']).isEmpty ? server : s(o['tag']));

  final tls = o['tls'] is Map ? o['tls'] as Map : const {};
  final secure = tls['enabled'] == true;
  final reality = tls['reality'] is Map ? tls['reality'] as Map : const {};
  final utls = tls['utls'] is Map ? tls['utls'] as Map : const {};
  final tr = o['transport'] is Map ? o['transport'] as Map : const {};
  final headers = tr['headers'] is Map ? tr['headers'] as Map : const {};
  final net = s(tr['type']).isEmpty ? 'tcp' : s(tr['type']);
  var path = s(tr['path']);
  if (tr['max_early_data'] is int && (tr['max_early_data'] as int) > 0) {
    path = '${path.isEmpty ? '/' : path}?ed=${tr['max_early_data']}';
  }
  final trHost = s(tr['host']).isNotEmpty ? s(tr['host']) : s(headers['Host']);

  String query(Map<String, String> m) =>
      m.entries.where((e) => e.value.isNotEmpty).map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
  final common = <String, String>{
    'security': reality['enabled'] == true ? 'reality' : (secure ? 'tls' : 'none'),
    'sni': s(tls['server_name']),
    'alpn': s(tls['alpn']),
    'fp': s(utls['fingerprint']),
    'pbk': s(reality['public_key']),
    'sid': s(reality['short_id']),
    'allowInsecure': tls['insecure'] == true ? '1' : '',
    'type': net,
    'path': path,
    'host': trHost,
    'serviceName': s(tr['service_name']),
  };

  switch (type) {
    case 'vless':
      return 'vless://${s(o['uuid'])}@$host:$port?${query({'encryption': 'none', 'flow': s(o['flow']), ...common})}#$name';
    case 'trojan':
      return 'trojan://${Uri.encodeComponent(s(o['password']))}@$host:$port?${query(common)}#$name';
    case 'vmess':
      final j = {
        'v': '2',
        'ps': s(o['tag']),
        'add': server,
        'port': '$port',
        'id': s(o['uuid']),
        'aid': s(o['alter_id']),
        'scy': s(o['security']),
        'net': net == 'http' ? 'h2' : net,
        'path': net == 'grpc' ? s(tr['service_name']) : path,
        'host': trHost,
        'tls': secure ? 'tls' : '',
        'sni': s(tls['server_name']),
        'alpn': s(tls['alpn']),
        'fp': s(utls['fingerprint']),
      };
      return 'vmess://${base64.encode(utf8.encode(jsonEncode(j)))}';
    case 'shadowsocks':
      if (s(o['plugin']).isNotEmpty) return null;
      final ui = base64.encode(utf8.encode('${s(o['method'])}:${s(o['password'])}')).replaceAll('=', '');
      return 'ss://${Uri.encodeComponent(ui)}@$host:$port#$name';
    case 'hysteria2':
      final obfs = o['obfs'] is Map ? o['obfs'] as Map : const {};
      final q = query({
        'sni': s(tls['server_name']),
        'insecure': tls['insecure'] == true ? '1' : '',
        'obfs': s(obfs['type']),
        'obfs-password': s(obfs['password']),
      });
      return 'hy2://${Uri.encodeComponent(s(o['password']))}@$host:$port?$q#$name';
    case 'tuic':
      final q = query({
        'sni': s(tls['server_name']),
        'alpn': s(tls['alpn']),
        'congestion_control': s(o['congestion_control']),
        'udp_relay_mode': s(o['udp_relay_mode']),
        'allow_insecure': tls['insecure'] == true ? '1' : '',
      });
      return 'tuic://${s(o['uuid'])}:${Uri.encodeComponent(s(o['password']))}@$host:$port?$q#$name';
    default:
      return null;
  }
}
