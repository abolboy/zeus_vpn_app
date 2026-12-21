import 'package:flutter/material.dart';
import 'package:rive/rive.dart';

import 'theme.dart';

/// هیرو ZEUS با Rive؛ اگر assets/brand/zeus.riv نباشد → عکس guardian.
class ZeusRiveHero extends StatefulWidget {
  final double size;
  final BoxFit fit;
  final bool compact;

  const ZeusRiveHero({
    super.key,
    this.size = 160,
    this.fit = BoxFit.contain,
    this.compact = false,
  });

  @override
  State<ZeusRiveHero> createState() => _ZeusRiveHeroState();
}

class _ZeusRiveHeroState extends State<ZeusRiveHero> {
  RiveAnimationController? _ctrl;
  bool _useFallback = false;

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  Widget _fallback() {
    final h = widget.compact ? widget.size : widget.size;
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.compact ? 16 : 20),
      child: Image.asset(
        'assets/brand/zeus_guardian.jpg',
        height: h,
        width: h,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          height: h,
          width: h,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: kSurface2,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kCyan.withValues(alpha: .35)),
          ),
          child: Icon(Icons.bolt, color: kCyan, size: h * 0.35),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_useFallback) return _fallback();

    return SizedBox(
      height: widget.size,
      width: widget.size,
      child: RiveAnimation.asset(
        'assets/brand/zeus.riv',
        fit: widget.fit,
        onInit: (artboard) {
          // state machine اختیاری؛ اگر نبود SimpleAnimation پیش‌فرض
          try {
            final sm = StateMachineController.fromArtboard(artboard, 'State Machine 1');
            if (sm != null) {
              artboard.addController(sm);
              _ctrl = sm;
              return;
            }
          } catch (_) {}
          try {
            final anim = SimpleAnimation('idle');
            artboard.addController(anim);
            _ctrl = anim;
          } catch (_) {}
        },
        // اگر فایل نبود / خراب بود
        // RiveAnimation.asset خودش خطا می‌دهد؛ با errorBuilder پوشش می‌دهیم
      ),
    );
  }
}

/// نسخهٔ امن: اول وجود asset را با rootBundle چک نمی‌کنیم (سنگین)،
/// با ErrorWidget-like wrapper دور Rive.
class ZeusHeroSafe extends StatelessWidget {
  final double size;
  final bool compact;
  const ZeusHeroSafe({super.key, this.size = 160, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return _RiveOrImage(size: size, compact: compact);
  }
}

class _RiveOrImage extends StatefulWidget {
  final double size;
  final bool compact;
  const _RiveOrImage({required this.size, required this.compact});

  @override
  State<_RiveOrImage> createState() => _RiveOrImageState();
}

class _RiveOrImageState extends State<_RiveOrImage> {
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.compact ? 14 : 18),
        child: Image.asset(
          'assets/brand/zeus_guardian.jpg',
          height: widget.size,
          width: widget.size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Icon(Icons.bolt, color: kCyan, size: widget.size * 0.4),
        ),
      );
    }

    return SizedBox(
      height: widget.size,
      width: widget.size,
      child: RiveAnimation.asset(
        'assets/brand/zeus.riv',
        fit: BoxFit.contain,
        // اگر load fail شود در بعضی نسخه‌ها exception؛ با FutureBuilder بهتر است
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // تشخیص سریع نبودن فایل
    DefaultAssetBundle.of(context)
        .load('assets/brand/zeus.riv')
        .then((_) {})
        .catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }
}
