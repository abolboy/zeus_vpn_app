import 'package:flutter/material.dart';
import 'package:rive/rive.dart' hide Image;

import 'theme.dart';

/// هیرو ZEUS: اگر assets/brand/zeus.riv باشد Rive، وگرنه عکس guardian.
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
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    DefaultAssetBundle.of(context).load('assets/brand/zeus.riv').then((_) {
      // فایل موجود است — Rive را نشان بده
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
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
    if (_failed) return _imageFallback();

    return SizedBox(
      height: widget.size,
      width: widget.size,
      child: RiveAnimation.asset(
        'assets/brand/zeus.riv',
        fit: BoxFit.contain,
      ),
    );
  }
}
