import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeus_vpn/core/config_builder.dart';
import 'package:zeus_vpn/core/models.dart';
import 'package:zeus_vpn/core/wireguard.dart';

void main() {
  // کلید آزمایشی که در base64 آن «+» و «/» هست
  final key = base64Encode(List<int>.filled(32, 251));
  final conf = '[Interface]\nPrivateKey = $key\nAddress = 10.0.0.2/32\nMTU = 1380\n'
      '[Peer]\nPublicKey = $key\nPresharedKey = $key\nEndpoint = vpn.example.com:51820\nAllowedIPs = 0.0.0.0/0\n';

  test('conf to link and back', () {
    final a = WgConfig.fromConf(conf, name: 'Germany');
    final b = WgConfig.fromLink(a.toLink());
    expect(b.privateKey, key);
    expect(b.preSharedKey, key);
    expect(b.host, 'vpn.example.com');
    expect(b.port, 51820);
    expect(b.mtu, 1380);
    expect(b.name, 'Germany');
  });

  test('server list reads the link', () {
    final n = ServerNode.fromUri(WgConfig.fromConf(conf, name: 'Germany').toLink(), 'M');
    expect(n.protocol, 'WireGuard');
    expect(n.host, 'vpn.example.com');
    expect(n.port, 51820);
  });

  test('xray outbound', () {
    final out = WgConfig.fromConf(conf).toXrayOutbound();
    expect(out['protocol'], 'wireguard');
    expect((out['settings'] as Map)['secretKey'], key);
  });

  test('obfuscation adds a noise dialer, off removes it', () {
    final on = WgConfig.fromConf(conf).toLink();
    List<dynamic> outs(String link) => ConfigBuilder(patt: Patt()).build(link)['outbounds'] as List;
    expect(outs(on).any((o) => (o as Map)['tag'] == 'wg-noise'), isTrue);
    expect((outs(on).first as Map)['streamSettings'], isNotNull);
    final off = on.replaceFirst('obfs=light', 'obfs=off');
    expect(outs(off).any((o) => (o as Map)['tag'] == 'wg-noise'), isFalse);
    expect((outs(off).first as Map)['streamSettings'], isNull);
  });

  test('bad input is rejected', () {
    expect(() => WgConfig.fromConf('[Interface]\n[Peer]\n'), throwsFormatException);
    expect(() => WgConfig.fromConf(conf.replaceFirst('MTU', 'Jc')), throwsFormatException);
  });
}
