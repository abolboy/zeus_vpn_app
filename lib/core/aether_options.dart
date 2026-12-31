// lib/core/aether_options.dart — تنظیمات دستی Aether → آرگومان‌های خط فرمان

class AetherOptions {
  static const protocols = ['masque', 'wg', 'gool'];
  static const scans = ['turbo', 'balanced', 'thorough', 'stealth', 'ironclad'];
  static const noizes = ['auto', 'off', 'light', 'firewall', 'balanced', 'gfw', 'aggressive'];
  static const ips = ['v4', 'v6'];

  String protocol, scan, noize, ip, address, port;
  bool h2;

  AetherOptions({
    this.protocol = 'masque',
    this.scan = 'balanced',
    this.noize = 'auto',
    this.ip = 'v4',
    this.address = '',
    this.port = '',
    this.h2 = false,
  });

  /// null = درست؛ وگرنه پیام خطا
  String? validate() {
    final a = address.trim(), p = port.trim();
    if (a.isEmpty && p.isEmpty) return null;
    if (a.isEmpty || p.isEmpty) return 'آدرس و پورت را با هم وارد کنید';
    if (!RegExp(r'^[A-Za-z0-9.\-:\[\]]+$').hasMatch(a) || a.startsWith('-')) return 'آدرس معتبر نیست';
    final n = int.tryParse(p) ?? 0;
    return n > 0 && n < 65536 ? null : 'پورت معتبر نیست';
  }

  /// آرگومان‌ها بدون نام برنامه و بدون --bind
  List<String> args({bool freshScan = false}) {
    final a = address.trim();
    final host = a.contains(':') && !a.startsWith('[') ? '[$a]' : a;
    return [
      '--protocol', protocol,
      '--scan', scan,
      '--ip', ip,
      if (noize != 'auto') ...['--noize', noize],
      if (h2 && protocol == 'masque') '--h2',
      if (a.isNotEmpty && port.trim().isNotEmpty) ...['--peer', '$host:${port.trim()}'],
      freshScan ? '--no-quick-reconnect' : '--quick-reconnect',
    ];
  }

  Map<String, dynamic> toJson() => {
        'protocol': protocol,
        'scan': scan,
        'noize': noize,
        'ip': ip,
        'address': address,
        'port': port,
        'h2': h2,
      };

  static AetherOptions fromJson(Map m) {
    String pick(String k, List<String> allowed, String d) => allowed.contains(m[k]) ? m[k] as String : d;
    return AetherOptions(
      protocol: pick('protocol', protocols, 'masque'),
      scan: pick('scan', scans, 'balanced'),
      noize: pick('noize', noizes, 'auto'),
      ip: pick('ip', ips, 'v4'),
      address: (m['address'] ?? '').toString(),
      port: (m['port'] ?? '').toString(),
      h2: m['h2'] == true,
    );
  }
}
