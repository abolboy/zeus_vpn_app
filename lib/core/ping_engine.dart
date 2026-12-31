// lib/core/ping_engine.dart — تأخیر واقعی با Sing-box (مستقل از پلاگین)
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';

import 'singbox_core.dart';

const int _basePort = 2900;
const _ch = MethodChannel('zeus.vpn/sbox');

/// یک کانفیگ برای چند سرور: هر سرور پورت محلی خودش را دارد
String buildPingConfig(List<String> uris) {
  final ins = <Map<String, dynamic>>[];
  final outs = <dynamic>[];
  final rules = <Map<String, dynamic>>[];
  for (var i = 0; i < uris.length; i++) {
    final one = jsonDecode(buildSingboxConfig(uris[i])!) as Map<String, dynamic>;
    final out = (one['outbounds'] as List).first as Map<String, dynamic>;
    out['tag'] = 'o$i';
    outs.add(out);
    ins.add({'type': 'mixed', 'tag': 'i$i', 'listen': '127.0.0.1', 'listen_port': _basePort + i});
    rules.add({'inbound': ['i$i'], 'outbound': 'o$i'});
  }
  return jsonEncode({
    'log': {'level': 'error'},
    'dns': {
      'servers': [
        {'type': 'local', 'tag': 'local'}
      ]
    },
    'inbounds': ins,
    'outbounds': outs,
    'route': {'rules': rules, 'final': 'o0', 'default_domain_resolver': 'local'},
  });
}

Future<int> _measure(int port, String url) async {
  final client = HttpClient()
    ..findProxy = ((_) => 'PROXY 127.0.0.1:$port')
    ..connectionTimeout = const Duration(seconds: 8);
  final watch = Stopwatch()..start();
  try {
    Future<int> get() async {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode < 400 ? max(1, watch.elapsedMilliseconds) : -1;
    }

    return await get().timeout(const Duration(seconds: 8), onTimeout: () => -1);
  } catch (_) {
    return -1;
  } finally {
    client.close(force: true);
  }
}

Future<void> _pingQueue = Future<void>.value();

/// نتیجه: لینک → میلی‌ثانیه (یا -1). لینکی که در نقشه نیست سنجیده نشده است.
Future<Map<String, int>> singboxDelays(
  List<String> uris,
  String url, {
  void Function(String error)? onError,
  void Function(String uri, int ms)? onResult,
}) async {
  final list = uris.where((u) => buildSingboxConfig(u) != null).toList();
  final out = <String, int>{};

  Future<void> run(List<String> batch) async {
    String err;
    try {
      err = await _ch.invokeMethod<String>('startPing', {'config': buildPingConfig(batch)}) ?? '';
    } catch (e) {
      onError?.call('$e');
      return;
    }
    if (err.isNotEmpty) {
      // یک لینک خراب کل دسته را رد می‌کند؛ نصف کن تا پیدا شود
      if (batch.length == 1) {
        onError?.call(err);
        return;
      }
      final half = batch.length ~/ 2;
      await run(batch.sublist(0, half));
      await run(batch.sublist(half));
      return;
    }
    // تا پورت باز نشده نسنج، وگرنه همه «بی‌پاسخ» می‌شوند
    for (var t = 0; t < 20; t++) {
      try {
        final s = await Socket.connect('127.0.0.1', _basePort, timeout: const Duration(milliseconds: 500));
        s.destroy();
        break;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    final results = await Future.wait([
      for (var i = 0; i < batch.length; i++)
        _measure(_basePort + i, url).then((ms) {
          onResult?.call(batch[i], ms);
          return ms;
        })
    ]);
    for (var i = 0; i < batch.length; i++) {
      out[batch[i]] = results[i];
    }
  }

  // دو سنجش هم‌زمان پردازهٔ همدیگر را می‌کشتند
  final before = _pingQueue;
  final done = Completer<void>();
  _pingQueue = done.future;
  await before;
  try {
    for (var i = 0; i < list.length; i += 16) {
      await run(list.sublist(i, min(i + 16, list.length)));
    }
  } finally {
    try {
      await _ch.invokeMethod('stopPing');
    } catch (_) {}
    done.complete();
  }
  return out;
}
