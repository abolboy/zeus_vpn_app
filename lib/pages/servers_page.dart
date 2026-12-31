// lib/pages/servers_page.dart — سرورها به سبک v2rayNG + ابزار هوشمند
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/controller.dart';
import '../core/models.dart';
import '../core/singbox_core.dart';
import '../ui/theme.dart';

const _gold = Color(0xFFD6A344);
const _ok = Color(0xFF159A5B);

class ServersPage extends StatefulWidget {
  final VoidCallback onBack;
  final bool embed;
  final VoidCallback onGoSubs;
  const ServersPage({super.key, required this.onBack, required this.onGoSubs, this.embed = false});
  @override
  State<ServersPage> createState() => _ServersPageState();
}

class _ServersPageState extends State<ServersPage> {
  final c = ZeusController.I;
  final _search = TextEditingController();
  String _group = '';
  bool _healthyOnly = false;
  bool _acting = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _snack(String? m) {
    if (!mounted || m == null) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  /// کلید تب → نام؛ S1… اشتراک‌ها و M دستی
  Map<String, String> get _groups => {
        for (var i = 0; i < c.subs.length; i++)
          'S${i + 1}': c.subs[i].name.isNotEmpty ? c.subs[i].name : (Uri.tryParse(c.subs[i].url)?.host ?? 'اشتراک'),
        if (c.nodes.any((n) => n.subTag == 'M')) 'M': 'دستی',
      };

  List<ServerNode> get _inGroup => c.nodes.where((n) => _group.isEmpty || n.subTag == _group).toList();

  List<ServerNode> get _visible {
    final q = _search.text.trim().toLowerCase();
    return _inGroup
        .where((n) => !_healthyOnly || n.pingMs >= 0)
        .where((n) => q.isEmpty || n.displayName.toLowerCase().contains(q) || n.host.toLowerCase().contains(q))
        .toList();
  }

  String _address(ServerNode n) {
    final p = n.host.split('.');
    final ip = p.length == 4 && int.tryParse(p.last) != null;
    return '${ip ? '${p[0]}.${p[1]}.${p[2]}.***' : n.host}:${n.port}';
  }

  String _kind(ServerNode n) {
    final net = Uri.tryParse(n.rawUri)?.queryParameters['type'];
    return [n.subtitle, if (net != null && net != 'tcp') net].join(' • ');
  }

  Future<void> _select(ServerNode n) async {
    HapticFeedback.selectionClick();
    _snack(await c.selectNode(n));
  }

  /// فقط با لمس کاربر: سریع‌ترین سرور همین تب
  Future<void> _connectBest() async {
    if (_acting || c.busy) return;
    final good = _inGroup.where((n) => n.pingMs >= 0).toList()..sort((a, b) => a.pingMs.compareTo(b.pingMs));
    if (good.isEmpty) {
      _snack('اول پینگ این تب را بزنید');
      return;
    }
    setState(() => _acting = true);
    try {
      if (c.connected || c.connecting) await c.disconnect();
      await c.selectNode(good.first, reconnect: false);
      _snack(await c.connect() ?? 'اتصال به ${good.first.displayName}');
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _menu(String v) async {
    switch (v) {
      case 'update':
        if (_group.startsWith('S')) {
          _snack(await c.syncAll(only: c.subs[int.parse(_group.substring(1)) - 1]) ?? 'به‌روز شد');
        }
      case 'updateAll':
        _snack(await c.syncAll() ?? 'به‌روز شد');
      case 'best':
        await _connectBest();
      case 'healthy':
        setState(() => _healthyOnly = !_healthyOnly);
      case 'dedupe':
        _snack('${await c.removeDuplicates()} سرور تکراری حذف شد');
      case 'export':
        await Clipboard.setData(ClipboardData(text: _visible.map((n) => n.rawUri).join('\n')));
        _snack('لینک‌ها کپی شد (شامل کلیدها)');
    }
  }

  void _qr(ServerNode n) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: kSurface2,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(n.displayName, maxLines: 2, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ColoredBox(color: Colors.white, child: QrImageView(data: n.rawUri, size: 220)),
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: n.rawUri));
                  Navigator.pop(ctx);
                },
                icon: const Icon(Icons.copy),
                label: const Text('کپی لینک'),
              ),
            ]),
          ),
        ),
      );

  Future<void> _rowMenu(String v, ServerNode n) async {
    switch (v) {
      case 'ping':
        await c.pingOne(n);
      case 'share':
        _qr(n);
      case 'fav':
        await c.toggleFavorite(n);
      case 'chain':
        if (canBeChain(n.rawUri)) {
          await c.setChain(n.rawUri);
          _snack('سرور واسطه تنظیم شد');
        } else {
          _snack('این پروتکل نمی‌تواند واسطه باشد');
        }
      case 'delete':
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('حذف سرور'),
            content: Text(n.displayName),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
            ],
          ),
        );
        if (yes == true) await c.removeNode(n);
    }
  }

  PopupMenuItem<String> _item(String v, String t) => PopupMenuItem(value: v, child: Text(t));

  Widget _row(ServerNode n) {
    final sel = n.rawUri == c.selUri;
    final probing = c.pingingUris.contains(n.rawUri);
    final ms = n.pingMs;
    final delay = probing
        ? '…'
        : ms >= 0
            ? '$ms ms${n.viaTcp ? ' tcp' : ''}'
            : (ms == -1 ? 'بی‌پاسخ' : '');
    final color = ms < 0 ? Colors.red : (ms < 600 ? _ok : (ms < 1500 ? kAmber : Colors.deepOrange));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: sel ? const Color(0xFFFFF0D2) : const Color(0xFFFBF0E3),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: sel ? _gold : Colors.white, width: sel ? 2 : 1),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _select(n),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
            child: Row(textDirection: TextDirection.ltr, children: [
              PopupMenuButton<String>(
                icon: Icon(Icons.more_vert, color: kMuted),
                onSelected: (v) => _rowMenu(v, n),
                itemBuilder: (_) => [
                  _item('ping', 'تست این سرور'),
                  _item('share', 'اشتراک‌گذاری / QR'),
                  _item('fav', n.favorite ? 'حذف از علاقه‌مندی' : 'علاقه‌مندی'),
                  _item('chain', 'سرور واسطه'),
                  _item('delete', 'حذف'),
                ],
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, textDirection: TextDirection.ltr, children: [
                  Text('${n.favorite ? '★ ' : ''}${n.displayName}',
                      textDirection: TextDirection.ltr,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: kText, fontSize: 14, fontWeight: FontWeight.w800)),
                  Text(_address(n), textDirection: TextDirection.ltr, style: TextStyle(color: kMuted, fontSize: 12)),
                  Row(textDirection: TextDirection.ltr, children: [
                    Expanded(
                      child: Text(_kind(n),
                          textDirection: TextDirection.ltr,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFA9761F), fontSize: 12)),
                    ),
                    Text(delay, style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w900)),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: c,
        builder: (context, _) {
          final groups = _groups;
          if (!groups.containsKey(_group)) _group = groups.isEmpty ? '' : groups.keys.first;
          final list = _visible;
          final good = _inGroup.where((n) => n.pingMs >= 0).map((n) => n.pingMs).toList()..sort();
          final on = c.connected || c.connecting;
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded), onPressed: widget.onBack),
              title: const Text('سرورها'),
              actions: [
                IconButton(
                    tooltip: 'تست تأخیر واقعی این تب',
                    icon: const Icon(Icons.speed_rounded),
                    onPressed: c.pinging ? null : () => c.pingAll(only: _inGroup)),
                IconButton(tooltip: 'افزودن', icon: const Icon(Icons.add_rounded), onPressed: widget.onGoSubs),
                PopupMenuButton<String>(
                  onSelected: _menu,
                  itemBuilder: (_) => [
                    _item('best', 'اتصال به سریع‌ترین'),
                    if (_group.startsWith('S')) _item('update', 'به‌روزرسانی این اشتراک'),
                    _item('updateAll', 'به‌روزرسانی همه'),
                    _item('healthy', _healthyOnly ? 'نمایش همهٔ سرورها' : 'فقط سرورهای سالم'),
                    _item('dedupe', 'حذف تکراری‌ها'),
                    _item('export', 'کپی لینک‌های این تب'),
                  ],
                ),
              ],
            ),
            body: Column(children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(hintText: 'جستجو…', prefixIcon: Icon(Icons.search), isDense: true),
                ),
              ),
              if (groups.length > 1)
                SizedBox(
                  height: 48,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(6), children: [
                    for (final g in groups.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          selected: g.key == _group,
                          selectedColor: _gold,
                          label: Text('${g.value} (${c.nodes.where((n) => n.subTag == g.key).length})'),
                          onSelected: (_) => setState(() => _group = g.key),
                        ),
                      ),
                  ]),
                ),
              if (c.pinging || c.loadingSubs)
                LinearProgressIndicator(value: c.pinging && c.pingTotal > 0 ? c.pingDone / c.pingTotal : null),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text(
                  c.pinging
                      ? 'در حال سنجش ${c.pingDone} از ${c.pingTotal}'
                      : c.pingHint ??
                          '${_inGroup.length} سرور${good.isEmpty ? '' : ' • ${good.length} سالم • بهترین ${good.first} ms'}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: kMuted, fontSize: 12),
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? Center(child: Text('سروری نیست', style: TextStyle(color: kMuted)))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        itemCount: list.length,
                        itemBuilder: (_, i) => _row(list[i]),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      c.connected ? 'متصل • ${c.duration}' : (c.connecting ? 'در حال اتصال…' : 'قطع'),
                      style: TextStyle(color: kText, fontWeight: FontWeight.w800),
                    ),
                  ),
                  FloatingActionButton.small(
                    heroTag: 'servers-power',
                    backgroundColor: on ? _ok : _gold,
                    onPressed: () async => _snack(await c.toggle()),
                    child: Icon(on ? Icons.stop_rounded : Icons.play_arrow_rounded, color: Colors.white),
                  ),
                ]),
              ),
            ]),
          );
        },
      );
}
