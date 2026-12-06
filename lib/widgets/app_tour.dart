import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'blur_motion.dart';

/// Ids of the on-screen elements the tour can point at.
class TourIds {
  TourIds._();
  static const ring = 'ring';
  static const macros = 'macros';
  static const supplements = 'supplements';
  static const nav = 'nav';
}

/// Remembers where each [TourTarget] currently lives. Deliberately NOT a
/// GlobalKey: tab switches briefly keep two copies of a screen alive, and a
/// duplicate GlobalKey would throw.
class TourRegistry {
  TourRegistry._();
  static final Map<String, BuildContext> _ctx = {};

  static BuildContext? context(String id) {
    final c = _ctx[id];
    return (c != null && c.mounted) ? c : null;
  }
}

/// Wrap any widget with this so the tour can find and highlight it.
/// It adds nothing to the layout.
class TourTarget extends StatefulWidget {
  final String id;
  final Widget child;
  const TourTarget({super.key, required this.id, required this.child});

  @override
  State<TourTarget> createState() => _TourTargetState();
}

class _TourTargetState extends State<TourTarget> {
  @override
  void initState() {
    super.initState();
    TourRegistry._ctx[widget.id] = context;
  }

  @override
  void dispose() {
    if (TourRegistry._ctx[widget.id] == context) {
      TourRegistry._ctx.remove(widget.id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class TourChip {
  final IconData icon;
  final String label;
  final Color color;
  const TourChip(this.icon, this.label, this.color);
}

class TourStep {
  /// Highlight the [TourTarget] with this id...
  final String? targetId;

  /// ...or an explicit screen rectangle (used for things we can't wrap).
  final Rect Function()? rect;

  final String title;
  final String body;
  final IconData icon;
  final Color color;
  final List<TourChip> chips;

  /// Scroll the page so the target is visible first.
  final bool scrollTo;

  /// Corner radius of the spotlight (large = circle / pill).
  final double radius;
  final double padding;

  const TourStep({
    this.targetId,
    this.rect,
    required this.title,
    required this.body,
    required this.icon,
    required this.color,
    this.chips = const [],
    this.scrollTo = false,
    this.radius = 24,
    this.padding = 10,
  });
}

class AppTour {
  AppTour._();

  /// Shows the tour and completes when the user finishes or skips it.
  static Future<void> start(BuildContext context, List<TourStep> steps) {
    return Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: const Duration(milliseconds: 350),
      reverseTransitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, __, ___) => _TourPage(steps: steps),
      transitionsBuilder: (_, anim, __, child) =>
          FadeTransition(opacity: anim, child: child),
    ));
  }
}

// ===========================================================================

class _TourPage extends StatefulWidget {
  final List<TourStep> steps;
  const _TourPage({required this.steps});

  @override
  State<_TourPage> createState() => _TourPageState();
}

class _TourPageState extends State<_TourPage> with TickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 600));
  late final AnimationController _pulse = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500))
    ..repeat(reverse: true);

  final Map<int, Rect> _finalRects = {};
  ScrollPosition? _pos;

  int _i = 0;
  Rect? _from;
  Rect? _to;
  double _radFrom = 24;
  double _radTo = 24;
  bool _busy = true;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ring = TourRegistry.context(TourIds.ring);
      _pos = ring == null ? null : Scrollable.maybeOf(ring)?.position;
      _goTo(0);
    });
  }

  @override
  void dispose() {
    _move.dispose();
    _pulse.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- locating

  Future<Rect?> _locate(TourStep s) async {
    if (s.rect != null) return s.rect!();
    final id = s.targetId;
    if (id == null) return null;

    var ctx = TourRegistry.context(id);

    // Lazy lists only build what's near the screen: scroll until it exists.
    if (ctx == null && s.scrollTo && _pos != null) {
      final pos = _pos!;
      for (var k = 0; k < 12 && ctx == null; k++) {
        if (pos.pixels >= pos.maxScrollExtent - 1) break;
        await pos.animateTo(
          math.min(pos.pixels + 320, pos.maxScrollExtent),
          duration: const Duration(milliseconds: 220),
          curve: Curves.linear,
        );
        await WidgetsBinding.instance.endOfFrame;
        ctx = TourRegistry.context(id);
      }
    }
    if (ctx == null) return null;

    if (s.scrollTo) {
      await Scrollable.ensureVisible(
        ctx,
        alignment: 0.32,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
      await WidgetsBinding.instance.endOfFrame;
      if (!ctx.mounted) return null;
    }

    final ro = ctx.findRenderObject();
    if (ro is RenderBox && ro.attached && ro.hasSize) {
      return ro.localToGlobal(Offset.zero) & ro.size;
    }
    return null;
  }

  Future<void> _goTo(int start) async {
    _busy = true;
    var idx = start;
    Rect? r;
    // A step whose target isn't on screen is skipped rather than shown wrong.
    while (idx < widget.steps.length) {
      r = await _locate(widget.steps[idx]);
      if (!mounted) return;
      if (r != null) break;
      idx++;
    }
    if (r == null) {
      _close();
      return;
    }
    final s = widget.steps[idx];
    final prev = (_from != null && _to != null)
        ? Rect.lerp(_from, _to, Curves.easeInOutCubic.transform(_move.value))
        : null;
    setState(() {
      _from = prev ?? Rect.fromCenter(center: r!.center, width: 0, height: 0);
      _radFrom = _to == null ? s.radius : _radTo;
      _to = r;
      _radTo = s.radius;
      _finalRects[idx] = r!;
      _i = idx;
    });
    _move.forward(from: 0);
    _busy = false;
  }

  // -------------------------------------------------------------- actions

  void _next() {
    if (_busy || _closing) return;
    HapticFeedback.selectionClick();
    if (_i >= widget.steps.length - 1) {
      _close();
    } else {
      _goTo(_i + 1);
    }
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    _pos?.animateTo(0,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic);
    if (mounted) Navigator.of(context).pop();
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final step = widget.steps[_i];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            // Dim layer with the animated spotlight. Absorbs all touches so
            // the app underneath can't be used mid-tour.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: AnimatedBuilder(
                  animation: Listenable.merge([_move, _pulse]),
                  builder: (_, __) {
                    final t = Curves.easeInOutCubic.transform(_move.value);
                    final r = (_from != null && _to != null)
                        ? Rect.lerp(_from, _to, t)
                        : null;
                    return CustomPaint(
                      size: Size.infinite,
                      painter: _SpotPainter(
                        rect: r,
                        radius: lerpDouble(_radFrom, _radTo, t) ?? _radTo,
                        pad: step.padding,
                        pulse: _pulse.value,
                        color: step.color,
                      ),
                    );
                  },
                ),
              ),
            ),
            if (_to != null)
              Positioned.fill(
                child: BlurSwitcher(
                  valueKey: _i,
                  blur: 6,
                  slide: 0.12,
                  child: _layer(size, _i),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _layer(Size size, int i) {
    final s = widget.steps[i];
    final r = (_finalRects[i] ?? Rect.zero).inflate(s.padding);
    final below = r.center.dy < size.height * 0.5;
    const gap = 16.0;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return SizedBox.expand(
      child: Stack(
        children: [
          Positioned(
            left: 16,
            right: 16,
            top: below ? r.bottom + gap : null,
            bottom: below
                ? null
                : math.max(size.height - r.top + gap, safeBottom + 12),
            child: _card(s, i),
          ),
        ],
      ),
    );
  }

  Widget _card(TourStep s, int i) {
    final n = widget.steps.length;
    final last = i == n - 1;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
        boxShadow: [
          BoxShadow(
            color: s.color.withOpacity(0.35),
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: s.color.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(s.icon, size: 20),
              ),
              const SizedBox(width: 12),
              Text('Step ${i + 1} of $n',
                  style: const TextStyle(
                      fontSize: 12,
                      color: Colors.black45,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 12),
          Text(s.title,
              style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  height: 1.15)),
          const SizedBox(height: 6),
          Text(s.body,
              style: const TextStyle(
                  fontSize: 14, color: Colors.black54, height: 1.5)),
          if (s.chips.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final c in s.chips) _MiniChip(c)],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              for (var d = 0; d < n; d++)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOutCubic,
                    width: d == i ? 18 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: d == i
                          ? AppColors.good
                          : Colors.black.withOpacity(0.12),
                    ),
                  ),
                ),
              const Spacer(),
              if (!last)
                TextButton(
                  onPressed: _close,
                  child: const Text('Skip',
                      style: TextStyle(
                          color: Colors.black54, fontWeight: FontWeight.w600)),
                ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: _next,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.good,
                  foregroundColor: Colors.black87,
                  shape: const StadiumBorder(),
                  padding:
                  const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(last ? 'Done' : 'Next',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 6),
                    Icon(
                        last
                            ? Icons.check_rounded
                            : Icons.arrow_forward_rounded,
                        size: 18),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniChip extends StatelessWidget {
  final TourChip chip;
  const _MiniChip(this.chip);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: chip.color.withOpacity(0.28),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(chip.icon, size: 15),
          const SizedBox(width: 6),
          Text(chip.label,
              style:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _SpotPainter extends CustomPainter {
  final Rect? rect;
  final double radius;
  final double pad;
  final double pulse; // 0..1
  final Color color;

  _SpotPainter({
    required this.rect,
    required this.radius,
    required this.pad,
    required this.pulse,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final dim = Paint()..color = Colors.black.withOpacity(0.68);

    if (rect == null) {
      canvas.drawPath(full, dim);
      return;
    }

    final rr = RRect.fromRectAndRadius(
        rect!.inflate(pad), Radius.circular(radius));
    canvas.drawPath(
      Path.combine(PathOperation.difference, full, Path()..addRRect(rr)),
      dim,
    );

    // soft pulsing glow + crisp edge
    canvas.drawRRect(
      rr.inflate(2 + pulse * 5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5 + pulse * 5
        ..color = color.withOpacity(0.38 * (1 - pulse * 0.6)),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withOpacity(0.92),
    );
  }

  @override
  bool shouldRepaint(covariant _SpotPainter old) => true;
}