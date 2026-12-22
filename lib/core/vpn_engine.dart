enum VpnEngine {
  xray,
  wireguard;

  String get labelFa => switch (this) {
        VpnEngine.xray => 'Xray (پیش‌فرض)',
        VpnEngine.wireguard => 'WireGuard',
      };

  String get short => switch (this) {
        VpnEngine.xray => 'XRAY',
        VpnEngine.wireguard => 'WG',
      };

  static VpnEngine fromStorage(String? raw) {
    if (raw == 'wireguard' || raw == 'wg') return VpnEngine.wireguard;
    return VpnEngine.xray;
  }

  String get storageKey => name;
}
