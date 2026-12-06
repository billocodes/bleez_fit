import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class NavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}

/// Frosted-glass floating nav with a sliding, draggable selection pill.
/// Replaces google_nav_bar, so that dependency can be removed.
///
/// Drag the pill left/right: it follows your finger, the icons highlight as
/// the pill passes over them, and on release it snaps to the nearest tab.
class FloatingNav extends StatefulWidget {
  static const height = 66.0;
  static const _bg = Color(0xFFE5EEFF);
  static const _pill = Color(0xFFD7E1FA);
  static const _active = Color(0xFF6993FF);

  final List<NavItem> items;
  final int currentIndex;
  final ValueChanged<int> onChanged;

  const FloatingNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onChanged,
  });

  @override
  State<FloatingNav> createState() => _FloatingNavState();
}

class _FloatingNavState extends State<FloatingNav> {
  /// Left edge of the pill while dragging. null = not dragging.
  double? _dragLeft;

  /// True while a finger is touching the bar (pill grows).
  bool _pressed = false;

  /// Tab the pill is currently over while dragging.
  int _hoverIndex = 0;

  int _indexFor(double left, double w) {
    final i = ((left + w / 2) / w).floor();
    return i.clamp(0, widget.items.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(33));
    final dragging = _dragLeft != null;
    final shownIndex = dragging ? _hoverIndex : widget.currentIndex;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: FloatingNav.height,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: FloatingNav._bg.withValues(alpha: 0.85),
              borderRadius: radius,
              border: Border.all(color: Colors.white.withValues(alpha: 0.6)),
            ),
            child: LayoutBuilder(
              builder: (context, c) {
                final w = c.maxWidth / widget.items.length;
                final maxLeft = c.maxWidth - w;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragDown: (_) => setState(() => _pressed = true),
                  onHorizontalDragStart: (_) {
                    setState(() {
                      _dragLeft = widget.currentIndex * w;
                      _hoverIndex = widget.currentIndex;
                    });
                  },
                  onHorizontalDragUpdate: (d) {
                    if (_dragLeft == null) return;
                    final next =
                    (_dragLeft! + d.delta.dx).clamp(0.0, maxLeft).toDouble();
                    final idx = _indexFor(next, w);
                    if (idx != _hoverIndex) HapticFeedback.selectionClick();
                    setState(() {
                      _dragLeft = next;
                      _hoverIndex = idx;
                    });
                  },
                  onHorizontalDragEnd: (_) => _finishDrag(w),
                  onHorizontalDragCancel: () => _finishDrag(w),
                  child: Stack(
                    children: [
                      AnimatedPositioned(
                        // No animation while the finger is moving the pill,
                        // smooth snap when it is released.
                        duration: dragging
                            ? Duration.zero
                            : const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                        left: _dragLeft ?? widget.currentIndex * w,
                        top: 0,
                        bottom: 0,
                        width: w,
                        child: AnimatedScale(
                          // Grows while touched, springs back on release.
                          scale: _pressed ? 1.1 : 1.0,
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutBack,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                            decoration: BoxDecoration(
                              color: _pressed
                                  ? Color.lerp(
                                  FloatingNav._pill, Colors.white, 0.35)
                                  : FloatingNav._pill,
                              borderRadius: BorderRadius.circular(27),
                              boxShadow: [
                                BoxShadow(
                                  color: FloatingNav._active.withValues(
                                      alpha: _pressed ? 0.25 : 0.0),
                                  blurRadius: 14,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (int i = 0; i < widget.items.length; i++)
                            SizedBox(
                              width: w,
                              child: _NavButton(
                                item: widget.items[i],
                                selected: i == shownIndex,
                                onTap: () {
                                  if (i == widget.currentIndex) return;
                                  HapticFeedback.selectionClick();
                                  widget.onChanged(i);
                                },
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  void _finishDrag(double w) {
    if (_pressed) setState(() => _pressed = false);
    if (_dragLeft == null) return;
    final target = _indexFor(_dragLeft!, w);
    setState(() => _dragLeft = null);
    if (target != widget.currentIndex) {
      widget.onChanged(target);
    }
  }
}

class _NavButton extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;

  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? FloatingNav._active : Colors.black45;

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedScale(
              scale: selected ? 1.1 : 1.0,
              duration: const Duration(milliseconds: 200),
              child: Icon(
                selected ? item.activeIcon : item.icon,
                color: color,
                size: 24,
              ),
            ),
            const SizedBox(height: 2),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
              child: Text(item.label, maxLines: 1),
            ),
          ],
        ),
      ),
    );
  }
}