import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeus_vpn/core/ping_engine.dart';
import 'package:zeus_vpn/core/singbox_core.dart';

void main() {
  const id = '11111111-2222-3333-4444-555555555555';
  final key = base64Url.encode(List<int>.filled(32, 7)).replaceAll('=', '');
  final vmess = base64.encode(utf8.encode(jsonEncode(
      {'add': 'a.example.com', 'port': '443', 'id': id, 'net': 'ws', 'path': '/w?ed=2048', 'tls': 'tls'})));
  final links = {
    'vless': 'vless://$id@a.example.com:443?security=reality&pbk=$key&sid=ab&sni=b.com&flow=xtls-rprx-vision',
    'vmess': 'vmess://$vmess',
    'trojan': 'trojan://pw@a.example.com:443?type=grpc&serviceName=g',
    'ss': 'ss://${base64.encode(utf8.encode('aes-256-gcm:pw'))}@1.2.3.4:8388',
    'hy2': 'hy2://pw@a.example.com:443?sni=b.com&obfs=salamander&obfs-password=x',
    'tuic': 'tuic://$id:pw@a.example.com:443?alpn=h3',
  };

  test('every supported link builds; samples are saved for sing-box check', () {
    Directory('sbox-samples').createSync();
    for (final e in links.entries) {
      final cfg = buildSingboxConfig(e.value);
      expect(cfg, isNotNull, reason: e.key);
      File('sbox-samples/${e.key}.json').writeAsStringSync(cfg!);
    }
  });

  test('batch ping config is saved for sing-box check', () {
    Directory('sbox-samples').createSync();
    File('sbox-samples/ping.json').writeAsStringSync(buildPingConfig(links.values.toList()));
  });

  test('unsupported transport returns null', () {
    expect(buildSingboxConfig('vless://$id@a.com:443?type=xhttp'), isNull);
    expect(buildSingboxConfig('wireguard://k@a.com:1'), isNull);
  });
}
