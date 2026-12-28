// lib/core/aether_bridge.dart
import 'dart:io';

import 'package:flutter/services.dart';

class AetherBridge {
  AetherBridge._();
  static const MethodChannel _ch = MethodChannel('zeus.vpn/aether');
  static const int socksPort = 1819;

  static const _assetNames = <String>[
    'assets/aether/aether-arm64',
    'assets/aether/aether-armv7',
    'assets/aether/aether-x64',
  ];

  static Future<bool> isAvailable() async {
    try {
      final r = await _ch.invokeMethod<dynamic>('available');
      return r == true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> ensureBinary() async {
    try {
      final dir = await _ch.invokeMethod<String>('filesDir');
      if (dir != null && dir.isNotEmpty) {
        final destDir = Directory('$dir/aether');
        if (!destDir.existsSync()) destDir.createSync(recursive: true);
        final dest = File('$dir/aether/libaether.so');
        if (dest.existsSync() && dest.lengthSync() > 1000) {
          await _ch.invokeMethod('chmod755', {'path': dest.path});
          final ok = await _ch.invokeMethod<dynamic>('ensure');
          if (ok == true) return true;
        }
        for (final name in _assetNames) {
          try {
            final data = await rootBundle.load(name);
            final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
            if (bytes.length < 1000) continue;
            await dest.writeAsBytes(bytes, flush: true);
            await _ch.invokeMethod('chmod755', {'path': dest.path});
            final ok = await _ch.invokeMethod<dynamic>('ensure');
            if (ok == true) return true;
            if (dest.existsSync() && dest.lengthSync() > 1000) return true;
          } catch (_) {}
        }
      }
      final r = await _ch.invokeMethod<dynamic>('ensure');
      return r == true;
    } catch (_) {
      try {
        final r = await _ch.invokeMethod<dynamic>('ensure');
        return r == true;
      } catch (_) {
        return false;
      }
    }
  }

  /// تعداد ترکیب‌های آرگومان در AetherGate (patch_android.py)
  static const int attempts = 3;

  static Future<bool> portBusy() async {
    try {
      final s = await Socket.connect('127.0.0.1', socksPort,
          timeout: const Duration(milliseconds: 400));
      s.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> start({String mode = 'h2', int attempt = 0}) async {
    try {
      final ok = await _ch.invokeMethod<bool>('start', <String, dynamic>{
        'mode': mode,
        'attempt': attempt,
        'bind': '127.0.0.1:1819',
        'socksPort': 1819,
      });
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  /// منتظر می‌ماند تا SOCKS روی 127.0.0.1:1819 پاسخ دهد
  static Future<bool> waitSocksReady({int timeoutSec = 25}) async {
    final deadline = DateTime.now().add(Duration(seconds: timeoutSec));
    while (DateTime.now().isBefore(deadline)) {
      try {
        final s = await Socket.connect('127.0.0.1', socksPort, timeout: const Duration(milliseconds: 400));
        s.destroy();
        return true;
      } catch (_) {
        if (!await isRunning()) return false; // پردازه مرده؛ منتظر نمان
        await Future.delayed(const Duration(milliseconds: 400));
      }
    }
    return false;
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod<void>('stop');
    } catch (_) {}
  }

  static Future<String> lastError() async {
    try {
      final r = await _ch.invokeMethod<dynamic>('lastError');
      return r?.toString() ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<bool> isRunning() async {
    try {
      final r = await _ch.invokeMethod<dynamic>('running');
      return r == true;
    } catch (_) {
      return false;
    }
  }
}
