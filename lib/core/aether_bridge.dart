// lib/core/aether_bridge.dart
import 'package:flutter/services.dart';

class AetherBridge {
  AetherBridge._();
  static const MethodChannel _ch = MethodChannel('zeus.vpn/aether');
  static const int socksPort = 1819;

  static Future<bool> isAvailable() async {
    try {
      final r = await _ch.invokeMethod<dynamic>('available');
      return r == true;
    } catch (_) { return false; }
  }

  static Future<bool> ensureBinary() async {
    try {
      final r = await _ch.invokeMethod<dynamic>('ensure');
      return r == true;
    } catch (_) { return false; }
  }

  static Future<bool> start({String mode = 'masque'}) async {
    try {
      final r = await _ch.invokeMethod<dynamic>('start', {
        'mode': mode,
        'bind': '127.0.0.1:\${socksPort}',
      });
      if (r is bool) return r;
      if (r is Map && r['ok'] == true) return true;
      return false;
    } catch (_) { return false; }
  }

  static Future<void> stop() async {
    try { await _ch.invokeMethod<void>('stop'); } catch (_) {}
  }

  static Future<bool> isRunning() async {
    try {
      final r = await _ch.invokeMethod<dynamic>('running');
      return r == true;
    } catch (_) { return false; }
  }
}
