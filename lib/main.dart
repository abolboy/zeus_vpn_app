// lib/main.dart — ورود اپ ZEUS، SPA shell + داک پایین
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flutter/foundation.dart';
import 'core/controller.dart';
import 'core/smart.dart';
import 'core/version.dart';
import 'pages/apps_page.dart';
import 'pages/home_page.dart';
import 'pages/security_page.dart';
import 'pages/servers_page.dart';
import 'pages/settings_page.dart';
import 'pages/subs_page.dart';
import 'ui/theme.dart';
import 'ui/transitions.dart';


/// رنگ نوار ناوبری سیستم با تم فعلی هماهنگ می‌شود (هنگام شروع و هر بار تعویض تم)
void _applyChrome() {
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: zeusDark ? Brightness.light : Brightness.dark,
    systemNavigationBarColor: kSurface,
    systemNavigationBarIconBrightness: zeusDark ? Brightness.light : Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  ));
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadFxLevel();
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(
        ['Xray-core'], 'Mozilla Public License 2.0\nSource: https://github.com/XTLS/Xray-core');
  });
  await loadThemeIdx();
  await SmartGuard.I.load();
  _applyChrome();
  runApp(const ZeusApp());
}

class ZeusApp extends StatelessWidget {
  const ZeusApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: zeusThemeIdx,
        // رنگ‌ها getter هستند؛ با عوض شدن تم، کل درخت با key جدید دوباره ساخته می‌شود
        builder: (_, idx, __) {
          _applyChrome();
          return KeyedSubtree(key: ValueKey(idx), child: _app());
        },
      );

  Widget _app() {
    return MaterialApp(
      title: 'ZEUS VPN',
      debugShowCheckedModeBanner: false,
      theme: _buildTheme(),
      // ✅ D1: یک پس‌زمینهٔ متحرک برای کل اپ، پشت Navigator.
      // صفحات شفاف‌اند و ZeusBackground داخل آن‌ها (enabled=false) فقط child را برمی‌گرداند.
      builder: (ctx, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: ColoredBox(
          color: kSurface,
          child: Builder(builder: (ctx2) {
            final bottom = MediaQuery.viewPaddingOf(ctx2).bottom;
            return Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: MediaQuery.removePadding(
                context: ctx2,
                removeBottom: true,
                child: child!,
              ),
            );
          }),
        ),
      ),
      home: const ZeusShell(),
    );
  }

  ThemeData _buildTheme() {
    // Soft cream UI = light brightness (dark scheme + light surfaces crashes tests)
    final base = zeusDark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
    final scheme = ColorScheme.light(
      primary: kGreen,
      onPrimary: Colors.white,
      secondary: kBlue,
      surface: kSurface,
      onSurface: kText,
      error: kRed,
    ).copyWith(brightness: zeusDark ? Brightness.dark : Brightness.light);
    return base.copyWith(
      colorScheme: scheme,
      // ✅ شفاف تا پس‌زمینهٔ ریشه در همهٔ صفحات دیده شود
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: kSurface,
      dividerColor: kBorder,
      textTheme: base.textTheme.apply(bodyColor: kText, displayColor: kText),
      iconTheme: IconThemeData(color: kText),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: kText,
        elevation: 0,
        centerTitle: true,
      ),
      listTileTheme: ListTileThemeData(
        textColor: kText,
        iconColor: kGreen,
        subtitleTextStyle: TextStyle(color: kMuted, fontSize: 11),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: kSurface2,
        hintStyle: TextStyle(color: kMuted, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: kBorder)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: kBorder)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: kGreen)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: kGreen,
          foregroundColor: const Color(0xFF30251D),
          shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topLeft: Radius.circular(10), bottomRight: Radius.circular(10))),
          textStyle: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: .5),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: kGreen,
          side: BorderSide(color: kBorder),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: const BeveledRectangleBorder(borderRadius: BorderRadius.only(topLeft: Radius.circular(10), bottomRight: Radius.circular(10))),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: kGreen)),
      dialogTheme: DialogThemeData(
        backgroundColor: kSurface2,
        shape: BeveledRectangleBorder(
          borderRadius: BorderRadius.only(topLeft: Radius.circular(18), bottomRight: Radius.circular(18)),
          side: BorderSide(color: kBorder),
        ),
        titleTextStyle: TextStyle(color: kText, fontSize: 17, fontWeight: FontWeight.w800),
        contentTextStyle: TextStyle(color: kText, fontSize: 14),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: kSurface2,
        contentTextStyle: TextStyle(color: kText),
        shape: BeveledRectangleBorder(
          borderRadius: BorderRadius.only(topLeft: Radius.circular(10), bottomRight: Radius.circular(10)),
          side: BorderSide(color: kBorder),
        ),
      ),
      // خط‌های جداکنندهٔ پیش‌فرض سفید بودند و با تم نئونی نمی‌خواندند
      dividerTheme: DividerThemeData(color: kBorder, thickness: 1, space: 1),
      drawerTheme: DrawerThemeData(backgroundColor: kSurface, scrimColor: Color(0xAA000000)),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: kGreen),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? kGreen.withValues(alpha: 0.35) : kSurface2,
        ),
        trackOutlineColor: WidgetStatePropertyAll(kBorder),
      ),
      expansionTileTheme: ExpansionTileThemeData(textColor: kText, collapsedTextColor: kText),
    );
  }
}

/// پوستهٔ اصلی: صفحهٔ خانه + منوی کشویی. صفحات دیگر با Navigator باز می‌شوند
/// تا دکمهٔ Back اندروید درست کار کند.
class ZeusShell extends StatefulWidget {
  const ZeusShell({super.key});
  @override
  State<ZeusShell> createState() => _ZeusShellState();
}

class _ZeusShellState extends State<ZeusShell> with WidgetsBindingObserver {
  final c = ZeusController.I;
  bool _navigating = false; // جلوگیری از push دوبل با ضربهٔ سریع

  @override
  void initState() {
    WidgetsBinding.instance.addObserver(this);

    super.initState();
    c.addListener(_syncFx);
    // بعد از تعویض تم، رنگ لهجهٔ پس‌زمینه (که از تم قبلی مانده) دوباره محاسبه شود
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFx());
    c.boot();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    c.removeListener(_syncFx);
    super.dispose();
  }

  /// رنگ و سرعت پس‌زمینهٔ متحرک را با وضعیت واقعی اتصال هماهنگ می‌کند
  void _syncFx() {
    final Color col;
    if (c.connected && c.tunnel == TunnelState.ok) {
      col = kCyan;
    } else if (c.connected && c.tunnel == TunnelState.failed) {
      col = kRed;
    } else if (c.connected || c.connecting || c.conn == ConnState.disconnecting) {
      col = kAmber;
    } else {
      col = kMagenta;
    }
    zeusAccent.value = col;
    zeusActive.value = c.connected && c.tunnel == TunnelState.ok;
  }

  // ───────── SPA navigation (IndexedStack — صفحات زنده می‌مانند) ─────────
  int _tab = 0; // 0 خانه | 1 سرورها | 2 امنیت | 3 برنامه‌ها | 4 تنظیمات

  void _setTab(int i) {
    if (!mounted) return;
    if (_tab == i) return;
    setState(() => _tab = i);
  }

  /// صفحات فرعی (رایگان / برنامه‌ها) هنوز با route باز می‌شوند
  Future<void> _push(Widget page) async {
    if (_navigating || !mounted) return;
    _navigating = true;
    Future.delayed(const Duration(milliseconds: 500), () => _navigating = false);
    await Navigator.of(context).pushZeus(page);
  }

  void _popToHome() => _setTab(0);

  void _goServers() => _setTab(1);
  void _goSubs() => _push(SubsPage(onBack: () { final n = Navigator.of(context); if (n.canPop()) n.pop(); }, embed: false));
  void _goSettings() => _setTab(4);
  void _goLogs() => _setTab(2);
  void _goApps() => _setTab(3);
  void _goAppsLegacy() => _push(AppsPage(onBack: () {
        final nav = Navigator.of(context);
        if (nav.canPop()) nav.pop();
      }));






  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final paused = state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached;
    ZeusController.I.setUiPaused(paused);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _popToHome();
        },
        child: _shell(context),
      );

  Widget _shell(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(
              index: _tab,
              sizing: StackFit.expand,
              children: [
                HomePage(
                  onGoServers: _goServers,
                  onGoSettings: _goSettings,
                  onGoLogs: _goLogs,
                ),
                ServersPage(onBack: _popToHome, onGoSubs: _goSubs, embed: true),
                SecurityPage(onBack: _popToHome),
                AppsPage(onBack: _popToHome, embed: true),
                SettingsPage(onBack: _popToHome, onGoLogs: _goLogs, onGoApps: _goApps, embed: true),
              ],
            ),
          ),
          _spaDock(),
        ],
      ),
    );
  }

  /// داک پایین SPA — ناوبری تک‌صفحه‌ای حرفه‌ای
  Widget _spaDock() {
    final items = <(IconData, String)>[
      (Icons.home_rounded, 'خانه'),
      (Icons.public, 'سرورها'),
      (Icons.shield_outlined, 'امنیت'),
      (Icons.grid_view_rounded, 'برنامه‌ها'),
      (Icons.settings_outlined, 'تنظیمات'),
    ];
    return ListenableBuilder(
      listenable: c,
      builder: (_, __) {
        return Material(
      // soft cream dock
          color: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              color: kSurface.withValues(alpha: 0.94),
              border: Border(top: BorderSide(color: kBorder.withValues(alpha: 0.85))),
              boxShadow: [
                BoxShadow(color: kCyan.withValues(alpha: 0.12), blurRadius: 18, offset: const Offset(0, -2)),
              ],
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                child: Row(
                  textDirection: TextDirection.ltr,
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: _dockItem(
                          icon: items[i].$1,
                          label: items[i].$2,
                          selected: _tab == i,
                          onTap: () => _setTab(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _dockItem({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    String? badge,
  }) {
    // تب فعال: قهوه‌ای شکلاتی/طلایی مثل mockup کرم
    const activeBg = Color(0xFF3D2E22);
    const activeFg = Color(0xFFFFC94D);
    final color = selected ? activeFg : kMuted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: selected ? activeBg : Colors.transparent,
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: const Color(0xFFD6A344).withValues(alpha: 0.25),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 22, color: color),
                if (badge != null)
                  Positioned(
                    left: -10,
                    top: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD6A344),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        badge,
                        style: TextStyle(
                          fontSize: 9,
                          color: zc(0xFF2A1F16),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: color,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

}
