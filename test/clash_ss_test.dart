import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeus_vpn/core/clash_import.dart';

void main() {
  test('clash ss uses standard base64 and skips plugins', () {
    final r = parseClash('proxies:\n'
        '  - {name: S, type: ss, server: 1.2.3.4, port: 8388, cipher: aes-256-gcm, password: "~~~???>>>"}\n'
        '  - {name: P, type: ss, server: 1.2.3.4, port: 8388, cipher: aes-256-gcm, password: x, plugin: obfs}\n');
    expect(r.links.length, 1);
    expect(r.unsupported, 1);
    var ui = Uri.decodeComponent(r.links.first.substring(5).split('@').first);
    ui += '=' * ((4 - ui.length % 4) % 4);
    expect(utf8.decode(base64.decode(ui)), 'aes-256-gcm:~~~???>>>');
  });
}
