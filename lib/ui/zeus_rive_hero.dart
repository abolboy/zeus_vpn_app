import 'package:flutter/material.dart';
import 'package:rive/rive.dart' hide Image;

import 'theme.dart';

/// هیرو ZEUS: پیش‌فرض عکس؛ فقط اگر zeus.riv واقعاً لود شد → Rive.
class ZeusHeroSafe extends StatefulWidget {
  final double size;
  final bool compact;

  const ZeusHeroSafe({
    super.key,
    this.size = 160,
    this.compact = false,
  });

  @override
  State<ZeusHeroSafe> createState() => _ZeusHeroSafeState();
}

class _ZeusHeroSafeState extends State<ZeusHeroSafe> {
  bool _useRive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryRive());
  }

  Future<void> _tryRive() async {
    try {
      await DefaultAssetBundle.of(context).load('assets/brand/zeus.riv');
      if (mounted) setState(() => _useRive = true);
    } catch (_) {
      // فایل نیست یا خراب — روی عکس می‌مانیم
    }
  }

  Widget _imageFallback() {
    final r = widget.compact ? 14.0 : 18.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(r),
      child: Image.asset(
        'assets/brand/zeus_guardian.jpg',
        height: widget.size,
        width: widget.size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Icon(
          Icons.bolt,
          color: kCyan,
          size: widget.size * 0.4,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_useRive) return _imageFallback();
    return SizedBox(
      height: widget.size,
      width: widget.size,
      child: const RiveAnimation.asset(
        'assets/brand/zeus.riv',
        fit: BoxFit.contain,
      ),
    );
  }
}
