import 'package:flutter_test/flutter_test.dart';
import 'package:zeus_vpn/core/aether_options.dart';

void main() {
  test('aether arguments', () {
    final o = AetherOptions(protocol: 'wg', noize: 'light', address: '162.159.192.1', port: '2408', h2: true);
    expect(o.validate(), isNull);
    final a = o.args();
    expect(a.join(' '), '--protocol wg --scan balanced --ip v4 --noize light --peer 162.159.192.1:2408 --quick-reconnect');
    expect(o.args(freshScan: true).last, '--no-quick-reconnect');
    expect(AetherOptions.fromJson(o.toJson()).args(), a);
  });

  test('bad endpoint is rejected', () {
    expect(AetherOptions(address: '1.1.1.1').validate(), isNotNull);
    expect(AetherOptions(address: '--x', port: '1').validate(), isNotNull);
    expect(AetherOptions(address: 'a.com', port: '99999').validate(), isNotNull);
  });
}
