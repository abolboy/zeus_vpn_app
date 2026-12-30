import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeus_vpn/core/singbox_core.dart';
import 'package:zeus_vpn/core/singbox_import.dart';

void main() {
  test('sing-box json becomes links that sing-box can run again', () {
    final json = jsonEncode({
      'outbounds': [
        {'type': 'selector', 'tag': 'select', 'outbounds': ['a']},
        {
          'type': 'vless', 'tag': 'a', 'server': 'a.example.com', 'server_port': 443,
          'uuid': '11111111-2222-3333-4444-555555555555',
          'tls': {'enabled': true, 'server_name': 'b.com'},
          'transport': {'type': 'ws', 'path': '/w', 'headers': {'Host': 'c.com'}},
        },
        {'type': 'hysteria2', 'tag': 'h', 'server': '1.2.3.4', 'server_port': 443, 'password': 'p@ss', 'tls': {'enabled': true}},
      ]
    });
    expect(looksLikeSingbox(json), isTrue);
    final links = parseSingboxJson(json);
    expect(links.length, 2);
    for (final l in links) {
      expect(buildSingboxConfig(l), isNotNull, reason: l);
    }
  });
}
