import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SpeedDialAction {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const SpeedDialAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
}

/// Speed dial with labels, a tap-to-dismiss scrim and staggered animation.
/// Must be a direct child of a [Stack] (it returns a [Positioned.fill]).
/// Use a GlobalKey<SpeedDialState> to close it from outside (e.g. back button).
class SpeedDial extends StatefulWidget {
  final List<SpeedDialAction> actions;
  final double bottom;
  final double right;
  final ValueChanged<bool>? onOpenChanged;

  const SpeedDial({
    super.key,
    required this.actions,
    required this.bottom,
    this.right = 16,
    this.onOpenChanged,
  });

  @override
  State<SpeedDial> createState() => SpeedDialState();
}

class SpeedDialState extends State<SpeedDial>
    with SingleTickerProviderStateMixin {
  static const fabSize = 64.0;
  static const _miniSize = 52.0;
  static const _spacing = 64.0;
  static const _fabColor = Color(0xFF4C7DFF);

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
    reverseDuration: const Duration(milliseconds: 220),
  );

  late final List<CurvedAnimation> _curves = [
    for (int i = 0; i < widget.actions.length; i++)
      CurvedAnimation(
        parent: _c,
        curve: Interval((i / widget.actions.length) * 0.5, 1.0,
            curve: Curves.easeOutCubic),
        reverseCurve: Curves.easeInCubic,
      ),
  ];

  bool _open = false;
  bool get isOpen => _open;

  @override
  void dispose() {
    for (final c in _curves) {
      c.dispose();
    }
    _c.dispose();
    super.dispose();
  }

  void _set(bool open) {
    if (open == _open) return;
    setState(() => _open = open);
    open ? _c.forward() : _c.reverse();
    widget.onOpenChanged?.call(open);
  }

  void toggle() {
    HapticFeedback.selectionClick();
    _set(!_open);
  }

  void close() => _set(false);

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Stack(
        children: [
          // Scrim
          Positioned.fill(
            child: IgnorePointer(
              ignoring: !_open,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: close,
                child: FadeTransition(
                  opacity: _c,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.25),
                  ),
                ),
              ),
            ),
          ),

          // Action buttons
          for (int i = 0; i < widget.actions.length; i++) _buildItem(i),

          // Main FAB
          Positioned(
            right: widget.right,
            bottom: widget.bottom,
            child: _buildFab(),
          ),
        ],
      ),
    );
  }

  Widget _buildItem(int i) {
    final action = widget.actions[i];
    return AnimatedBuilder(
      animation: _curves[i],
      builder: (context, child) {
        final t = _curves[i].value.clamp(0.0, 1.0);
        return Positioned(
          right: widget.right + (fabSize - _miniSize) / 2,
          bottom: widget.bottom + fabSize + 12 + i * _spacing * t,
          child: IgnorePointer(
            ignoring: !_open,
            child: Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, 16 * (1 - t)),
                child: child,
              ),
            ),
          ),
        );
      },
      child: Semantics(
        button: true,
        label: action.label,
        child: GestureDetector(
          onTap: () {
            close();
            action.onTap();
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.10),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Text(
                  action.label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.black87,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Container(
                width: _miniSize,
                height: _miniSize,
                decoration: BoxDecoration(
                  color: action.color,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: action.color.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(action.icon, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFab() {
    return Semantics(
      button: true,
      label: _open ? 'Close quick actions' : 'Open quick actions',
      child: GestureDetector(
        onTap: toggle,
        child: Container(
          width: fabSize,
          height: fabSize,
          decoration: BoxDecoration(
            color: _fabColor,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: _fabColor.withValues(alpha: 0.35),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (child, anim) =>
                RotationTransition(turns: anim, child: child),
            child: Icon(
              _open ? Icons.close_rounded : Icons.add_rounded,
              key: ValueKey(_open),
              color: Colors.white,
              size: 30,
            ),
          ),
        ),
      ),
    );
  }
}