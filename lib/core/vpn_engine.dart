enum VpnEngine {
  xray,
  hybrid,
  wireguard,
  singbox;

  String get labelFa => switch (this) {
        VpnEngine.xray => 'Xray',
        VpnEngine.hybrid => 'ترکیبی',
        VpnEngine.wireguard => 'WARP',
        VpnEngine.singbox => 'Sing-box',
      };

  String get short => switch (this) {
        VpnEngine.xray => 'XRAY',
        VpnEngine.hybrid => 'HYB',
        VpnEngine.wireguard => 'WARP',
        VpnEngine.singbox => 'SBOX',
      };

  String get hintFa => switch (this) {
        VpnEngine.xray => 'اشتراک و لینک‌های VLESS/VMess/Trojan',
        VpnEngine.hybrid => 'سرور انتخابی از داخل تونل WARP (ضد فیلتر قوی‌تر)',
        VpnEngine.wireguard => 'فقط Cloudflare WARP — بدون نیاز به سرور',
        VpnEngine.singbox => 'هستهٔ مستقل — به‌زودی در نسخهٔ بعدی',
      };

  bool get isAvailable => this != VpnEngine.singbox;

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
      case 'singbox':
      case 'sing-box':
      case 'sbox':
        // هنوز فعال نیست — به Xray برگرد
        return VpnEngine.xray;
      default:
        return VpnEngine.xray;
    }
  }

  String get storageKey => name;
}
