enum VpnEngine {
  xray,
  hybrid,
  wireguard;

  String get labelFa => switch (this) {
        VpnEngine.xray => 'Xray',
        VpnEngine.hybrid => 'ترکیبی',
        VpnEngine.wireguard => 'WARP',
      };

  String get short => switch (this) {
        VpnEngine.xray => 'XRAY',
        VpnEngine.hybrid => 'HYB',
        VpnEngine.wireguard => 'WARP',
      };

  String get hintFa => switch (this) {
        VpnEngine.xray => 'اشتراک و لینک‌های VLESS/VMess/Trojan',
        VpnEngine.hybrid => 'سرور انتخابی از داخل تونل WARP (ضد فیلتر قوی‌تر)',
        VpnEngine.wireguard => 'Cloudflare WARP via Aether (MASQUE) — بدون نیاز به سرور',
      };

  bool get isAvailable => true;

  static VpnEngine fromStorage(String? raw) {
    switch (raw) {
      case 'wireguard':
      case 'wg':
      case 'warp':
        return VpnEngine.wireguard;
      case 'hybrid':
      case 'xray_warp':
      case 'chain':
        return VpnEngine.hybrid;
      default:
        return VpnEngine.xray;
    }
  }

  String get storageKey => name;
}
