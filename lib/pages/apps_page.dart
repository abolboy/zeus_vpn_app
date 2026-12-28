// lib/pages/apps_page.dart — برنامه‌های مستثنی از VPN (Per-app routing)
//
// برنامه‌هایی که اینجا تیک می‌خورند ترافیکشان از تونل عبور نمی‌کند (مستقیم می‌روند).
// تغییر فقط در اتصال بعدی اعمال می‌شود.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:installed_apps/installed_apps.dart';

import '../core/controller.dart';
import '../core/iran_apps.dart';
import '../ui/theme.dart';

class _AppRow {
  final String name;
  final String packageName;
  final Uint8List? icon;
  const _AppRow({required this.name, required this.packageName, this.icon});
}

class AppsPage extends StatefulWidget {
  final VoidCallback onBack;
  final bool embed;
  const AppsPage({super.key, required this.onBack, this.embed = false});
  @override
  State<AppsPage> createState() => _AppsPageState();
}

class _AppsPageState extends State<AppsPage> {
  final c = ZeusController.I;
  final _search = TextEditingController();
  List<_AppRow> _apps = const [];
  bool _loading = true;
  bool _system = false;
  int _appFilter = 0; // 0 همه | 1 از طریق VPN | 2 مستقیم
  String? _error;
  bool _hinted = false;
  bool _fallback = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _fallback = false;
    });
    try {
      // بدون آیکون اول — سریع‌تر و پایدارتر روی Android 11+
      final list = await InstalledApps.getInstalledApps(
        excludeSystemApps: !_system,
        withIcon: false,
      ).timeout(const Duration(seconds: 8), onTimeout: () => <AppInfo>[]);

      var rows = <_AppRow>[
        for (final a in list)
          _AppRow(
            name: (a.name ?? a.packageName).toString(),
            packageName: a.packageName,
            icon: a.icon,
          ),
      ];

      // اگر خالی بود: fallback لیست ایران + پکیج‌های انتخاب‌شده
      if (rows.isEmpty) {
        final pkgs = <String>{
          ...kIranAppPackages,
          ...c.settings.bypassApps,
        };
        rows = [
          for (final pkg in pkgs)
            _AppRow(
              name: pkg.split('.').last,
              packageName: pkg,
            ),
        ];
        _fallback = true;
      }

      rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _apps = rows;
        _loading = false;
      });
      // آیکون‌ها را بعداً پر کن تا UI سریع باز شود
      if (!_fallback) {
        // ignore: unawaited_futures
        _fillIcons();
      }
    } catch (e) {
      // fallback کامل
      final pkgs = <String>{
        ...kIranAppPackages,
        ...c.settings.bypassApps,
      };
      final rows = [
        for (final pkg in pkgs)
          _AppRow(name: pkg.split('.').last, packageName: pkg),
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _apps = rows;
        _fallback = true;
        _loading = false;
        _error = null;
      });
    }
  }


  Future<void> _fillIcons() async {
    // حداکثر ۴۰ آیکون — UI را مسدود نمی‌کند
    final n = _apps.length < 40 ? _apps.length : 40;
    for (var i = 0; i < n; i++) {
      if (!mounted) return;
      final pkg = _apps[i].packageName;
      if (_apps[i].icon != null) continue;
      try {
        final dynamic info = await InstalledApps.getAppInfo(pkg)
            .timeout(const Duration(milliseconds: 900));
        final bytes = info == null ? null : (info.icon as Uint8List?);
        if (bytes == null || !mounted) continue;
        setState(() {
          if (i >= _apps.length) return;
          if (_apps[i].packageName != pkg) return;
          final copy = List<_AppRow>.from(_apps);
          copy[i] = _AppRow(
            name: _apps[i].name,
            packageName: pkg,
            icon: bytes,
          );
          _apps = copy;
        });
      } catch (_) {
        // نادیده — بعضی پکیج‌ها آیکون نمی‌دهند
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

    Set<String> get _selected => c.settings.bypassApps.toSet();

  void _applyIranList() {
    final cur = c.settings.bypassApps;
    final before = cur.length;
    for (final p in kIranAppPackages) {
      if (!cur.contains(p)) cur.add(p);
    }
    c.settings.autoBypassIranApps = true;
    c.saveSettings();
    c.refresh();
    setState(() {});
    final added = c.settings.bypassApps.length - before;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(added > 0 ? '$added بسته اضافه شد' : 'لیست از قبل اعمال شده'),
    ));
  }

  void _toggle(String pkg) {
    final cur = c.settings.bypassApps;
    if (cur.contains(pkg)) {
      cur.remove(pkg);
    } else {
      cur.add(pkg);
    }
    c.saveSettings();
    c.refresh();
    setState(() {});
    if ((c.connected || c.connecting) && !_hinted) {
      _hinted = true;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('تغییر در اتصال بعدی اعمال می‌شود'),
      ));
    }
  }

  List<_AppRow> get _visible {
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return _apps;
    return _apps
        .where((a) =>
            a.name.toLowerCase().contains(q) ||
            a.packageName.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final sel = _selected;
    final list = _visible;
    return ZeusBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: ZeusHeader(
          title: 'برنامه‌ها',
          leading: widget.embed
              ? null
              : IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: widget.onBack,
                ),
          actions: [
            IconButton(
              tooltip: _system ? 'پنهان کردن سیستمی' : 'نمایش سیستمی',
              icon: Icon(_system ? Icons.visibility : Icons.visibility_off_outlined),
              onPressed: () {
                _system = !_system;
                _load();
              },
            ),
            IconButton(
              tooltip: 'اعمال لیست اپ‌های ایرانی',
              icon: const Icon(Icons.flag_outlined),
              onPressed: _applyIranList,
            ),
            IconButton(
              tooltip: 'پاک کردن انتخاب‌ها',
              icon: const Icon(Icons.clear_all),
              onPressed: sel.isEmpty
                  ? null
                  : () {
                      c.settings.bypassApps.clear();
                      c.saveSettings();
                      c.refresh();
                      setState(() {});
                    },
            ),
            IconButton(
              tooltip: 'تازه‌سازی',
              icon: const Icon(Icons.refresh),
              onPressed: _load,
            ),
          ],
        ),
        body: Column(
          children: [
            if (_fallback)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: GlassCard(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    'فهرست کامل دستگاه در دسترس نبود — لیست پیشنهادی اپ‌های ایرانی نمایش داده می‌شود. دکمه پرچم برای اعمال همه.',
                    style: TextStyle(color: kMuted, fontSize: 12),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: GlassCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: 'جستجوی برنامه…',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(_search.clear),
                          ),
                  ),
                ),
              ),
            ),
            // تب‌های موکاپ: مسدود(مستقیم) / مجاز(VPN) / همه
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  for (final e in [
                    (2, 'مسدود'),
                    (1, 'مجاز'),
                    (0, 'همه'),
                  ])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        label: Text(e.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        selected: _appFilter == e.$1,
                        onSelected: (_) => setState(() => _appFilter = e.$1),
                        selectedColor: const Color(0xFFD6A344).withValues(alpha: .22),
                        backgroundColor: kSurface2,
                        side: BorderSide(
                          color: _appFilter == e.$1 ? const Color(0xFFD6A344) : kBorder,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ],
              ),
            ),
            Expanded(child: _body(list, sel)),
          ],
        ),
      ),
    );
  }

  Widget _body(List<_AppRow> list, Set<String> sel) {
    // فیلتر تب
    if (_appFilter == 1) {
      list = list.where((a) => !sel.contains(a.packageName)).toList();
    } else if (_appFilter == 2) {
      list = list.where((a) => sel.contains(a.packageName)).toList();
    }
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFD6A344)),
      );
    }
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'برنامه‌ای پیدا نشد',
              style: TextStyle(color: kMuted),
            ),
            const SizedBox(height: 12),
            NeonButton(label: 'تلاش دوباره', icon: Icons.refresh, onTap: _load),
            const SizedBox(height: 8),
            NeonButton(
              outlined: true,
              label: 'اعمال لیست ایران',
              icon: Icons.flag_outlined,
              onTap: _applyIranList,
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      itemCount: list.length,
      itemBuilder: (_, i) {
        final a = list[i];
        final on = sel.contains(a.packageName);
        return GlassCard(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          borderColor: on ? kGreen.withValues(alpha: .6) : null,
          onTap: () => _toggle(a.packageName),
          child: Row(
            children: [
              SizedBox(
                width: 38,
                height: 38,
                child: a.icon == null
                    ? Icon(Icons.android, color: kMuted)
                    : Image.memory(
                        a.icon!,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.medium,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      on ? 'مستقیم' : 'از طریق VPN',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: on ? kMuted : kGreen,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: !on, // روشن = از طریق VPN (خارج از bypass)
                activeColor: const Color(0xFF19B96B),
                onChanged: (_) => _toggle(a.packageName),
              ),
            ],
          ),
        );
      },
    );
  }
}
