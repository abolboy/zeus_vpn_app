import 'package:flutter/services.dart';

import 'singbox_builder.dart';

/// پل MethodChannel برای هستهٔ Sing-box / libbox
class SingBoxBridge {
  SingBoxBridge._();
  static const MethodChannel _ch = MethodChannel('zeus.vpn/singbox');

  static Future<bool> start(String uri, {String remark = 'ZEUS · SBOX'}) async {
    try {
      final cfg = SingBoxBuilder.encode(uri);
      final res = await _ch.invokeMethod<dynamic>('start', {
        'config': cfg,
        'remark': remark,
      });
      if (res is bool) return res;
      if (res is Map && res['ok'] == true) return true;
      return false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod<void>('stop');
    } catch (_) {}
  }

  static Future<bool> isNativeAvailable() async {
    try {
      final res = await _ch.invokeMethod<dynamic>('available');
      return res == true;
    } catch (_) {
      return false;
    }
  }
}
