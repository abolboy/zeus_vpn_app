import '../core/prefs.dart';
import '../core/vpn_engine.dart';
import 'wireguard.dart';
// lib/core/controller.dart — منطق مرکزی ZEUS (اتصال، اشتراک، پینگ حرفه‌ای، تست سرعت، WARP، لاگ)
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_v2ray_client/flutter_v2ray.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../warp.dart';
import 'config_builder.dart';
import 'clash_import.dart';
import 'free_servers.dart';
import 'iran_apps.dart';
import 'models.dart';
import 'singbox_core.dart';
import 'ping_engine.dart';
import 'singbox_import.dart';
import 'aether_bridge.dart';
import 'updater.dart';

const String kPingUrl = 'https://www.gstatic.com/generate_204';
const String kSpeedDownUrl = 'https://speed.cloudflare.com/__down?bytes=30000000';
const String kSpeedUpUrl = 'https://speed.cloudflare.com/__up';
const List<String> kIpUrls = [
  'https://api.ipify.org?format=text',
  'https://icanhazip.com',
  'https://ifconfig.me/ip',
];

enum ConnState { disconnected, connecting, connected, disconnecting }

/// وضعیت واقعی تونل بعد از این‌که سرویس VPN بالا آمد
enum TunnelState { idle, checking, ok, failed }

/// فازهای تست سرعت حرفه‌ای (پینگ → دانلود → آپلود → نتیجه)
enum SpeedPhase { idle, ping, download, upload, done, failed }

/// خطای خوانا برای فازهای تست سرعت
class SpeedFail implements Exception {
  final String message;
  const SpeedFail(this.message);
  @override
  String toString() => message;
}

class ZeusController extends ChangeNotifier {
  // ───────── singleton ─────────
  static final ZeusController I = ZeusController._();
  ZeusController._();

  // ───────── deps ─────────
  late final V2ray _v2ray = V2ray(onStatusChanged: _onStatus);
  static const MethodChannel _statsNotif = MethodChannel('zeus.vpn/stats_notification');
  DateTime? _lastNotifPush;
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 30),
  ));
  /// Dio که از پروکسی محلی HTTP هسته رد می‌شود (برای تست سرعت/IP در حالت متصل)
  late final Dio _proxyDio = _makeProxyDio();

  // ───────── state ─────────
  bool ready = false;
  bool booted = false;
  ConnState conn = ConnState.disconnected;
  TunnelState tunnel = TunnelState.idle;
  VpnEngine engine = VpnEngine.xray;
  bool singboxNative = false;
  bool _nativeSboxActive = false;
  bool _aetherActive = false;
  bool _sboxActive = false;
  String? engineNote; // وقتی Sing-box نتوانست و Xray وصل کرد
  bool _forceWarpWg = false;
  bool _aetherFallbackTried = false;
  bool busy = false;
  bool _uiPaused = false;

  List<SubRecord> subs = [];
  List<ServerNode> nodes = [];
  String? selUri;
  final Patt patt = Patt();
  final AppSettings settings = AppSettings();
  WarpConfig? warp;
  bool warpOn = false;

  bool loadingSubs = false;
  bool pinging = false;
  /// سرورهایی که همین لحظه در حال سنجش‌اند (برای نشانگر «سنجش…» در لیست)
  final Set<String> pingingUris = {};
  /// شمارندهٔ پیشرفت «پینگ همه» برای نوار پیشرفت
  int pingDone = 0;
  int pingTotal = 0;

  // ── تست سرعت حرفه‌ای ──
  SpeedPhase speedPhase = SpeedPhase.idle;
  double speedProgress = 0; // ۰..۱ در فاز جاری
  double speedTtfbMs = -1; // پینگ سرور تست (میانهٔ ۳ نمونه)
  double speedDownMbps = 0;
  double speedUpMbps = 0; // ۰ یعنی آپلود سنجیده نشد
  double speedLiveMbps = 0; // سرعت لحظه‌ای برای نمایش زنده
  final List<double> speedSamples = []; // نمونه‌های لحظه‌ای برای نمودار زنده
  String speedResult = '';
  /// علت خوانای شکست آخرین تست سرعت (خالی = بدون خطا)
  String speedError = '';
  bool _speedBusy = false;
  Uint8List? _upBuf;

  bool get testingSpeed =>
      speedPhase == SpeedPhase.ping ||
      speedPhase == SpeedPhase.download ||
      speedPhase == SpeedPhase.upload;

  // traffic
  int upSpeed = 0, downSpeed = 0; // B/s
  int upTotal = 0, downTotal = 0; // bytes
  String duration = '00:00:00';
  final List<int> downHistory = List.filled(40, 0, growable: true);
  final List<int> upHistory = List.filled(40, 0, growable: true);
  String publicIp = '--';
  DateTime? connectedAt;
  // ✅ C1: سرعت از اختلاف حجم محاسبه می‌شود (فیلد سرعت پلاگین صفر می‌دهد)
  DateTime? _lastStatAt;
  int _lastUpTotal = 0, _lastDownTotal = 0;

  // logs
  final List<LogEntry> logs = [];
  static const int _maxLogs = 400;

  int _syncGen = 0;
  int _connGen = 0; // برای لغو پروب‌های اتصال قبلی
  Timer? _connectTimeout;
  bool _stopping = false; // بعد از «قطع» دستی، رویدادهای دیرهنگام هسته نادیده گرفته می‌شوند
  Timer? _stopGrace;
  CancelToken? _speedToken;
  int _attempt = 0; // هر قطع/اتصال تازه، تلاش قبلی را باطل می‌کند
  bool _warpAutoTried = false; // چرخش خودکار endpoint فقط یک‌بار در هر اتصال

  // ───────── derived ─────────
  bool get connected => conn == ConnState.connected;
  bool get connecting => conn == ConnState.connecting;
  /// اتصال واقعاً کار می‌کند (سرویس بالا + تونل تأیید شده)
  bool get online => connected && tunnel == TunnelState.ok;
  bool get warpReady => warpOn && (warp?.isValid ?? false);
  ServerNode? get selected {
    final uri = selUri;
    if (uri == null) return null;
    for (final n in nodes) {
      if (n.rawUri == uri) return n;
    }
    return null;
  }
  int get countryCount => nodes.map((n) => n.flag).toSet().length;
  int get avgPing {
    final ok = nodes.where((n) => n.pingMs >= 0).map((n) => n.pingMs).toList();
    if (ok.isEmpty) return -1;
    return ok.reduce((a, b) => a + b) ~/ ok.length;
  }

  ConfigBuilder get _builder => ConfigBuilder(
        patt: patt,
        warp: warp,
        // فقط Hybrid ترافیک سرور را از داخل WARP می‌فرستد.
        // Xray/Sing-box خالص نباید با روشن بودن سوییچ WARP بشکند.
        // WARP-only از buildWarpOnly() می‌آید و به این فلگ وابسته نیست.
        warpOn: engine == VpnEngine.hybrid,
        warpMtu: settings.warpMtu,
        chainUri: settings.chainUri.isEmpty ? null : settings.chainUri,
      );

  // ───────── boot ─────────
  Future<void> boot() async {
    if (booted) return;
    booted = true;
    try { engine = await ZeusPrefs.getEngine();
      } catch (_) {}
    final p = await SharedPreferences.getInstance();
    _loadPrefs(p);
    await _seedFreeSubs(p);
    log(LogKind.system, 'ZEUS starting…');
    await _initCore();
    await _detectRunningTunnel();
    if (settings.autoConnect && !connected && !connecting &&
        (selUri != null || warpReady || engine == VpnEngine.wireguard)) {
      unawaited(connect());
    }
    if (subs.isNotEmpty) unawaited(syncAll());
    // بررسی بی‌صدای نسخهٔ جدید (چند ثانیه بعد، تا شروع اپ کند نشود)
    Future.delayed(const Duration(seconds: 6), () => checkUpdate());
  }

  /// اشتراک‌های داخلی («سرورهای رایگان») را یک‌بار به‌ازای هر آدرس اضافه می‌کند؛
  /// اگر کاربر حذفشان کند دوباره اضافه نمی‌شوند.
  Future<void> _seedFreeSubs(SharedPreferences p) async {
    // اشتراک داخلیِ بازنشسته («سرورهای رایگان» نسخه‌های قبلی) از لیست کاربر پاک می‌شود
    final before0 = subs.length;
    subs.removeWhere((s) => kRetiredFreeSubscriptions.contains(s.url) && !kFreeSubscriptions.contains(s.url));
    if (subs.length != before0) {
      nodes = [for (final n in nodes) if (n.subTag == 'M') n];
      if (selUri != null && !nodes.any((n) => n.rawUri == selUri)) {
        selUri = null;
        await _saveSel();
      }
      await _saveSubs();
      await _saveNodes();
      await p.remove('free_seeded_urls');
      log(LogKind.system, 'Retired built-in free subscription removed (manual links kept)');
    }
    if (kFreeSubscriptions.isEmpty) return;
    final seeded = (p.getStringList('free_seeded_urls') ?? <String>[]).toSet();
    final before = seeded.length;
    var added = false;
    for (final u in kFreeSubscriptions) {
      if (seeded.contains(u)) continue;
      seeded.add(u);
      if (!subs.any((s) => s.url == u)) {
        subs.add(SubRecord(url: u, name: kFreeSubName));
        added = true;
      }
    }
    if (seeded.length != before) await p.setStringList('free_seeded_urls', seeded.toList());
    if (added) {
      await _saveSubs();
      log(LogKind.system, 'Built-in free subscription added');
    }
  }

  Future<void> _initCore() async {
    try {
      await _v2ray.initialize(
        notificationIconResourceType: 'mipmap',
        notificationIconResourceName: 'ic_launcher',
      );
      ready = true;
      log(LogKind.core, 'Xray core initialized');
    } catch (e) {
      ready = false;
      log(LogKind.core, 'Core init failed: $e', LogLevel.error);
    }
    notifyListeners();
  }

  void _loadPrefs(SharedPreferences p) {
    try {
      final rawSubs = p.getString('subs_v2');
      if (rawSubs != null) {
        subs = (jsonDecode(rawSubs) as List).map(SubRecord.fromJson).whereType<SubRecord>().toList();
      } else {
        subs = (p.getStringList('subs') ?? []).map((u) => SubRecord(url: u)).toList();
      }
    } catch (e) {
      // داده‌ٔ خراب نباید جلوی بالا آمدن اپ را بگیرد
      subs = [];
      log(LogKind.system, 'Subs load error: $e', LogLevel.warn);
    }
    selUri = p.getString('sel');
    warpOn = p.getBool('warp_on') ?? false;
    warp = WarpConfig.tryDecode(p.getString('warp_json'));
    try {
      final pj = p.getString('patt_json');
      if (pj != null) patt.loadJson(jsonDecode(pj) as Map);
      patt.dropHiddenOverrides();
      if (!(p.getBool('smooth_v1') ?? false)) {
        patt.mux = false;
        patt.blockQuic = true;
        patt.logLevel = 'warning';
        p.setString('patt_json', jsonEncode(patt.toJson()));
        p.setBool('smooth_v1', true);
      }
      final sj = p.getString('settings_json');
      if (sj != null) settings.loadJson(jsonDecode(sj) as Map);
      final nc = p.getString('nodes_cache');
      if (nc != null) {
        nodes = (jsonDecode(nc) as List)
            .map((e) => ServerNode.fromJson(e as Map))
            .whereType<ServerNode>()
            .toList();
        // ✅ پینگ جلسهٔ قبل معتبر نیست؛ تا سنجش مجدد «تست‌نشده» نمایش داده شود
        for (final n in nodes) {
          n.pingMs = -2;
        }
      }
    } catch (e) {
      log(LogKind.system, 'Prefs load error: $e', LogLevel.warn);
    }
  }

  Future<SharedPreferences> get _p => SharedPreferences.getInstance();
  Future<void> savePatt() async => (await _p).setString('patt_json', jsonEncode(patt.toJson()));
  Future<void> saveSettings() async => (await _p).setString('settings_json', jsonEncode(settings.toJson()));
  Future<void> _saveSubs() async =>
      (await _p).setString('subs_v2', jsonEncode(subs.map((s) => s.toJson()).toList()));
  Future<void> _saveNodes() async =>
      (await _p).setString('nodes_cache', jsonEncode(nodes.map((n) => n.toJson()).toList()));
  Future<void> _saveSel() async {
    final p = await _p;
    selUri == null ? await p.remove('sel') : await p.setString('sel', selUri!);
  }
  Future<void> saveWarp() async {
    final p = await _p;
    await p.setBool('warp_on', warpOn);
    await p.setString('warp_json', warp?.encode() ?? '');
  }

  /// برای صفحاتی که فیلدهای patt/settings را مستقیم تغییر می‌دهند
  bool batterySaver = false;
  String? alert; // هشدار داخل اعلان
  int userToggles = 0; // شمارندهٔ کارهای دستی کاربر

  Future<void> notifyUser(String text) async {
    try {
      await _statsNotif.invokeMethod('update', {'title': 'ZEUS VPN', 'body': text});
    } catch (_) {}
  }
  int _statTick = 0;

  /// تأخیر تونل فعال؛ منفی = خراب. برای Sing-box بومی قابل سنجش نیست
  Future<int> probeTunnel() async {
    if (_nativeSboxActive) return 0;
    return _v2ray
        .getConnectedServerDelay(url: pingUrl)
        .timeout(const Duration(seconds: 8), onTimeout: () => -1);
  }

  void setUiPaused(bool v) {
    final resumed = _uiPaused && !v;
    _uiPaused = v;
    if (resumed) notifyListeners();
    if (v) {
      upSpeed = 0;
      downSpeed = 0;
    }
  }

  void refresh() => notifyListeners();

  // ───────── logs ─────────
  void log(LogKind kind, String text, [LogLevel level = LogLevel.info]) {
    if (!settings.saveLogs && level == LogLevel.info) return;
    logs.insert(0, LogEntry(kind, level, text));
    if (logs.length > _maxLogs) logs.removeRange(_maxLogs, logs.length);
    notifyListeners();
  }

  void clearLogs() {
    logs.clear();
    notifyListeners();
  }

  String exportLogs() =>
      logs.reversed.map((l) => '[${l.timeText}] [${l.levelText}] [${l.kind.name}] ${l.text}').join('\n');

  // ───────── status from core ─────────

  String _fmtNotifBps(int bps) {
    if (bps < 1024) return '$bps B/s';
    if (bps < 1024 * 1024) return '${(bps / 1024).toStringAsFixed(1)} KB/s';
    return '${(bps / (1024 * 1024)).toStringAsFixed(2)} MB/s';
  }

  String _fmtNotifBytes(int b) {
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    if (b < 1024 * 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  void _pushStatsNotification() {
    if (!settings.notifications || !connected) return;
    final now = DateTime.now();
    if (_lastNotifPush != null && now.difference(_lastNotifPush!).inMilliseconds < 1000) return;
    _lastNotifPush = now;
    final name = selected?.displayName ?? (warpReady ? 'WARP' : 'Connected');
    final eng = engine.short;
    final tunnelTag = switch (tunnel) {
      TunnelState.ok => '●',
      TunnelState.failed => '✕',
      TunnelState.checking => '…',
      _ => '○',
    };
    final body =
        '↓ ' + _fmtNotifBps(downSpeed) + '   ↑ ' + _fmtNotifBps(upSpeed) + '\n'
        'Σ ↓ ' + _fmtNotifBytes(downTotal) + '  ↑ ' + _fmtNotifBytes(upTotal)
        + '  •  ' + duration + '  ' + tunnelTag
        + (alert == null ? '' : '\n⚠ ' + alert!);
    final title = 'ZEUS · ' + eng + ' · ' + name;
    _statsNotif.invokeMethod('update', {
      'title': title,
      'body': body,
    }).catchError((_) => null);
  }

  void _clearStatsNotification() {
    _lastNotifPush = null;
    _statsNotif.invokeMethod('clear').catchError((_) => null);
  }

  void _onStatus(V2RayStatus s) {
    final st = s.state.toUpperCase();
    // بعد از «قطع» دستی، رویدادهای دیرهنگامِ CONNECTING/CONNECTED از هسته نباید صفحه را دوباره به
    // «در حال اتصال» ببرند (علت رفتار «انگار دوباره وصل می‌شود، بعد خطا می‌دهد»)
    if (_stopping && (st == 'CONNECTED' || st == 'CONNECTING' || st == 'CONNECT')) return;
    final prev = conn;
    if (st == 'CONNECTED') {
      conn = ConnState.connected;
    } else if (st == 'CONNECTING' || st == 'CONNECT') {
      conn = ConnState.connecting;
    } else {
      conn = ConnState.disconnected;
    }
    if (conn == ConnState.connected && prev != ConnState.connected) {
      _connectTimeout?.cancel();
      connectedAt = DateTime.now();
      log(LogKind.connection, 'VPN service up — verifying tunnel…');
      _verifyTunnel(++_connGen); // به‌جای اعتماد به CONNECTED، تونل را واقعاً تست کن
    }
    if (conn == ConnState.disconnected && prev != ConnState.disconnected) {
      _connectTimeout?.cancel();
      _connGen++;
      _resetTraffic();
      _clearStatsNotification();
      if (prev == ConnState.connected && !_stopping) {
        unawaited(SingboxCore.stop());
        unawaited(AetherBridge.stop().catchError((_) {}));
        _sboxActive = false;
        _aetherActive = false;
      }
      log(LogKind.connection, 'Disconnected');
    }

    upTotal = s.upload;
    downTotal = s.download;

    // ✅ C1: سرعت = اختلاف حجم ÷ بازهٔ زمانی (مستقل از فیلد سرعت پلاگین)
    final now = DateTime.now();
    if (connected && _lastStatAt != null) {
      final dt = now.difference(_lastStatAt!).inMilliseconds;
      if (dt >= 400) {
        final du = s.upload - _lastUpTotal;
        final dd = s.download - _lastDownTotal;
        if (du >= 0 && dd >= 0) {
          upSpeed = (du * 1000 / dt).round();
          downSpeed = (dd * 1000 / dt).round();
        }
        _lastStatAt = now;
        _lastUpTotal = s.upload;
        _lastDownTotal = s.download;
      }
    } else {
      _lastStatAt = now;
      _lastUpTotal = s.upload;
      _lastDownTotal = s.download;
      upSpeed = s.uploadSpeed;
      downSpeed = s.downloadSpeed;
    }

    duration = connected ? s.duration : '00:00:00';
    if (connected) {
      downHistory
        ..add(downSpeed)
        ..removeAt(0);
      upHistory
        ..add(upSpeed)
        ..removeAt(0);
      // پس‌زمینه: بدون بازسازی UI؛ در حالت کم‌مصرف اعلان هر چند تیک یک‌بار
      _statTick++;
      if (!batterySaver || !_uiPaused || _statTick % 5 == 0) _pushStatsNotification();
      if (!_uiPaused) notifyListeners();
    } else if (!_uiPaused) {
      // قطع: فقط وقتی مقدار عوض شده UI را بیدار کن (باتری)
      upSpeed = 0;
      downSpeed = 0;
      notifyListeners();
    }
  }

  /// چند بار از داخل تونل به اینترنت می‌زند؛ موفق شد → IP را می‌گیرد
  Future<void> _verifyTunnel(int gen) async {
    tunnel = TunnelState.checking;
    notifyListeners();
    final base = upTotal + downTotal;
    final warpPath = _aetherActive ||
        engine == VpnEngine.hybrid ||
        (warpReady && (settings.warpMode == 'only' || engine == VpnEngine.wireguard));
    final tries = warpPath ? 14 : 6;
    final gapMs = warpPath ? 800 : 600;

    Future<bool> confirmViaProxy() async {
      if (_aetherActive) {
        // مسیر WARP فقط وقتی سالم است که Cloudflare خودش warp=on گزارش کند
        try {
          final r = await _proxyDio.get<String>(
              'https://www.cloudflare.com/cdn-cgi/trace',
              options: Options(responseType: ResponseType.plain));
          if (gen != _connGen || !connected) return false;
          final body = r.data ?? '';
          final warpState =
              RegExp(r'^warp=(\w+)', multiLine: true).firstMatch(body)?.group(1);
          final ip = RegExp(r'^ip=(\S+)', multiLine: true).firstMatch(body)?.group(1);
          log(LogKind.connection, 'Trace: warp=$warpState ip=$ip');
          if ((warpState != 'on' && warpState != 'plus') || ip == null) return false;
          publicIp = ip;
          notifyListeners();
          return true;
        } catch (e) {
          log(LogKind.connection, 'Trace failed: $e', LogLevel.warn);
          return false;
        }
      }
      for (final url in kIpUrls) {
        if (gen != _connGen || !connected) return false;
        final ip = await _tryIp(_proxyDio, url);
        if (ip != null && ip.isNotEmpty && ip != '--') {
          publicIp = ip;
          log(LogKind.connection, 'Public IP (via tunnel): $ip');
          notifyListeners();
          return true;
        }
      }
      return false;
    }

    for (var i = 0; i < tries; i++) {
      if (gen != _connGen || !connected) return;
      try {
        final d = await _v2ray
            .getConnectedServerDelay(url: pingUrl)
            .timeout(Duration(seconds: warpPath ? 8 : 5));
        if (gen != _connGen || !connected) return;
        if (d >= 0) {
          final okIp = await confirmViaProxy();
          if (gen != _connGen || !connected) return;
          if (okIp) {
            log(LogKind.connection, 'Tunnel OK (probe ${d}ms + IP)');
            tunnel = TunnelState.ok;
            notifyListeners();
            return;
          }
          log(LogKind.connection, 'probe ok but IP not via tunnel', LogLevel.warn);
        }
      } catch (e) {
        log(LogKind.connection, 'probe try ${i + 1}: $e', LogLevel.warn);
      }
      final grew = (upTotal + downTotal) - base;
      if (grew > 4096) {
        final okIp = await confirmViaProxy();
        if (gen != _connGen || !connected) return;
        if (okIp) {
          log(LogKind.connection,
              'Tunnel OK (traffic +${(grew / 1024).toStringAsFixed(1)} KB + IP)');
          tunnel = TunnelState.ok;
          notifyListeners();
          return;
        }
      }
      await Future.delayed(Duration(milliseconds: gapMs));
    }
    if (gen != _connGen || !connected) return;
    log(LogKind.connection, 'Tunnel verification failed (no proxy IP)', LogLevel.warn);
    if (_aetherActive) {
      log(LogKind.core, 'Aether log: ${await AetherBridge.lastError()}', LogLevel.warn);
    }
    tunnel = TunnelState.failed;
    publicIp = '--';
    notifyListeners();

    if (_aetherActive && warpReady && warp != null && !_aetherFallbackTried) {
      _aetherFallbackTried = true;
      log(LogKind.core, 'Aether path failed real IP check — fallback Xray WireGuard WARP');
      try {
        await AetherBridge.stop();
      } catch (_) {}
      _aetherActive = false;
      try {
        final asked = userToggles;
        await disconnect();
        await Future.delayed(const Duration(milliseconds: 500));
        if (asked != userToggles) return;
        _forceWarpWg = true;
        await connect();
      } catch (e) {
        log(LogKind.core, 'WG fallback error: $e', LogLevel.warn);
        _forceWarpWg = false;
      }
      return;
    }

    final warpOnlyNow = warpReady &&
        (selUri == null || settings.warpMode == 'only' || engine == VpnEngine.wireguard || engine == VpnEngine.hybrid);
    if (warpOnlyNow && settings.warpAutoFix && !_warpAutoTried && warp != null && connected) {
      _warpAutoTried = true;
      final asked = userToggles;
      final next = nextWarpEndpoint(warp!.endpoint);
      log(LogKind.core, 'WARP autofix: rotate endpoint ' + warp!.endpoint + ' → ' + next);
      warp = warp!.copyWith(endpoint: next);
      await saveWarp();
      try {
        await disconnect();
        await Future.delayed(const Duration(milliseconds: 400));
        if (asked == userToggles) await connect();
      } catch (e) {
        log(LogKind.core, 'WARP autofix reconnect error: $e', LogLevel.warn);
      }
    }
  }

  /// تست دستی مجدد تونل (برای دکمهٔ «بررسی مجدد» در صفحهٔ خانه)
  Future<void> recheckTunnel() async {
    if (!connected) return;
    await _verifyTunnel(++_connGen);
  }

  void _resetTraffic() {
    upSpeed = downSpeed = upTotal = downTotal = 0;
    _lastStatAt = null;
    _lastUpTotal = _lastDownTotal = 0;
    duration = '00:00:00';
    speedPhase = SpeedPhase.idle;
    speedProgress = 0;
    speedTtfbMs = -1;
    speedDownMbps = speedUpMbps = speedLiveMbps = 0;
    speedSamples.clear();
    speedResult = '';
    speedError = '';
    publicIp = '--';
    connectedAt = null;
    tunnel = TunnelState.idle;
    for (var i = 0; i < downHistory.length; i++) {
      downHistory[i] = 0;
      upHistory[i] = 0;
    }
  }

  // ───────── connect / disconnect ─────────
  List<String>? _blockedAppsForVpn() {
    final set = <String>{...settings.bypassApps};
    if (settings.autoBypassIranApps) set.addAll(kIranAppPackages);
    // Aether یک پردازهٔ فرزند با همان UID اپ است؛ اگر خود اپ از VPN مستثنی نشود،
    // ترافیک WARP دوباره وارد TUN می‌شود و حلقه می‌سازد.
    if (_aetherActive || _sboxActive) set.add('ir.zeus.zeus_vpn');
    if (set.isEmpty) return null;
    return set.toList();
  }

  Future<String?> toggle() async {
    if (busy && !connecting) return 'لطفاً صبر کنید…';
    if (!ready) {
      await _initCore();
      if (!ready) return 'هستهٔ اتصال آماده نیست — اپ را یک‌بار ببند و باز کن';
    }
    userToggles++;
    alert = null;
    _warpAutoTried = false;
    // باز یا بست: هر وضعیت فعال → قطع فوری
    if (connected || connecting || conn == ConnState.disconnecting) {
      await disconnect();
      return null;
    }
    _failoverTries = 0;
    _failoverTried.clear();
    return connect();
  }

  
  Future<void> setEngine(VpnEngine e) async {
    engine = e;
    await ZeusPrefs.setEngine(e);
    notifyListeners();
    log(LogKind.system, 'Engine → ${e.short}');
  }

Future<String?> connect() async {
    // حالت «فقط WARP»: با فعال بودن WARP و انتخاب کاربر، اتصال مستقیم WARP برقرار می‌شود
    // (بدون سرور). اگر سروری انتخاب نشده باشد هم WARP تنها گزینه است.
    var warpOnly = warpReady && (selUri == null || settings.warpMode == 'only');
    if (selUri == null && !warpReady && engine != VpnEngine.wireguard) return 'اول یک سرور انتخاب کنید';
    busy = true;
    final mine = ++_attempt;
    _stopping = false;
    _stopGrace?.cancel();
    // UI فوری: دکمه و رینگ بلافاصله «در حال اتصال» شوند
    conn = ConnState.connecting;
    tunnel = TunnelState.idle;
    publicIp = '…';
    notifyListeners();
    try {
      // اگر کاربر موتور WARP را انتخاب کرده → فقط WARP
      try {
        final eng = engine;
        try {
          engine = await ZeusPrefs.getEngine();
        } catch (_) {}
        if (engine == VpnEngine.wireguard) {
          // Aether کلید خودش را می‌سازد؛ ثبت‌نام فقط وقتی Aether نیست لازم است
          if (!warpReady && !await AetherBridge.ensureBinary()) {
            log(LogKind.system, 'WARP not registered — auto register…');
            final regErr = await warpRegister(duringConnect: true);
            busy = true;
            if (mine != _attempt) return null;
            if (regErr != null || !warpReady) {
              busy = false;
              conn = ConnState.disconnected;
              notifyListeners();
              return regErr ?? 'ثبت خودکار WARP ناموفق بود';
            }
          }
          settings.warpMode = 'only';
          warpOnly = true; // مهم: قبل از این خط warpOnly با mode قدیمی محاسبه شده بود
        } else if (engine == VpnEngine.hybrid) {
          if (!warpReady) {
            busy = false;
            conn = ConnState.disconnected;
            notifyListeners();
            return 'موتور ترکیبی: اول WARP را ثبت کنید';
          }
          if (selUri == null) {
            busy = false;
            conn = ConnState.disconnected;
            notifyListeners();
            return 'موتور ترکیبی: یک سرور از تب سرورها انتخاب کنید';
          }
          // سرور + عبور از داخل WARP (نه WARP-only)
          settings.warpMode = 'chain';
          warpOnly = false;
          if (!warpOn) {
            warpOn = true;
            await saveWarp();
          }
        } else {
          // Xray / Sing-box: فقط سرور — بدون WARP-only و بدون dialerProxy=warp
          warpOnly = false;
          if (engine == VpnEngine.singbox && selUri == null) {
            busy = false;
            conn = ConnState.disconnected;
            notifyListeners();
            return 'موتور Sing-box: یک سرور انتخاب کنید';
          }
          if (engine == VpnEngine.xray && selUri == null) {
            busy = false;
            conn = ConnState.disconnected;
            notifyListeners();
            return 'موتور Xray: یک سرور انتخاب کنید';
          }
          // mode فقط برای Hybrid معنا دارد؛ برای Xray پاک نگه می‌داریم
          if (settings.warpMode == 'only') {
            settings.warpMode = 'chain';
          }
          if (engine == VpnEngine.singbox) {
            log(LogKind.core, 'Sing-box profile: using embedded core for URI protocols');
          }
          log(LogKind.core, 'Engine ' + engine.short + ': pure server path (WARP dialer off)');
        }
      } catch (_) {}
      final ok = await _v2ray.requestPermission();
      if (!ok) throw Exception('مجوز VPN داده نشد');
      if (mine != _attempt) return null;

      // WARP: endpoint را همیشه به host:port و ترجیحاً IP نرمال کن
      if ((warpOnly || engine == VpnEngine.hybrid) && warp != null) {
        var ep = normalizeWarpEndpoint(warp!.endpoint);
        if (ep.startsWith('engage.') || ep.contains('cloudflareclient.com') || !ep.contains(':')) {
          ep = nextWarpEndpoint(ep);
        }
        if (ep != warp!.endpoint) {
          warp = warp!.copyWith(endpoint: ep);
          await saveWarp();
          log(LogKind.core, 'WARP endpoint → ' + ep + ' (normalized)');
        }
        log(LogKind.connection, 'WARP-only via ' + warp!.endpoint);
      }

      
            if (warpOnly && !_forceWarpWg) {
        log(LogKind.core, 'WARP path: Aether MASQUE H2+dual (Iran-safe)');
        final ensured = await AetherBridge.ensureBinary();
        if (!ensured) {
          log(LogKind.core, 'Aether binary missing - fallback Xray WireGuard', LogLevel.warn);
          _aetherActive = false;
        } else {
          await AetherBridge.stop();
          _aetherActive = false;
          if (await AetherBridge.portBusy()) {
            log(LogKind.core,
                'Port 1819 is already in use (old Aether or another app). Force-stop it and retry.',
                LogLevel.warn);
          } else {
            final prefs = await SharedPreferences.getInstance();
            // حالتی که دفعهٔ قبل وصل شد، اول امتحان می‌شود
            final last = (prefs.getInt('aether_mode') ?? 0).clamp(0, 2).toInt();
            // تنظیم دستی کاربر (اگر ذخیره شده) قبل از حالت خودکار امتحان می‌شود
            final custom = prefs.getStringList('aether_args');
            final order = <int>{if (custom != null) -1, last, 0, 1, 2};
            for (final attempt in order) {
              if (mine != _attempt) break;
              final sw = Stopwatch()..start();
              final aok = await AetherBridge.start(
                  mode: 'h2',
                  attempt: attempt < 0 ? 0 : attempt,
                  args: attempt < 0 ? ['--bind', '127.0.0.1:${AetherBridge.socksPort}', ...custom!] : null);
              if (aok) {
                log(LogKind.core, 'Aether attempt ${attempt + 1}; searching for gateway (up to 2-3 min)');
                if (await AetherBridge.waitTunnelReady(timeoutSec: attempt < 0 || attempt == 2 ? 150 : 45)) {
                  _aetherActive = true;
                  if (attempt >= 0) await prefs.setInt('aether_mode', attempt);
                  log(LogKind.core,
                      'Aether ready (warp=on) mode=$attempt in ${sw.elapsed.inSeconds}s');
                  break;
                }
              }
              log(LogKind.core,
                  'Aether attempt ${attempt + 1} failed: ${await AetherBridge.lastError()}',
                  LogLevel.warn);
              await AetherBridge.stop();
            }
            if (!_aetherActive) {
              log(LogKind.core, 'Aether unavailable — Xray WG fallback', LogLevel.warn);
            }
          }
        }
      }

      if (mine != _attempt) {
        if (_aetherActive) await AetherBridge.stop();
        _aetherActive = false;
        return null;
      }
      // Sing-box: پروسهٔ جدا روی SOCKS محلی؛ Xray فقط TUN و مسیریابی را انجام می‌دهد
      _sboxActive = false;
      engineNote = null;
      if (!warpOnly && selUri != null && (engine == VpnEngine.singbox || isSingboxOnly(selUri!))) {
        final sbox = buildSingboxConfig(selUri!);
        if (sbox != null) {
          final err = await SingboxCore.start(sbox);
          if (mine != _attempt) {
            await SingboxCore.stop();
            return null;
          }
          if (err != null) throw Exception('Sing-box: $err');
          _sboxActive = true;
          log(LogKind.core, 'Sing-box core started');
        } else if (isSingboxOnly(selUri!)) {
          throw Exception('این لینک Hysteria2/TUIC کامل نیست');
        } else {
          engineNote = 'Sing-box این لینک (مثلاً XHTTP) را پشتیبانی نمی‌کند؛ با Xray وصل شد';
          log(LogKind.core, 'Sing-box does not support this link — using Xray', LogLevel.warn);
        }
      }
      if (warpOnly && !_aetherActive && !warpReady) {
        throw Exception('Aether وصل نشد و کلید WARP هم ثبت نشده؛ لاگ‌ها را ببینید');
      }
      final cfg = warpOnly
          ? (_aetherActive
              ? _builder.buildAetherSocks(port: AetherBridge.socksPort)
              : _builder.buildWarpOnly())
          : (_sboxActive ? _builder.buildLocalSocks(kSingboxPort) : _builder.build(selUri!));
      final remark = warpOnly
          ? ('ZEUS · WARP · ' + engine.short)
          : ('ZEUS · ' + (engineNote != null ? 'XRAY' : engine.short) + ' · ' + (selected?.displayName ?? 'Connected'));
      conn = ConnState.connecting;
      tunnel = TunnelState.idle;
      notifyListeners();
      log(LogKind.connection, 'Connecting to ' + remark + ' · engine=' + engine.short);
      if (engine == VpnEngine.hybrid) {
        log(LogKind.core, 'Hybrid: server via WARP dialerProxy');
        log(LogKind.connection, 'Hybrid routing: proxy → sockopt.dialerProxy=warp');
      }
      if (warpOnly && selUri != null) {
        log(LogKind.connection, 'WARP-only mode: selected server is bypassed');
      }
      final feats = [
        if (patt.frag != 'none') 'fragment',
        if (warpReady) 'warp',
        if (patt.mux) 'mux',
      ].join(' ');
      log(LogKind.core, 'Loading config${feats.isEmpty ? '' : ' ($feats)'}');
      await _v2ray.startV2Ray(
        remark: remark,
        config: jsonEncode(cfg),
        proxyOnly: false,
        // برنامه‌های مستثنی از VPN (Per-app routing)
        blockedApps: _blockedAppsForVpn(),
        notificationDisconnectButtonName: 'قطع اتصال',
      );
      if (mine != _attempt) {
        await _v2ray.stopV2Ray();
        return null;
      }
      _connectTimeout?.cancel();
      _connectTimeout = Timer(Duration(seconds: warpOnly ? 55 : 20), () async {
        if (conn == ConnState.connecting) {
          log(LogKind.connection, 'Connect timeout', LogLevel.error);
          await disconnect();
        }
      });
      return null;
    } catch (e) {
      if (mine != _attempt) return null;
      await SingboxCore.stop();
      await AetherBridge.stop();
      _sboxActive = false;
      _aetherActive = false;
      conn = ConnState.disconnected;
      log(LogKind.connection, 'Connect failed: $e', LogLevel.error);
      return 'اتصال ناموفق: $e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _forceWarpWg = false;
    _aetherFallbackTried = false;
    _connectTimeout?.cancel();
    _stopping = true;
    _stopGrace?.cancel();
    _speedToken?.cancel();
    _connGen++; // باطل کردن verify/failover در جریان
    _attempt++;
    busy = true;
    conn = ConnState.disconnecting;
    tunnel = TunnelState.idle;
    publicIp = '--';
    notifyListeners();
    try {
      await SingboxCore.stop();
      _sboxActive = false;
      try { await AetherBridge.stop(); } catch (_) {} // حتی وسط جستجوی gateway
      _aetherActive = false;
      _nativeSboxActive = false;
      await _v2ray.stopV2Ray();
    } catch (e) {
      log(LogKind.core, 'Stop error: $e', LogLevel.warn);
    }
    // رویدادهای دیرهنگام CONNECT از هسته را کوتاه نادیده بگیر
    _stopGrace = Timer(const Duration(seconds: 3), () {
      _stopping = false;
    });
    conn = ConnState.disconnected;
    tunnel = TunnelState.idle;
    _resetTraffic();
    _clearStatsNotification();
    busy = false;
    log(LogKind.connection, 'Disconnected (user/system)');
    notifyListeners();
  }

  Future<String?> selectNode(ServerNode n, {bool reconnect = true, bool auto = false}) async {
    if (!auto) {
      _failoverTries = 0;
      _failoverTried.clear();
    }
    userToggles++;
    alert = null;
    selUri = n.rawUri;
    await _saveSel();
    notifyListeners();
    if (reconnect && (connected || connecting)) {
      await disconnect();
      return connect();
    }
    return null;
  }

  Future<bool> removeNode(ServerNode n) async {
    final uri = n.rawUri;
    final wasSelected = selUri == uri;
    nodes.removeWhere((e) => e.rawUri == uri);
    if (wasSelected) {
      selUri = nodes.isEmpty ? null : nodes.first.rawUri;
      await _saveSel();
    }
    if (settings.chainUri == uri) {
      settings.chainUri = '';
      await saveSettings();
    }
    await _saveNodes();
    log(LogKind.system, 'Removed server: ' + (n.displayName));
    notifyListeners();
    return wasSelected;
  }

  Future<void> toggleFavorite(ServerNode n) async {
    n.favorite = !n.favorite;
    await _saveNodes();
    notifyListeners();
  }

  // ───────── subscriptions ─────────
  Future<String?> addSub(String url) async {
    final u = url.trim();
    if (u.isEmpty) return 'متن خالی است';

    // کانفیگ کامل JSON سینگ‌باکس
    if (looksLikeSingbox(u)) {
      final links = parseSingboxJson(u);
      if (links.isEmpty) return 'در این کانفیگ سرور قابل‌استفاده‌ای پیدا نشد';
      return await importShareLinks(links);
    }

    // فایل یا متن .conf وایرگارد
    if (looksLikeWireGuardConf(u)) {
      try {
        // چند کانفیگ پشت سر هم هم پذیرفته می‌شود
        final blocks = u.split(RegExp(r'(?=\[interface\])', caseSensitive: false)).where(looksLikeWireGuardConf);
        return await importShareLinks([for (final b in blocks) WgConfig.fromConf(b).toLink()]);
      } on FormatException catch (e) {
        return e.message;
      }
    }

    if (RegExp(r'^(ssr|hysteria)://', caseSensitive: false).hasMatch(u)) {
      return 'پروتکل Hysteria نسخهٔ ۱ و SSR پشتیبانی نمی‌شود';
    }

    // ۱) یک یا چند لینک تکی (vless/vmess/trojan/ss/…)
    final shareLinks = parseSubscriptionBody(u);
    if (shareLinks.isNotEmpty) {
      return importShareLinks(shareLinks);
    }
    if (isSupportedLink(u)) {
      return importShareLinks([u]);
    }

    // ۲) آدرس اشتراک HTTP/HTTPS
    if (u.startsWith('http://') || u.startsWith('https://')) {
      if (subs.any((s) => s.url == u)) return 'این اشتراک قبلاً اضافه شده';
      subs.add(SubRecord(url: u, name: Uri.tryParse(u)?.host ?? ''));
      await _saveSubs();
      notifyListeners();
      return syncAll();
    }

    return 'فرمت پشتیبانی نمی‌شود. لینک vless / vmess / trojan / ss / socks یا آدرس اشتراک https را وارد کنید';
  }

  /// افزودن مستقیم لینک‌های share به لیست سرور
  Future<String?> importShareLinks(List<String> links) async {
    var added = 0;
    for (final raw in links) {
      final uri = normalizeLink(raw.trim());
      if (!isSupportedLink(uri)) continue;
      if (nodes.any((n) => n.rawUri == uri)) continue;
      try {
        if (isWireGuardLink(uri)) WgConfig.fromLink(uri); // اعتبارسنجی
        // 'M' = Manual / لینک تکی — در syncAll حفظ می‌شود
        nodes.add(ServerNode.fromUri(uri, 'M'));
        added++;
      } catch (e) {
        log(LogKind.system, 'Skip bad link: $e', LogLevel.warn);
      }
    }
    if (added == 0) {
      return 'هیچ لینک معتبری پیدا نشد یا همه تکراری بودند';
    }
    await _saveNodes();
    if (selUri == null && nodes.isNotEmpty) {
      selUri = nodes.last.rawUri;
      await _saveSel();
    }
    notifyListeners();
    log(LogKind.system, 'Imported $added share link(s)');
    return null;
  }

  /// افزودن اشتراک از فهرست «رایگان» با نام دلخواه
  /// بعد از به‌روزرسانی: پینگ همه، و در صورت فعال بودن، حذف سرورهای بی‌پاسخ
  Future<void> _postSyncPipeline() async {
    await pingAll();
  }

  Future<String?> addFreeSub(String url, String name) async {
    if (subs.any((s) => s.url == url)) return 'این اشتراک قبلاً اضافه شده';
    subs.add(SubRecord(url: url, name: name));
    await _saveSubs();
    notifyListeners();
    return syncAll();
  }

  Future<void> removeSub(SubRecord s) async {
    final idx = subs.indexOf(s);
    if (idx < 0) return;
    subs.removeAt(idx);
    nodes.removeWhere((n) => n.subTag == 'S${idx + 1}');
    // برچسب سرورهای اشتراک‌های بعدی یکی کم می‌شود تا با ترتیب جدید هم‌خوان بماند
    for (final n in nodes) {
      final k = int.tryParse(n.subTag.substring(1));
      if (k != null && k > idx + 1) n.subTag = 'S${k - 1}';
    }
    // اگر سرورِ انتخاب‌شده متعلق به همین اشتراک بود و اتصالی هم برقرار نیست،
    // selUri نباید به سروری حذف‌شده اشاره کند (وگرنه «اتصال» به سرور حذف‌شده انجام می‌شود)
    if (selUri != null &&
        !nodes.any((n) => n.rawUri == selUri) &&
        !connected &&
        !connecting) {
      selUri = null;
      await _saveSel();
    }
    await _saveSubs();
    await _saveNodes();
    notifyListeners();
    if (subs.isNotEmpty) syncAll();
  }

  Future<_SubFetch> _fetchSub(String url) async {
    Future<Response<String>> fetch(Dio d) => d.get<String>(
          url,
          options: Options(responseType: ResponseType.plain, headers: {'User-Agent': 'v2rayNG/1.8.0'}),
        );
    final r = connected ? await _viaTunnel(fetch) : await fetch(_dio);
    final body = r.data ?? '';
    final meta = parseSubMeta(body, (k) => r.headers.value(k));
    // اشتراک فرمت Clash / Clash.Meta (YAML با کلید proxies:)
    if (looksLikeClash(body)) {
      final c = parseClash(body);
      if (c.unsupported > 0) {
        log(LogKind.system, 'Clash subscription: ${c.unsupported} proxy type(s) not supported by this core were skipped', LogLevel.warn);
      }
      return _SubFetch(c.links, meta);
    }
    return _SubFetch(parseSubscriptionBody(body), meta);
  }

  /// متن اعلان‌های فعال (از هدر/توضیح اشتراک‌ها)
  List<String> get announcements => [
        for (final s in subs)
          if (s.announce.trim().isNotEmpty) s.announce.trim(),
      ];

  /// همهٔ لینک‌های فعلی در یک متن (هر خط یک سرور) برای اشتراک‌گذاری
  String exportLinks() => nodes.map((n) => n.rawUri).join('\n');

  bool _resync = false;

  /// آخرین خطای هر اشتراک (کلید = آدرس)
  final Map<String, String> subErrors = {};

  Future<void> renameSub(SubRecord s, String name) async {
    s.name = name.trim();
    await _saveSubs();
    notifyListeners();
  }

  Future<String?> syncAll({SubRecord? only}) async {
    if (subs.isEmpty) return null;
    if (loadingSubs) {
      _resync = true; // اشتراک تازه‌اضافه‌شده بعد از دور فعلی دریافت می‌شود
      return null;
    }
    final gen = ++_syncGen;
    // اگر هنگام دریافت، اشتراکی اضافه/حذف شد، ایندکس‌ها به‌هم نریزد
    final snapshot = only != null ? <SubRecord>[only] : List<SubRecord>.of(subs);
    loadingSubs = true;
    notifyListeners();
    log(LogKind.system, 'Syncing ${snapshot.length} subscription(s)');

    try {
      final results = await Future.wait(snapshot.map((s) async {
        try {
          final f = await _fetchSub(s.url);
          final list = f.links;
          s.lastOk = list.isNotEmpty;
          if (list.isEmpty) {
            subErrors[s.url] = 'در پاسخ هیچ سرور قابل‌استفاده‌ای نبود';
          } else {
            subErrors.remove(s.url);
          }
          s.lastSync = DateTime.now();
          s.nodeCount = list.length;
          s.used = f.meta.used;
          s.total = f.meta.total;
          s.expire = f.meta.expire;
          s.announce = f.meta.announce;
          if (s.name.isEmpty && f.meta.title.isNotEmpty) s.name = f.meta.title;
          return list;
        } catch (e) {
          s.lastOk = false;
          subErrors[s.url] = e is DioException
              ? 'خطای شبکه (${e.response?.statusCode ?? e.type.name})'
              : 'پاسخ قابل خواندن نبود';
          log(LogKind.system, 'Sub failed (${s.name}): $e', LogLevel.warn);
          return <String>[];
        }
      }));
      if (gen != _syncGen) return null;

      final fresh = <ServerNode>[];
      for (var idx = 0; idx < subs.length; idx++) {
        final i = snapshot.indexOf(subs[idx]);
        // اشتراکی که به‌روز نشد یا ناموفق بود، سرورهای قبلی‌اش می‌ماند
        if (i < 0 || results[i].isEmpty) {
          fresh.addAll(nodes.where((n) => n.subTag == 'S${idx + 1}'));
          continue;
        }
        for (final uri in results[i]) {
          fresh.add(ServerNode.fromUri(uri, 'S${idx + 1}'));
        }
      }
      loadingSubs = false;
      await _saveSubs();

      if (fresh.isEmpty) {
        // لینک‌های تکی (دستی) را هرگز دور نریز
        notifyListeners();
        return 'هیچ سروری از اشتراک دریافت نشد؛ لینک‌های تکی حفظ شدند';
      }
      // پینگ / علاقه‌مندی از لیست قبلی
      final old = {for (final n in nodes) n.rawUri: n};
      for (final n in fresh) {
        final o = old[n.rawUri];
        if (o != null) {
          n.pingMs = o.pingMs;
          n.jitterMs = o.jitterMs;
          n.lossPct = o.lossPct;
          n.viaTcp = o.viaTcp;
          n.favorite = o.favorite;
        }
      }
      // ✅ لینک‌های تکی (subTag == M) بعد از بروزرسانی اشتراک باقی می‌مانند
      final freshUris = {for (final n in fresh) n.rawUri};
      final manuals = [
        for (final n in nodes)
          if (n.subTag == 'M' && !freshUris.contains(n.rawUri)) n,
      ];
      if (manuals.isNotEmpty) {
        fresh.addAll(manuals);
        log(LogKind.system, 'Preserved ${manuals.length} manual link(s) after sync');
      }
      if (selUri != null && !fresh.any((n) => n.rawUri == selUri)) {
        fresh.insertAll(0, nodes.where((n) => n.rawUri == selUri).take(1).toList());
      }
      nodes = fresh;
      if (selUri != null && !nodes.any((n) => n.rawUri == selUri) && !connected && !connecting) {
        selUri = null;
        await _saveSel();
      }
      await _saveNodes();
      log(LogKind.system, 'Loaded ${nodes.length} servers (${manuals.length} manual)');
      notifyListeners();
      final failed = snapshot.where((s) => !s.lastOk).length;
      if (settings.autoTestAfterSync) unawaited(_postSyncPipeline());
      return failed > 0 ? '$failed اشتراک دریافت نشد' : null;
    } finally {
      if (_resync) {
        _resync = false;
        loadingSubs = false;
        unawaited(Future<void>.delayed(Duration.zero, syncAll));
      }
      // هر خطای پیش‌بینی‌نشده‌ای نباید loadingSubs را برای همیشه true نگه دارد
      if (loadingSubs) {
        loadingSubs = false;
        notifyListeners();
      }
    }
  }

  // ───────── ping (چندنمونه‌ای حرفه‌ای) ─────────
  int _realFailLogged = 0;

  /// آدرس تست اتصال (قابل‌تنظیم؛ پیش‌فرض gstatic)
  String get pingUrl => settings.pingUrl.trim().startsWith('http') ? settings.pingUrl.trim() : kPingUrl;

  // ───────── تشخیص VPN فعال و راهنمای پینگ ─────────
  bool vpnInterfaceActive = false; // رابط tun/ppp روی گوشی (VPN خودمان یا برنامهٔ دیگر)
  String? pingHint; // دلیل محتمل وقتی هیچ سروری پینگ نداد

  Future<void> _detectVpnInterface() async {
    try {
      final list = await NetworkInterface.list(includeLoopback: false, includeLinkLocal: false);
      vpnInterfaceActive = list.any((i) {
        final n = i.name.toLowerCase();
        return n.startsWith('tun') || n.startsWith('ppp') || n.startsWith('wg') || n.startsWith('tap');
      });
    } catch (_) {
      vpnInterfaceActive = false;
    }
  }

  // ───────── تعویض خودکار سرور (Failover) ─────────
  int _failoverTries = 0;
  final Set<String> _failoverTried = <String>{};


  /// اگر برنامه بعد از راه‌اندازی دوباره می‌بیند که تونلِ خودش هنوز زنده است (مثلاً بعد از بستن برنامه
  /// از لیست اخیر)، وضعیت را هماهنگ می‌کند تا دکمهٔ قطع/پینگ درست کار کند.
  Future<void> _detectRunningTunnel() async {
    if (connected || connecting) return;
    try {
      final d = await _v2ray.getConnectedServerDelay(url: pingUrl).timeout(const Duration(seconds: 4));
      if (d >= 0 && !connected && !connecting) {
        conn = ConnState.connected;
        connectedAt = DateTime.now();
        log(LogKind.connection, 'Existing tunnel detected (${d}ms) — state synced');
        final gen = ++_connGen;
        notifyListeners();
        unawaited(_verifyTunnel(gen));
      }
    } catch (_) {}
  }

  // ───────── به‌روزرسانی برنامه ─────────
  UpdateInfo? update;
  bool checkingUpdate = false;

  /// نسخهٔ جدید را از GitHub می‌پرسد. پیام برای کاربر برمی‌گرداند (null = فقط بی‌صدا انجام شد).
  Future<String?> checkUpdate({bool manual = false}) async {
    if (checkingUpdate) return null;
    checkingUpdate = true;
    notifyListeners();
    try {
      update = await checkForUpdate(connected ? _proxyDio : _dio);
      if (update != null) return manual ? 'نسخهٔ جدید: v' + update!.version : null;
      return manual ? 'نسخهٔ شما به‌روز است' : null;
    } catch (e) {
      log(LogKind.system, 'Update check failed: $e', LogLevel.warn);
      return manual ? 'بررسی به‌روزرسانی ناموفق بود' : null;
    } finally {
      checkingUpdate = false;
      notifyListeners();
    }
  }

  // ───────── اتصال هوشمند ─────────
  /// اگر پینگی نیست «پینگ همه» می‌زند، سریع‌ترین سرور را انتخاب می‌کند و وصل می‌شود.
  /// پیام اطلاع/خطا برمی‌گرداند؛ null یعنی موفق.

  // ───────── پشتیبان‌گیری / بازیابی ─────────
  /// اشتراک‌ها و تنظیمات ZEUS در یک متن (برای کپی و انتقال به گوشی دیگر)
  String exportBackup() {
    final m = {
      'v': 1,
      'subs': [for (final s in subs) {'u': s.url, 'n': s.name}],
      'patt': patt.toJson(),
      'manual': [for (final n in nodes) if (n.subTag == 'M') n.rawUri],
    };
    return 'ZEUS-BACKUP:${base64Url.encode(utf8.encode(jsonEncode(m)))}';
  }

  /// null = موفق؛ در غیر این صورت پیام خطا
  Future<String?> importBackup(String text) async {
    final t = text.trim();
    if (!t.startsWith('ZEUS-BACKUP:')) return 'متن پشتیبان معتبر نیست';
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(t.substring('ZEUS-BACKUP:'.length))))) as Map;
      for (final e in (j['subs'] as List? ?? const [])) {
        if (e is! Map) continue;
        final u = (e['u'] ?? '').toString();
        if (!u.startsWith('http') || subs.any((s) => s.url == u)) continue;
        subs.add(SubRecord(url: u, name: (e['n'] ?? '').toString()));
      }
      if (j['patt'] is Map) {
        patt.loadJson(j['patt'] as Map);
        patt.dropHiddenOverrides();
        await savePatt();
      }
      await _saveSubs();
      final manual = (j['manual'] as List? ?? const []).whereType<String>().toList();
      if (manual.isNotEmpty) await importShareLinks(manual);
      notifyListeners();
      if (subs.isNotEmpty) await syncAll();
      return null;
    } catch (e) {
      log(LogKind.system, 'Backup import failed: $e', LogLevel.warn);
      return 'پشتیبان خراب است یا قابل خواندن نیست';
    }
  }

  /// پینگ واقعی از طریق هستهٔ Xray. هستهٔ بومی درخواست‌ها را پشت‌سرهم اجرا می‌کند؛ اگر یک سرور
  /// گیر کند بقیه منتظر می‌مانند، پس برای هر سرور سقف زمانی می‌گذاریم تا لیست به‌خطا/قفل نیفتد.
  /// فقط برای پینگ تکی؛ در «پینگ همه» قبلاً دسته‌ای انجام شده است
  Future<int> _sboxOne(ServerNode n) async {
    if (pinging) return -1;
    final ms = (await singboxDelays([n.rawUri], pingUrl))[n.rawUri] ?? -1;
    if (ms > 0) n.pingMs = ms;
    return ms;
  }

  Future<void> _realLock = Future<void>.value();
  final Map<String, int> _tcpSeen = {};

  /// هسته درخواست‌ها را پشت‌سرهم اجرا می‌کند؛ پس این‌جا هم نوبتی است تا
  /// زمان انتظار در صف «timeout» حساب نشود
  Future<int> _nativeDelay(Map<String, dynamic> cfg) async {
    final before = _realLock;
    final done = Completer<void>();
    _realLock = done.future;
    await before;
    try {
      final job = _v2ray.getServerDelay(config: jsonEncode(cfg), url: pingUrl);
      return await job.timeout(const Duration(seconds: 10), onTimeout: () async {
        // صبر کوتاه تا هسته کار قبلی را تمام کند و صف تمیز بماند
        await job.timeout(const Duration(seconds: 6), onTimeout: () => -2);
        return -2;
      });
    } finally {
      done.complete();
    }
  }

  Future<int> _realDelay(ServerNode n) async {
    var ms = await _nativeDelay(_builder.buildForPing(n.rawUri));
    // راه دوم: کانفیگ خام خود پلاگین برای همین لینک
    if (ms < 0 && !isWireGuardLink(n.rawUri)) {
      try {
        final raw = V2ray.parseFromURL(n.rawUri).getFullConfiguration();
        ms = await _nativeDelay(jsonDecode(raw) as Map<String, dynamic>);
      } catch (_) {}
    }
    if (ms < 0 && engine == VpnEngine.hybrid && warp?.isValid == true) {
      ms = await _nativeDelay(_builder.buildForPing(n.rawUri, viaWarp: true));
    }
    if (ms < 0 && _realFailLogged < 8) {
      _realFailLogged++;
      log(LogKind.core, 'Real delay failed: ${n.displayName} (${n.host}:${n.port}) → ${ms == -2 ? 'timeout' : 'core returned $ms'}',
          LogLevel.warn);
    }
    return ms;
  }


  Future<int> _tcpDelay(ServerNode n) async {
    if (n.host.isEmpty || n.port == 0) {
      log(LogKind.system, 'TCP ping skipped: no host/port parsed for ${n.displayName}', LogLevel.warn);
      return -1;
    }
    final sw = Stopwatch()..start();
    try {
      final s = await Socket.connect(n.host, n.port, timeout: const Duration(seconds: 3));
      s.destroy();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return -1;
    }
  }

  /// سه نمونهٔ TCP → میانه (پینگ پایدارتر از تک‌نمونه) + جیتر (میانگین فاصله از میانه)
  /// + درصد نمونه‌های ناموفق (شبیه packet-loss).
  Future<void> _tcpProbe(ServerNode n) async {
    // WireGuard روی UDP است؛ تست TCP آن را به‌اشتباه «بی‌پاسخ» نشان می‌دهد
    if (isWireGuardLink(n.rawUri)) {
      n.pingMs = -2;
      n.jitterMs = 0;
      n.lossPct = 0;
      return;
    }
    final samples = <int>[];
    var fails = 0;
    for (var i = 0; i < 3; i++) {
      final ms = await _tcpDelay(n);
      if (ms >= 0) {
        samples.add(ms);
      } else {
        fails++;
      }
      if (i < 2) await Future.delayed(const Duration(milliseconds: 120));
    }
    if (samples.isEmpty) {
      n.pingMs = -1;
      n.jitterMs = 0;
      n.lossPct = 100;
      return;
    }
    samples.sort();
    final med = samples[samples.length ~/ 2];
    final dev = samples.map((s) => (s - med).abs()).reduce((a, b) => a + b) / samples.length;
    n.pingMs = med;
    n.jitterMs = dev.round();
    n.lossPct = (fails * 100) ~/ 3;
  }

  Future<void> pingOne(ServerNode n) async {
    if (pingingUris.contains(n.rawUri)) return;
    pingingUris.add(n.rawUri);
    notifyListeners();
    try {
      if (connected && n.rawUri == selUri) {
        // سرور فعال را از داخل تونل واقعی بسنج (TCP به خودِ سرور از داخل TUN timeout می‌دهد)
        // ⚠️ سقف زمانی: بدون آن، اگر هسته جواب ندهد «سنجش…» برای همیشه می‌ماند
        // و pingAll/quickConnect چون pinging=true است قفل می‌شود.
        final ms = await _v2ray
            .getConnectedServerDelay(url: pingUrl)
            .timeout(const Duration(seconds: 8), onTimeout: () => -1);
        n.pingMs = ms < 0 ? -1 : ms;
        n.jitterMs = 0;
        n.lossPct = 0;
      } else if (isSingboxOnly(n.rawUri)) {
        n.pingMs = -2; // روی UDP است و با تست TCP سنجیده نمی‌شود
      } else if (connected || connecting || settings.delayMode == 1) {
        await _tcpProbe(n);
        n.viaTcp = n.pingMs >= 0; // هنگام اتصال فقط TCP ممکن است
      } else if ((await _sboxOne(n)) > 0) {
        n.jitterMs = 0;
        n.lossPct = 0;
        n.viaTcp = false;
      } else {
        // سرور TCPای که پورتش بسته است سریع رد می‌شود (روی UDP و حالت ترکیبی نه)
        final low = n.rawUri.toLowerCase();
        final udp = isWireGuardLink(n.rawUri) || low.contains('type=kcp') || low.contains('type=quic');
        var tcp = -1;
        if (!udp) {
          tcp = await _tcpDelay(n);
          if (tcp >= 0) _tcpSeen[n.rawUri] = tcp;
        }
        final ms = !udp && tcp < 0 && engine != VpnEngine.hybrid ? -1 : await _realDelay(n);
        // مثل v2rayNG: یا تأخیر واقعی، یا بی‌پاسخ
        n.pingMs = ms >= 0 ? ms : -1;
        n.jitterMs = 0;
        n.lossPct = ms >= 0 ? 0 : 100;
        n.viaTcp = false;
      }
    } catch (e) {
      if (_realFailLogged < 8) {
        _realFailLogged++;
        log(LogKind.core, 'Ping error: ${n.displayName} → $e', LogLevel.warn);
      }
      n.pingMs = -1;
      n.jitterMs = 0;
      n.lossPct = 100;
    } finally {
      pingingUris.remove(n.rawUri);
      notifyListeners();
    }
  }

  /// سرورهای یکسان (بدون توجه به نام) در هر تب؛ انتخاب‌شده و علاقه‌مندی می‌ماند
  Future<int> removeDuplicates() async {
    String key(ServerNode n) => '${n.subTag}|${n.rawUri.split('#').first}';
    final keep = <String, ServerNode>{};
    for (final n in nodes) {
      final old = keep[key(n)];
      if (old == null || n.rawUri == selUri || (n.favorite && old.rawUri != selUri)) keep[key(n)] = n;
    }
    final removed = nodes.length - keep.length;
    nodes = keep.values.toList();
    await _saveNodes();
    notifyListeners();
    return removed;
  }

  /// only = فقط سرورهای تبِ انتخاب‌شده؛ null = همه
  Future<void> pingAll({List<ServerNode>? only}) async {
    if (pinging || nodes.isEmpty) return;
    final targets = List<ServerNode>.of(only ?? nodes);
    if (targets.isEmpty) return;
    pinging = true;
    pingDone = 0;
    pingTotal = targets.length;
    _realFailLogged = 0;
    _tcpSeen.clear();
    pingHint = null;
    await _detectVpnInterface();
    notifyListeners();
    try {
      final queue = List<ServerNode>.of(targets);
      if (!connected && !connecting) {
        final got = await singboxDelays(
          [for (final n in targets) n.rawUri],
          pingUrl,
          onError: (e) => log(LogKind.core, 'Sing-box ping: $e', LogLevel.warn),
          onResult: (uri, ms) {
            if (ms <= 0) return;
            for (final n in targets.where((n) => n.rawUri == uri)) {
              n.pingMs = ms;
              n.viaTcp = false;
              pingDone++;
            }
            notifyListeners();
          },
        );
        final ok = got.values.where((v) => v > 0).length;
        log(LogKind.core, 'Ping via sing-box: $ok/${got.length} ok');
        // اگر حتی یکی جواب نداد، به نتیجه‌اش اعتماد نمی‌کنیم و روش قبلی امتحان می‌شود
        if (ok > 0) {
          queue.removeWhere((n) {
            final ms = got[n.rawUri];
            if (ms == null) return false;
            n.pingMs = ms;
            n.jitterMs = 0;
            n.lossPct = ms > 0 ? 0 : 100;
            n.viaTcp = false;
            if (ms <= 0) pingDone++;
            return true;
          });
          notifyListeners();
        }
      }
      // حالت «واقعی» سنگین‌تر است (هر سرور یک نمونهٔ Xray می‌سازد)؛ همزمانی کمتر
      final base = settings.pingConcurrency.clamp(2, 16).toInt();
      final workers = (!connected && !connecting && settings.delayMode == 0) ? min(base, 4) : base;
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          await pingOne(queue.removeAt(0));
          pingDone++;
        }
      }
      await Future.wait(List.generate(workers, (_) => worker()));
      // اگر هسته هیچ تأخیر واقعی نداد ولی پورت‌ها باز بودند، عدد TCP (با برچسب) نشان داده می‌شود
      final tcpOnly = !connected && _tcpSeen.isNotEmpty && !targets.any((n) => n.pingMs >= 0);
      if (tcpOnly) {
        for (final n in targets) {
          final t = _tcpSeen[n.rawUri];
          if (t != null) {
            n.pingMs = t;
            n.viaTcp = true;
          }
        }
      }
      if (tcpOnly) {
        pingHint = 'پینگ واقعی جواب نداد؛ عددها فقط TCP هستند. لاگ «Real delay failed» را بفرستید';
      }
      // مرتب‌سازی بر اساس نتیجه: سریع‌ترین‌ها بالا، بعد تست‌نشده، بعد بی‌پاسخ
      int rank(ServerNode n) => n.pingMs >= 0 ? n.pingMs : (n.pingMs == -2 ? 900000 : 999999);
      nodes = List<ServerNode>.of(nodes)..sort((a, b) => rank(a).compareTo(rank(b)));
      await _saveNodes();
      if (targets.every((n) => n.pingMs == -1)) {
        pingHint = (vpnInterfaceActive && !connected)
            ? 'یک VPN روی گوشی فعال است (شاید اتصال قبلی ZEUS یا برنامهٔ دیگر)؛ آن را قطع کنید و دوباره پینگ بگیرید'
            : 'هیچ سروری پاسخ نداد؛ اینترنت گوشی و فیلترینگ را بررسی کنید';
        log(LogKind.core, 'All pings failed. vpnInterface=$vpnInterfaceActive connected=$connected', LogLevel.warn);
      }
    } finally {
      pinging = false;
      notifyListeners();
    }
  }

  ServerNode? bestNode() {
    final ok = nodes.where((n) => n.pingMs >= 0).toList()
      ..sort((a, b) => a.pingMs.compareTo(b.pingMs));
    return ok.isEmpty ? null : ok.first;
  }

  // ───────── speed test / ip ─────────
  Dio _makeProxyDio() {
    final d = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 40),
    ));
    d.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final hc = HttpClient();
        hc.findProxy = (_) => 'PROXY 127.0.0.1:$kHttpPort';
        hc.badCertificateCallback = (_, __, ___) => false;
        return hc;
      },
    );
    return d;
  }

  static final RegExp _ipRe = RegExp(r'^(\d{1,3}\.){3}\d{1,3}$|^(?=.*:)[0-9a-fA-F:.]{3,45}$');

  /// IP عمومی: چند منبع + چند تلاش + fallback مستقیم از داخل TUN
  Future<void> _fetchIp(int gen) async {
    publicIp = '…';
    notifyListeners();
    for (var attempt = 0; attempt < 3; attempt++) {
      for (final url in kIpUrls) {
        if (gen != _connGen || !connected) return;
        final ip = connected
            ? await _tryIp(_proxyDio, url)
            : (await _tryIp(_proxyDio, url) ?? await _tryIp(_dio, url));
        if (ip != null) {
          publicIp = ip;
          log(LogKind.connection, 'Public IP: $ip');
          notifyListeners();
          return;
        }
      }
      await Future.delayed(Duration(seconds: 2 * (attempt + 1)));
    }
    if (gen != _connGen || !connected) return;
    publicIp = '--';
    log(LogKind.connection, 'Could not fetch public IP via tunnel', LogLevel.warn);
    notifyListeners();
  }

  Future<String?> _tryIp(Dio d, String url) async {
    try {
      final r = await d.get<String>(url, options: Options(responseType: ResponseType.plain));
      final t = (r.data ?? '').trim();
      return _ipRe.hasMatch(t) ? t : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> refreshIp() async {
    if (!connected) return;
    await _fetchIp(_connGen);
  }

  Future<void> speedTest() async {
    if (!connected || _speedBusy) return;
    _speedBusy = true;
    speedPhase = SpeedPhase.ping;
    speedProgress = 0;
    speedTtfbMs = -1;
    speedDownMbps = 0;
    speedUpMbps = 0;
    speedLiveMbps = 0;
    speedSamples.clear();
    speedResult = '';
    speedError = '';
    _speedToken = CancelToken();
    notifyListeners();
    final gen = _connGen;
    try {
      // فاز ۱ — پینگ سرور تست (میانهٔ ۳ نمونه TTFB)
      speedTtfbMs = await _measureTtfb();
      if (gen != _connGen) return;

      // فاز ۲ — دانلود استریمی (بدون timeout سقف ثابت؛ پنجرهٔ ۱۲ ثانیه‌ای با گرم‌کردن)
      speedPhase = SpeedPhase.download;
      speedProgress = 0;
      speedLiveMbps = 0;
      notifyListeners();
      speedDownMbps = await _downloadTest();
      if (gen != _connGen) return;
      if (speedDownMbps <= 0) {
        throw const SpeedFail('دریافت داده از سرور تست ممکن نشد؛ اتصال یا DNS را بررسی کنید');
      }

      // فاز ۳ — آپلود (شکستش غیرمرگبار است؛ فقط دانلود نمایش داده می‌شود)
      speedPhase = SpeedPhase.upload;
      speedProgress = 0;
      speedLiveMbps = 0;
      notifyListeners();
      try {
        speedUpMbps = await _uploadTest();
      } catch (e) {
        speedUpMbps = 0;
        log(LogKind.connection, 'Upload phase skipped: $e', LogLevel.warn);
      }
      if (gen != _connGen) return;

      speedPhase = SpeedPhase.done;
      speedProgress = 1;
      speedLiveMbps = 0;
      String f(double v) => v.toStringAsFixed(v >= 100 ? 0 : 1);
      speedResult =
          '↓ ${f(speedDownMbps)}${speedUpMbps > 0 ? '  ·  ↑ ${f(speedUpMbps)}' : ''} Mbps';
      log(LogKind.connection,
          'Speed: ↓${f(speedDownMbps)} ↑${f(speedUpMbps)} Mbps · ping ${speedTtfbMs.round()}ms');
    } on SpeedFail catch (e) {
      if (gen != _connGen) return;
      speedPhase = SpeedPhase.failed;
      speedError = e.message;
      log(LogKind.connection, 'Speed test failed: ${e.message}', LogLevel.warn);
    } on DioException catch (e) {
      if (gen != _connGen) return;
      speedPhase = SpeedPhase.failed;
      speedError = switch (e.type) {
        DioExceptionType.cancel => 'تست لغو شد',
        DioExceptionType.connectionTimeout => 'اتصال به پروکسی محلی (127.0.0.1:$kHttpPort) برقرار نشد؛ یک‌بار قطع/وصل کنید',
        DioExceptionType.receiveTimeout => 'پاسخی از سرور تست دریافت نشد',
        DioExceptionType.connectionError => 'خطای اتصال: ${e.message ?? 'نامشخص'}',
        DioExceptionType.badResponse => 'پاسخ نامعتبر: HTTP ${e.response?.statusCode}',
        _ => e.message ?? e.type.name,
      };
      log(LogKind.connection, 'Speed test failed: $speedError', LogLevel.warn);
    } catch (e) {
      if (gen != _connGen) return;
      speedPhase = SpeedPhase.failed;
      speedError = '$e';
      log(LogKind.connection, 'Speed test failed: $e', LogLevel.warn);
    } finally {
      if (speedPhase == SpeedPhase.ping ||
          speedPhase == SpeedPhase.download ||
          speedPhase == SpeedPhase.upload) {
        speedPhase = SpeedPhase.failed;
      }
      _speedBusy = false;
      notifyListeners();
    }
  }

  /// لغو تست سرعت در حال اجرا
  void cancelSpeedTest() => _speedToken?.cancel();

  /// نمرهٔ کیفیت بر اساس سرعت دانلود
  String get speedGrade {
    final v = speedDownMbps;
    if (v <= 0) return '';
    if (v >= 30) return 'عالی';
    if (v >= 10) return 'خوب';
    if (v >= 4) return 'متوسط';
    return 'ضعیف';
  }

  /// پروکسی محلی؛ اگر پاسخگو نبود، مستقیم — وقتی VPN روشن است، ترافیک مستقیم هم
  /// از TUN (و در نتیجه تونل) عبور می‌کند.
  Future<T> _viaTunnel<T>(Future<T> Function(Dio dio) run) async {
    try {
      return await run(_proxyDio);
    } on DioException catch (e) {
      final proxyDead =
          e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.connectionError;
      if (!proxyDead) rethrow;
      log(LogKind.connection, 'Local proxy unreachable — retrying direct (still inside TUN)', LogLevel.warn);
      return run(_dio);
    }
  }

  /// میانهٔ ۳ نمونهٔ TTFB روی endpoint تست
  Future<double> _measureTtfb() async {
    final samples = <double>[];
    for (var i = 0; i < 3; i++) {
      try {
        final sw = Stopwatch()..start();
        await _proxyDio.get<List<int>>(
          'https://speed.cloudflare.com/__down?bytes=1',
          options: Options(responseType: ResponseType.bytes),
          cancelToken: _speedToken,
        );
        sw.stop();
        samples.add(sw.elapsedMilliseconds.toDouble());
      } catch (_) {
        // نمونهٔ ناموفق نادیده گرفته می‌شود
      }
    }
    if (samples.isEmpty) return -1;
    samples.sort();
    return samples[samples.length ~/ 2];
  }

  static const int _kDownWindowMs = 12000;
  static const int _kUpWindowMs = 10000;

  /// دانلود استریمی: بدون بافر کامل در حافظه؛ ۰٫۸ ثانیهٔ اول گرم‌کردن است و کنار گذاشته
  /// می‌شود، نمونه‌های لحظه‌ای هر ۰٫۵ ثانیه برای نمودار زنده ثبت و با CancelToken
  /// بعد از پنجرهٔ ۱۲ ثانیه‌ای قطع می‌شود (پس روی اینترنت کند هم «ناموفق» نمی‌دهد).
  /// هر فاز توکن مخصوص خودش را دارد؛ لغوِ کاربر (`_speedToken`) به آن منتقل می‌شود.
  /// قبلاً تایمر ۱۲ ثانیه‌ایِ دانلود همان توکن مشترک را لغو می‌کرد و آپلود همیشه فوراً لغو می‌شد.
  CancelToken _phaseToken() {
    final t = CancelToken();
    _speedToken?.whenCancel.then((_) {
      if (!t.isCancelled) t.cancel();
    });
    return t;
  }

  Future<double> _downloadTest() {
    return _viaTunnel<double>((dio) async {
      final token = _phaseToken();
      final sw = Stopwatch()..start();
      var bytes = 0;
      var warmed = false;
      var warmupMs = 0, warmupBytes = 0;
      var lastSampleMs = 0, sampleBytes = 0;
      var stopped = false;
      final timer = Timer(const Duration(milliseconds: _kDownWindowMs), () {
        stopped = true;
        if (!token.isCancelled) token.cancel();
      });
      try {
        final r = await dio.get<ResponseBody>(
          kSpeedDownUrl,
          options: Options(
            responseType: ResponseType.stream,
            headers: {'Accept-Encoding': 'identity'},
          ),
          cancelToken: token,
        );
        await for (final chunk in r.data!.stream) {
          bytes += chunk.length;
          final t = sw.elapsedMilliseconds;
          if (!warmed && t >= 800) {
            warmed = true;
            warmupMs = t;
            warmupBytes = bytes;
            lastSampleMs = t;
          }
          if (warmed) {
            sampleBytes += chunk.length;
            if (t - lastSampleMs >= 500) {
              speedLiveMbps = sampleBytes * 8 / ((t - lastSampleMs) / 1000) / 1e6;
              speedSamples.add(speedLiveMbps);
              if (speedSamples.length > 64) speedSamples.removeAt(0);
              speedDownMbps = (bytes - warmupBytes) * 8 / ((t - warmupMs) / 1000) / 1e6;
              sampleBytes = 0;
              lastSampleMs = t;
              speedProgress = min(1.0, t / _kDownWindowMs);
              notifyListeners();
            }
          }
          if (stopped) break;
        }
      } on DioException catch (e) {
        if (!stopped || e.type != DioExceptionType.cancel) rethrow;
      } finally {
        timer.cancel();
      }
      sw.stop();
      final durMs = sw.elapsedMilliseconds - warmupMs;
      if (warmed && durMs > 1500 && bytes > warmupBytes) {
        return (bytes - warmupBytes) * 8 / (durMs / 1000) / 1e6;
      }
      if (bytes > 0 && sw.elapsedMilliseconds > 0) {
        return bytes * 8 / (sw.elapsedMilliseconds / 1000) / 1e6;
      }
      return 0;
    });
  }

  Uint8List _makeUploadBuffer() {
    final rnd = Random();
    final b = Uint8List(6 * 1024 * 1024);
    for (var i = 0; i < b.length; i++) {
      b[i] = rnd.nextInt(256);
    }
    return b;
  }

  /// آپلود ۶ مگابایت تصادفی با پنجرهٔ ۱۰ ثانیه‌ای؛ سرعت از onSendProgress حساب می‌شود.
  Future<double> _uploadTest() {
    return _viaTunnel<double>((dio) async {
      final token = _phaseToken();
      _upBuf ??= _makeUploadBuffer();
      final sw = Stopwatch()..start();
      var sent = 0;
      var warmed = false;
      var warmupMs = 0, warmupBytes = 0;
      var lastSampleMs = 0, lastCount = 0;
      var stopped = false;
      final timer = Timer(const Duration(milliseconds: _kUpWindowMs), () {
        stopped = true;
        if (!token.isCancelled) token.cancel();
      });
      try {
        await dio.post<void>(
          kSpeedUpUrl,
          data: _upBuf,
          options: Options(headers: {'Content-Type': 'application/octet-stream'}),
          cancelToken: token,
          onSendProgress: (count, _) {
            sent = count;
            final t = sw.elapsedMilliseconds;
            if (!warmed && t >= 600) {
              warmed = true;
              warmupMs = t;
              warmupBytes = count;
              lastSampleMs = t;
              lastCount = count;
            }
            if (warmed && t - lastSampleMs >= 500) {
              final delta = count - lastCount;
              if (delta > 0) {
                speedLiveMbps = delta * 8 / ((t - lastSampleMs) / 1000) / 1e6;
                speedSamples.add(speedLiveMbps);
                if (speedSamples.length > 64) speedSamples.removeAt(0);
                speedUpMbps = (count - warmupBytes) * 8 / ((t - warmupMs) / 1000) / 1e6;
                speedProgress = min(1.0, t / _kUpWindowMs);
                notifyListeners();
              }
              lastSampleMs = t;
              lastCount = count;
            }
          },
        );
      } on DioException catch (e) {
        if (!stopped || e.type != DioExceptionType.cancel) rethrow;
      } finally {
        timer.cancel();
      }
      sw.stop();
      final durMs = sw.elapsedMilliseconds - warmupMs;
      if (warmed && durMs > 1500 && sent > warmupBytes) {
        return (sent - warmupBytes) * 8 / (durMs / 1000) / 1e6;
      }
      if (sent > 0 && sw.elapsedMilliseconds > 0) {
        return sent * 8 / (sw.elapsedMilliseconds / 1000) / 1e6;
      }
      return 0;
    });
  }

  // ───────── WARP ─────────
  Future<String?> warpRegister({bool duringConnect = false}) async {
    if (busy && !duringConnect) return null;
    busy = true;
    notifyListeners();
    try {
      WarpConfig? cfg;
      for (var attempt = 1; attempt <= 2; attempt++) {
        try {
          cfg = await registerWarp(
            proxyPort: connected ? kHttpPort : null,
            preferredEndpoint: warp?.endpoint,
          );
          break;
        } on WarpException catch (e) {
          // خطاهای شبکه‌ای (نه رد شدن توسط سرور) یک‌بار دیگر با فاصلهٔ کوتاه تلاش می‌شوند
          if (attempt == 1 && e.statusCode == null) {
            log(LogKind.system, 'WARP register retry: ${e.message}', LogLevel.warn);
            await Future.delayed(const Duration(milliseconds: 900));
            continue;
          }
          rethrow;
        }
      }
      if (cfg == null) return 'ثبت‌نام WARP ناموفق بود';
      warp = cfg;
      await saveWarp();
      log(LogKind.system, 'WARP registered (${warp?.addressV4})');
      return null;
    } on WarpException catch (e) {
      log(LogKind.system, 'WARP: ${e.message}', LogLevel.error);
      return e.message;
    } catch (e) {
      log(LogKind.system, 'WARP error: $e', LogLevel.error);
      return 'خطای WARP: $e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// کانفیگ WireGuard (فرمت wgcf) را به‌جای ثبت‌نام خودکار وارد می‌کند. null = موفق
  Future<String?> importWarpConf(String text) async {
    try {
      warp = parseWireGuardConf(text);
      warpOn = true;
      await saveWarp();
      log(LogKind.system, 'WARP config imported (${warp?.addressV4})');
      notifyListeners();
      return null;
    } on FormatException catch (e) {
      return e.message;
    } catch (_) {
      return 'کانفیگ قابل خواندن نیست';
    }
  }

  /// سرور واسطهٔ زنجیره (رشتهٔ خالی = غیرفعال)
  Future<void> setChain(String uri) async {
    settings.chainUri = uri;
    await saveSettings();
    notifyListeners();
  }

  /// تعداد سرورهای بی‌پاسخ (پینگ‌شده و timeout) که حذف‌شدنی‌اند؛ علاقه‌مندی‌ها و سرور انتخابی حفظ می‌شوند
  int get deadCount => nodes.where((n) => n.pingMs == -1 && !n.favorite && n.rawUri != selUri).length;


  Future<void> setWarpOn(bool v) async {
    warpOn = v;
    await saveWarp();
    notifyListeners();
  }

  Future<void> setWarpEndpoint(String ep) async {
    if (warp == null) return;
    warp = warp!.copyWith(endpoint: ep);
    await saveWarp();
    notifyListeners();
  }

  Future<void> setWarpMode(String m) async {
    settings.warpMode = m == 'only' ? 'only' : 'chain';
    await saveSettings();
    notifyListeners();
  }

  Future<void> setWarpMtu(int v) async {
    settings.warpMtu = const [1280, 1380, 1420].contains(v) ? v : 1280;
    await saveSettings();
    notifyListeners();
  }

  Future<void> setWarpAutoFix(bool v) async {
    settings.warpAutoFix = v;
    await saveSettings();
    notifyListeners();
  }

  @override
  void dispose() {
    _connectTimeout?.cancel();
    _stopGrace?.cancel();
    _speedToken?.cancel();
    _dio.close(force: true);
    _proxyDio.close(force: true);
    super.dispose();
  }
}

class _SubFetch {
  final List<String> links;
  final SubMeta meta;
  const _SubFetch(this.links, this.meta);
}
