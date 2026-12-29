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

  /// فقط به همان سرور انتخابی دوباره وصل می‌شود؛ هرگز سرور را عوض نمی‌کند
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
        c.alert = null;
        return;
      }
      if (++_fails < 3) return; // قطعی‌های کوتاه نادیده گرفته می‌شوند
      _fails = 0;
      if (_retries >= 2) {
        c.alert = 'سرور انتخابی پاسخ نمی‌دهد';
        c.refresh();
        return;
      }
      _retries++;
      recoveries++;
      notifyListeners();
      c.log(LogKind.connection, 'Smart guard: reconnecting to the same server', LogLevel.warn);
      final mine = c.userToggles;
      await c.disconnect();
      await Future<void>.delayed(const Duration(seconds: 1));
      if (mine != c.userToggles || c.connected || c.connecting) return;
      final err = await c.connect();
      await Future<void>.delayed(const Duration(seconds: 25));
      if (mine == c.userToggles && (err != null || !c.connected)) {
        await c.notifyUser('اتصال به سرور انتخابی برقرار نشد. سرور تغییر نکرده؛ از اپ دوباره وصل شوید.');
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
