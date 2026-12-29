// lib/core/smart.dart — صرفه‌جویی باتری و نگهبان هوشمند اتصال
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'controller.dart';
import 'models.dart';

class SmartGuard extends ChangeNotifier {
  SmartGuard._();
  static final SmartGuard I = SmartGuard._();
  static const _power = MethodChannel('zeus.vpn/power');

  bool saver = false;
  bool guard = true;
  int recoveries = 0;
  Timer? _timer;
  int _fails = 0;
  int _retries = 0;
  bool _working = false;

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      saver = p.getBool('battery_saver') ?? false;
      guard = p.getBool('smart_guard') ?? true;
    } catch (_) {}
    _apply();
  }

  Future<void> setSaver(bool v) => _save('battery_saver', v, () => saver = v);

  Future<void> setGuard(bool v) => _save('smart_guard', v, () => guard = v);

  Future<void> _save(String key, bool v, VoidCallback change) async {
    change();
    _apply();
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(key, v);
    } catch (_) {}
  }

  void _apply() {
    ZeusController.I.batterySaver = saver;
    _timer?.cancel();
    _timer = null;
    _fails = 0;
    if (guard) {
      _timer = Timer.periodic(Duration(seconds: saver ? 180 : 60), (_) => _check());
    }
  }

  /// دو شکست پشت‌سرهم = اتصال مجدد؛ اگر باز هم خراب بود، سریع‌ترین سرور
  Future<void> _check() async {
    final c = ZeusController.I;
    if (_working || !c.connected || c.busy || c.tunnel == TunnelState.checking) return;
    _working = true;
    try {
      final ms = await c.probeTunnel();
      if (!c.connected) return;
      if (ms >= 0) {
        _fails = 0;
        _retries = 0;
        return;
      }
      if (++_fails < 2 || _retries >= 3) return; // حلقهٔ بی‌پایان نه
      _fails = 0;
      _retries++;
      recoveries++;
      notifyListeners();
      c.log(LogKind.connection, 'Smart guard: tunnel dead, reconnecting', LogLevel.warn);
      await c.disconnect();
      await Future<void>.delayed(const Duration(seconds: 1));
      if (_retries >= 2 && c.settings.autoFailover) {
        await c.quickConnect();
      } else {
        await c.connect();
      }
    } catch (e) {
      c.log(LogKind.system, 'Smart guard: $e', LogLevel.warn);
    } finally {
      _working = false;
    }
  }

  Future<bool> batteryUnrestricted() async {
    try {
      return await _power.invokeMethod<bool>('isIgnoring') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestUnrestricted() async {
    try {
      return await _power.invokeMethod<bool>('request') ?? false;
    } catch (_) {
      return false;
    }
  }
}
