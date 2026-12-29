// lib/ui/mock.dart — اجزای مشترک طرح کرم‌ـ‌طلایی
import 'package:flutter/material.dart';

import 'theme.dart';

AppBar mockAppBar(String title, String sub, {VoidCallback? onBack, List<Widget>? actions}) => AppBar(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: (actions?.length ?? 0) < 3,
      automaticallyImplyLeading: false,
      titleSpacing: 4,
      leading: onBack == null ? null : IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded), onPressed: onBack),
      actions: actions,
      title: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: kText, fontSize: 18, fontWeight: FontWeight.w900)),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: kMuted, fontSize: 11)),
        ],
      ),
    );

class MockIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  const MockIcon(this.icon, this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color.lerp(color, Colors.white, .25)!, Color.lerp(color, Colors.black, .25)!],
          ),
          boxShadow: softInflated(elev: 6),
        ),
        child: Icon(icon, color: Colors.white, size: 26),
      );
}

class MockSegment extends StatelessWidget {
  final List<(int, String)> items;
  final int value;
  final ValueChanged<int> onChanged;
  const MockSegment({super.key, required this.items, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (final e in items)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(e.$1),
                child: Container(
                  height: 44,
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: value == e.$1 ? const Color(0xFF6B4A22) : const Color(0xFFF8EBDD),
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: softInflated(elev: 6),
                  ),
                  child: Text(e.$2,
                      style: TextStyle(
                        color: value == e.$1 ? const Color(0xFFFFD36A) : kText,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      )),
                ),
              ),
            ),
        ],
      );
}
