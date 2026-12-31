import 'package:flutter_test/flutter_test.dart';
import 'package:zeus_vpn/core/models.dart';

void main() {
  test('names with spaces survive, links on one line still split', () {
    final r = parseSubscriptionBody('vless://u@a.com:443#Germany Frankfurt\n'
        'trojan://p@b.com:443#B vless://u@c.com:443#C');
    expect(r.length, 3);
    expect(r.first.endsWith('Germany Frankfurt'), isTrue);
    expect(ServerNode.fromUri(r.first, 'M').host, 'a.com');
  });
}
