// lib/core/aether_bridge.dart
import 'dart:async';
import 'dart:convert';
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

  static Future<bool> start({String mode = 'h2', int attempt = 0, List<String>? args}) async {
    try {
      final ok = await _ch.invokeMethod<bool>('start', <String, dynamic>{
        'mode': mode,
        'attempt': attempt,
        if (args != null) 'args': args,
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

  /// باز بودن پورت SOCKS یعنی تونل آماده نیست؛ باید داده واقعاً از WARP رد شود.
  static Future<bool> waitTunnelReady({int timeoutSec = 140}) async {
    final deadline = DateTime.now().add(Duration(seconds: timeoutSec));
    while (DateTime.now().isBefore(deadline)) {
      final state = await probeWarp();
      if (state == 'on' || state == 'plus') return true;
      if (!await isRunning()) return false;
      await Future.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  /// درخواست trace از داخل SOCKS5 خود Aether؛ مقدار warp= را برمی‌گرداند
  static Future<String?> probeWarp({Duration timeout = const Duration(seconds: 8)}) async {
    Socket? s;
    try {
      s = await Socket.connect('127.0.0.1', socksPort, timeout: const Duration(seconds: 1));
      final it = StreamIterator<List<int>>(s);
      final buf = <int>[];
      Future<List<int>> read(int n) async {
        while (buf.length < n) {
          if (!await it.moveNext().timeout(timeout)) throw const SocketException('closed');
          buf.addAll(it.current);
        }
        final out = buf.sublist(0, n);
        buf.removeRange(0, n);
        return out;
      }

      s.add([5, 1, 0]);
      if ((await read(2))[1] != 0) return null;
      final host = ascii.encode('www.cloudflare.com');
      s.add([5, 1, 0, 3, host.length, ...host, 0, 80]);
      final head = await read(4);
      if (head[1] != 0) return null;
      final alen = head[3] == 1 ? 4 : (head[3] == 4 ? 16 : (await read(1))[0]);
      await read(alen + 2);
      s.add(ascii.encode('GET /cdn-cgi/trace HTTP/1.1\r\n'
          'Host: www.cloudflare.com\r\nConnection: close\r\n\r\n'));
      while (await it.moveNext().timeout(timeout)) {
        buf.addAll(it.current);
      }
      final body = utf8.decode(buf, allowMalformed: true);
      return RegExp(r'^warp=(\w+)', multiLine: true).firstMatch(body)?.group(1);
    } catch (_) {
      return null;
    } finally {
      s?.destroy();
    }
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
