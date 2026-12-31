// lib/pages/subs_page.dart — مدیریت اشتراک‌ها
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/controller.dart';
import '../core/models.dart';
import '../ui/mock.dart';
import '../ui/theme.dart';

class SubsPage extends StatefulWidget {
  final VoidCallback onBack;
  final bool embed;
  const SubsPage({super.key, required this.onBack, this.embed = false});
  @override
  State<SubsPage> createState() => _SubsPageState();
}

class _SubsPageState extends State<SubsPage> {
  final c = ZeusController.I;

  void _snack(String m, {bool err = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m),
      backgroundColor: err ? kRed.withValues(alpha: 0.9) : kSurface2,
    ));
  }

  Future<void> _add(String url) async {
    final err = await c.addSub(url);
    if (err != null) {
      _snack(err, err: true);
    } else {
      _snack('پروفایل اضافه شد');
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final t = (data?.text ?? '').trim();
    if (t.isEmpty) {
      _snack('کلیپ‌بورد خالی است', err: true);
      return;
    }
    // همان منطق addSub: اشتراک https یا لینک تکی vless/vmess/trojan/ss/…
    final err = await c.addSub(t);
    if (err != null) {
      _snack(err, err: true);
    } else {
      _snack('اضافه شد');
    }
  }

  Future<void> _manualDialog() async {
    final ctl = TextEditingController();
    final url = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('افزودن پروفایل یا کانفیگ'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: TextInputType.url,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(hintText: 'https://… یا vless:// / vmess:// / trojan:// / ss://'),
          maxLines: 6,
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('انصراف', style: TextStyle(color: kMuted))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('افزودن')),
        ],
      ),
    );
    // dispose فوری هنگام انیمیشن بستن دیالوگ خطای «used after disposed» می‌دهد
    Future.delayed(const Duration(milliseconds: 400), ctl.dispose);
    if (url != null && url.trim().isNotEmpty) await _add(url);
  }

  Future<void> _refresh() async {
    final msg = await c.syncAll();
    if (!mounted) return;
    if (msg != null) {
      _snack(msg, err: true);
    } else {
      _snack('به‌روزرسانی انجام شد');
    }
  }

  Future<void> _confirmRemove(SubRecord s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف پروفایل'),
        content: Text('«${s.name.isEmpty ? s.url : s.name}» حذف شود؟ سرورهای آن از لیست پاک می‌شوند.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('انصراف', style: TextStyle(color: kMuted))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kRed, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok == true) await c.removeSub(s);
  }

  String _ago(DateTime? t) {
    if (t == null) return 'هنوز همگام نشده';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'همین الان';
    if (d.inHours < 1) return '${d.inMinutes} دقیقه پیش';
    if (d.inDays < 1) return '${d.inHours} ساعت پیش';
    return '${d.inDays} روز پیش';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (_, __) {
        return ZeusBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: mockAppBar('پروفایل‌ها', 'مدیریت پروفایل‌ها و کانفیگ‌ها', onBack: widget.onBack, actions: [
              IconButton(icon: const Icon(Icons.add_circle_rounded, size: 30), onPressed: _manualDialog),
            ]),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                const SectionLabel('مدیریت پروفایل‌ها'),
                ZeusTile(
                  leading: const MockIcon(Icons.link_rounded, Color(0xFF1E88E5)),
                  title: 'افزودن لینک',
                  subtitle: 'وارد کردن لینک کانفیگ',
                  onTap: c.loadingSubs ? null : _pasteFromClipboard,
                ),
                ZeusTile(
                  leading: const MockIcon(Icons.tune_rounded, Color(0xFF1E88E5)),
                  title: 'وارد کردن کانفیگ',
                  subtitle: 'از فایل یا متن',
                  onTap: c.loadingSubs ? null : _manualDialog,
                ),
                ZeusTile(
                  leading: const MockIcon(Icons.sync_rounded, Color(0xFF19B96B)),
                  title: 'به‌روزرسانی پروفایل‌ها',
                  subtitle: 'دریافت آخرین نسخه‌ها',
                  trailing: c.loadingSubs
                      ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: kGreen))
                      : Icon(Icons.chevron_left, color: kMuted),
                  onTap: (c.loadingSubs || c.subs.isEmpty) ? null : _refresh,
                ),
                ZeusTile(
                  icon: Icons.backup_outlined,
                  title: 'پشتیبان‌گیری (کپی)',
                  subtitle: 'پروفایل‌ها و تنظیمات اتصال در یک متن',
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: c.exportBackup()));
                    _snack('پشتیبان کپی شد؛ کلید سرورهای دستی داخلش است، برای کسی نفرستید');
                  },
                ),
                ZeusTile(
                  icon: Icons.restore,
                  title: 'بازیابی از کلیپ‌بورد',
                  subtitle: 'متنی که با ZEUS-BACKUP شروع می‌شود',
                  onTap: _restore,
                ),
                ZeusTile(
                  icon: Icons.ios_share,
                  title: 'کپی همهٔ لینک‌ها (TXT)',
                  subtitle: 'هر سرور در یک خط، برای اشتراک‌گذاری',
                  onTap: c.nodes.isEmpty
                      ? null
                      : () {
                          Clipboard.setData(ClipboardData(text: c.exportLinks()));
                          _snack('${c.nodes.length} لینک کپی شد');
                        },
                ),

                if (c.subs.isNotEmpty) ...[
                  const SectionLabel('پروفایل‌های ذخیره‌شده'),
                  ...c.subs.asMap().entries.map((e) => _subTile(e.key, e.value)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _kv(String k, String v) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(color: kMuted, fontSize: 11)),
          const SizedBox(height: 3),
          Text(v, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: kGreen)),
        ],
      );

  Future<void> _restore() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final err = await c.importBackup(data?.text ?? '');
    _snack(err ?? 'پشتیبان بازیابی شد', err: err != null);
  }

  String _usage(SubRecord s) {
    final parts = <String>[
      if (s.total > 0) '${fmtSize(s.used)} از ${fmtSize(s.total)}',
    ];
    if (s.expire > 0) {
      final d = DateTime.fromMillisecondsSinceEpoch(s.expire * 1000);
      parts.add('انقضا ${d.year}/${d.month}/${d.day}');
    }
    return parts.isEmpty ? '' : '\n${parts.join(' • ')}';
  }

  Future<void> _updateOne(SubRecord s) async {
    final err = await c.syncAll(only: s);
    _snack(err ?? 'به‌روز شد', err: err != null);
  }

  Future<void> _rename(SubRecord s) async {
    final ctl = TextEditingController(text: s.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('نام اشتراک'),
        content: TextField(controller: ctl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('ذخیره')),
        ],
      ),
    );
    if (name != null) await c.renameSub(s, name);
  }

  Widget _subTile(int i, SubRecord s) {
    final title = s.name.isEmpty ? (Uri.tryParse(s.url)?.host ?? s.url) : s.name;
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: (s.lastOk ? kGreen : kRed).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('S${i + 1}', style: TextStyle(color: s.lastOk ? kGreen : kRed, fontWeight: FontWeight.w800, fontSize: 12)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  s.lastOk
                      ? '${s.nodeCount} سرور • ${_ago(s.lastSync)}${_usage(s)}'
                      : '${c.subErrors[s.url] ?? 'دریافت ناموفق'} • سرورهای قبلی حفظ شدند',
                  style: TextStyle(color: s.lastOk ? kMuted : kRed, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'به‌روزرسانی',
            onPressed: c.loadingSubs ? null : () => _updateOne(s),
            icon: Icon(Icons.sync_rounded, color: kGreen, size: 20),
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: kMuted, size: 20),
            onSelected: (v) {
              if (v == 'rename') _rename(s);
              if (v == 'copy') {
                Clipboard.setData(ClipboardData(text: s.url));
                _snack('لینک کپی شد');
              }
              if (v == 'delete') _confirmRemove(s);
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'rename', child: Text('تغییر نام')),
              PopupMenuItem(value: 'copy', child: Text('کپی لینک')),
              PopupMenuItem(value: 'delete', child: Text('حذف')),
            ],
          ),
        ],
      ),
    );
  }
}
