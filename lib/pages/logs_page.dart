// lib/pages/logs_page.dart — نمایش لاگ‌های اتصال / هسته / سیستم
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/controller.dart';
import '../core/models.dart';
import '../ui/theme.dart';

class LogsPage extends StatefulWidget {
  final VoidCallback onBack;
  final bool embed;
  const LogsPage({super.key, required this.onBack, this.embed = false});
  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  final c = ZeusController.I;
  int _tab = 0; // 0 همه | 1 اتصال | 2 هسته | 3 سیستم
  bool _onlyProblems = false;

  static const _tabs = ['همه', 'اتصال', 'هسته', 'سیستم'];

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), backgroundColor: kSurface2));
  }

  LogKind? get _kind {
    switch (_tab) {
      case 1:
        return LogKind.connection;
      case 2:
        return LogKind.core;
      case 3:
        return LogKind.system;
    }
    return null;
  }

  List<LogEntry> get _filtered => c.logs.where((l) {
        if (_kind != null && l.kind != _kind) return false;
        if (_onlyProblems && l.level == LogLevel.info) return false;
        return true;
      }).toList();

  Color _levelColor(LogLevel l) {
    switch (l) {
      case LogLevel.error:
        return kRed;
      case LogLevel.warn:
        return kAmber;
      default:
        return kGreen;
    }
  }

  IconData _kindIcon(LogKind k) {
    switch (k) {
      case LogKind.connection:
        return Icons.swap_vert;
      case LogKind.core:
        return Icons.memory;
      default:
        return Icons.settings_suggest_outlined;
    }
  }

  Future<void> _copyAll() async {
    final list = _filtered;
    if (list.isEmpty) {
      _snack('لاگی برای کپی وجود ندارد');
      return;
    }
    final text = list.reversed
        .map((l) => '[${l.timeText}] [${l.levelText}] [${l.kind.name}] ${l.text}')
        .join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    _snack('${list.length} رکورد کپی شد');
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('پاک‌کردن لاگ‌ها'),
        content: const Text('همهٔ رکوردها حذف شوند؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('انصراف', style: TextStyle(color: kMuted))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: kRed, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('پاک کن'),
          ),
        ],
      ),
    );
    if (ok == true) c.clearLogs();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (_, __) {
        final list = _filtered;
        final errors = c.logs.where((l) => l.level == LogLevel.error).length;
        final warns = c.logs.where((l) => l.level == LogLevel.warn).length;
        return ZeusBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: ZeusHeader(
              title: widget.embed ? 'امنیت' : 'فعالیت و تحلیل',
              leading: widget.embed ? null : IconButton(icon: const Icon(Icons.arrow_forward), onPressed: widget.onBack),
              actions: [
                IconButton(tooltip: 'کپی همه', icon: const Icon(Icons.copy_all), onPressed: _copyAll),
                IconButton(
                  tooltip: 'پاک‌کردن',
                  icon: const Icon(Icons.delete_sweep_outlined, color: kRed),
                  onPressed: c.logs.isEmpty ? null : _confirmClear,
                ),
              ],
            ),
            body: Column(
              children: [
                // ───── داشبورد وضعیت (شبیه موکاپ فعالیت) ─────
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  child: Column(
                    children: [
                      GlassCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  c.connected ? Icons.verified_user_rounded : Icons.shield_outlined,
                                  color: c.connected && c.tunnel == TunnelState.ok ? kGreen : kMuted,
                                  size: 22,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    c.connected
                                        ? (c.tunnel == TunnelState.ok
                                            ? 'تونل سالم · ${c.duration}'
                                            : 'متصل · در حال بررسی تونل')
                                        : 'محافظت غیرفعال',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                      color: c.connected ? kText : kMuted,
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: !c.connected
                                        ? kMuted
                                        : (c.tunnel == TunnelState.ok ? kGreen : kAmber),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: _miniStat(
                                    Icons.download_rounded,
                                    fmtRate(c.downSpeed),
                                    'دانلود',
                                    kGreen,
                                  ),
                                ),
                                Expanded(
                                  child: _miniStat(
                                    Icons.upload_rounded,
                                    fmtRate(c.upSpeed),
                                    'آپلود',
                                    kBlue,
                                  ),
                                ),
                                Expanded(
                                  child: _miniStat(
                                    Icons.data_usage_rounded,
                                    fmtSize(c.downTotal + c.upTotal),
                                    'مصرف',
                                    kCyan,
                                  ),
                                ),
                                Expanded(
                                  child: _miniStat(
                                    Icons.timer_outlined,
                                    c.connected ? c.duration : '--',
                                    'مدت',
                                    kAmber,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      // نمودار زنده ترافیک (شبیه موکاپ فعالیت)
                      GlassCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Text('ترافیک زنده', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                                const Spacer(),
                                Container(width: 8, height: 8, decoration: BoxDecoration(color: kGreen, shape: BoxShape.circle)),
                                const SizedBox(width: 4),
                                Text('دانلود', style: TextStyle(color: kMuted, fontSize: 10)),
                                const SizedBox(width: 10),
                                Container(width: 8, height: 8, decoration: BoxDecoration(color: kBlue, shape: BoxShape.circle)),
                                const SizedBox(width: 4),
                                Text('آپلود', style: TextStyle(color: kMuted, fontSize: 10)),
                              ],
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 88,
                              width: double.infinity,
                              child: CustomPaint(
                                painter: _TrafficSparkPainter(
                                  down: List<int>.from(c.downHistory),
                                  up: List<int>.from(c.upHistory),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          StatBox(value: '${c.logs.length}', label: 'کل'),
                          const SizedBox(width: 8),
                          StatBox(value: '$warns', label: 'هشدار', color: warns == 0 ? kMuted : kAmber),
                          const SizedBox(width: 8),
                          StatBox(value: '$errors', label: 'خطا', color: errors == 0 ? kMuted : kRed),
                        ],
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: PillTabs(items: _tabs, index: _tab, onChanged: (i) => setState(() => _tab = i)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_outlined, size: 16, color: kMuted),
                      const SizedBox(width: 6),
                      Expanded(child: Text('فقط هشدارها و خطاها', style: TextStyle(fontSize: 12, color: kMuted))),
                      Switch(
                        value: _onlyProblems,
                        activeColor: kAmber,
                        onChanged: (v) => setState(() => _onlyProblems = v),
                      ),
                    ],
                  ),
                ),
                if (!c.settings.saveLogs)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline, size: 14, color: kAmber),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text('«ذخیرهٔ لاگ» در تنظیمات خاموش است؛ فقط هشدار و خطا ثبت می‌شود',
                              style: TextStyle(fontSize: 11, color: kAmber)),
                        ),
                      ],
                    ),
                  ),
                Expanded(child: _list(list)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _list(List<LogEntry> list) {
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.article_outlined, size: 48, color: kMuted),
            SizedBox(height: 10),
            Text('لاگی وجود ندارد', style: TextStyle(color: kMuted)),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      itemCount: list.length,
      itemBuilder: (_, i) => _row(list[i]),
    );
  }

  Widget _row(LogEntry l) {
    final col = _levelColor(l.level);
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      borderColor: l.level == LogLevel.error ? kRed.withValues(alpha: 0.5) : null,
      onTap: () {
        Clipboard.setData(ClipboardData(text: '[${l.timeText}] ${l.text}'));
        _snack('کپی شد');
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: col.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
            child: Icon(_kindIcon(l.kind), size: 16, color: col),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(l.timeText,
                        style: TextStyle(color: kMuted, fontSize: 11, fontFeatures: [FontFeature.tabularFigures()])),
                    const SizedBox(width: 8),
                    StatusBadge(l.levelText, color: col),
                    const SizedBox(width: 6),
                    Text(l.kind.name, style: TextStyle(color: kMuted, fontSize: 10)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  l.text,
                  textDirection: _isLatin(l.text) ? TextDirection.ltr : TextDirection.rtl,
                  style: const TextStyle(fontSize: 12.5, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static bool _isLatin(String s) => !RegExp(r'[\u0600-\u06FF]').hasMatch(s);

  Widget _miniStat(IconData icon, String value, String label, Color col) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        children: [
          Icon(icon, size: 16, color: col),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: kText),
          ),
          Text(label, style: TextStyle(color: kMuted, fontSize: 10)),
        ],
      ),
    );
  }

}


class _TrafficSparkPainter extends CustomPainter {
  final List<int> down;
  final List<int> up;
  _TrafficSparkPainter({required this.down, required this.up});

  @override
  void paint(Canvas canvas, Size s) {
    final grid = Paint()
      ..color = kBorder
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = s.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(s.width, y), grid);
    }
    final vals = <int>[...down, ...up];
    final maxV = vals.isEmpty ? 1 : max(1, vals.reduce(max));
    void drawLine(List<int> d, Color col) {
      if (d.length < 2) return;
      final path = Path();
      for (var i = 0; i < d.length; i++) {
        final x = s.width * i / (d.length - 1);
        final y = s.height - (d[i] / maxV) * s.height * 0.88;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = col.withValues(alpha: 0.9)
          ..strokeCap = StrokeCap.round,
      );
      final fill = Path.from(path)
        ..lineTo(s.width, s.height)
        ..lineTo(0, s.height)
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [col.withValues(alpha: 0.28), col.withValues(alpha: 0)],
          ).createShader(Offset.zero & s),
      );
    }

    drawLine(up, kBlue);
    drawLine(down, kGreen);
  }

  @override
  bool shouldRepaint(covariant _TrafficSparkPainter old) => true;
}
