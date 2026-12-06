import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';

/// Applies blur + fade + slide for a progress value t (0 = hidden, 1 = shown).
Widget blurFadeSlide({
  required Widget child,
  required double t,
  required double maxBlur,
  required Offset hiddenOffset, // fraction of the child's own size
}) {
  final sigma = (1 - t) * maxBlur;
  Widget w = child;
  if (sigma > 0.05) {
    w = ImageFiltered(
      imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
      child: w,
    );
  }
  return FractionalTranslation(
    translation: Offset(hiddenOffset.dx * (1 - t), hiddenOffset.dy * (1 - t)),
    child: Opacity(opacity: t.clamp(0.0, 1.0), child: w),
  );
}

/// Cross-fades between children when [child]'s key changes.
/// Incoming: slides up from below, sharpens, fades in.
/// Outgoing: slides up and away, blurs, fades out.
/// IMPORTANT: give [child] a Key that changes with its value.
class BlurSwitcher extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final double maxBlur;
  final double slide;
  final AlignmentGeometry alignment;

  const BlurSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 450),
    this.maxBlur = 10,
    this.slide = 0.4,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (c, anim) {
        final incoming = c.key == child.key;
        return AnimatedBuilder(
          animation: anim,
          child: c,
          builder: (context, c) => blurFadeSlide(
            child: c!,
            t: anim.value,
            maxBlur: maxBlur,
            // incoming starts below, outgoing leaves upward
            hiddenOffset: Offset(0, incoming ? slide : -slide),
          ),
        );
      },
      child: child,
    );
  }
}

/// One-shot entrance: blur -> sharp, transparent -> opaque, slides up.
class BlurFadeIn extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;
  final double maxBlur;
  final double slide;
  final bool enabled; // false = show settled immediately (no entrance)

  const BlurFadeIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 600),
    this.maxBlur = 12,
    this.slide = 0.25,
    this.enabled = true,
  });

  @override
  State<BlurFadeIn> createState() => _BlurFadeInState();
}

class _BlurFadeInState extends State<BlurFadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _curve;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: widget.duration);
    _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    if (!widget.enabled) {
      _c.value = 1;
      return;
    }
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) => blurFadeSlide(
        child: child!,
        t: _curve.value,
        maxBlur: widget.maxBlur,
        hiddenOffset: Offset(0, widget.slide),
      ),
    );
  }
}

/// Animates text one unit at a time, RIGHT TO LEFT. Each unit (a character, or
/// a word when [byWords] is true) blurs/fades/slides on its own, and only the
/// units that actually changed animate. The rightmost changed unit goes first,
/// then the next one to its left, and so on.
class BlurTextSwitcher extends StatefulWidget {
  final String text;
  final TextStyle style;
  final bool byWords;
  final Duration duration;
  final Duration stagger;
  final double maxBlur;
  final double slide;
  final bool animateInitial;
  final WrapAlignment alignment; // word mode only
  final double runSpacing; // word mode only

  const BlurTextSwitcher({
    super.key,
    required this.text,
    required this.style,
    this.byWords = false,
    this.duration = const Duration(milliseconds: 450),
    this.stagger = const Duration(milliseconds: 55),
    this.maxBlur = 10,
    this.slide = 0.4,
    this.animateInitial = true,
    this.alignment = WrapAlignment.center,
    this.runSpacing = 2,
  });

  @override
  State<BlurTextSwitcher> createState() => _BlurTextSwitcherState();
}

class _BlurTextSwitcherState extends State<BlurTextSwitcher> {
  String _prev = '';
  bool _first = true;

  @override
  void initState() {
    super.initState();
    // When animateInitial is false the first render is static (no cascade).
    if (!widget.animateInitial) _prev = widget.text;
  }

  @override
  void didUpdateWidget(covariant BlurTextSwitcher old) {
    super.didUpdateWidget(old);
    _first = false;
    if (old.text != widget.text) _prev = old.text;
  }

  List<String> _split(String s) {
    if (s.isEmpty) return const [];
    return widget.byWords ? s.split(' ') : s.split('');
  }

  @override
  Widget build(BuildContext context) {
    final cur = _split(widget.text);
    final prev = _split(_prev);
    final n = cur.length;

    // Keep the total cascade under ~700ms even for long sentences.
    final stepUs = math.min(widget.stagger.inMicroseconds, 700000 ~/ math.max(1, n));
    final step = Duration(microseconds: stepUs);

    // Delay = rank among CHANGED units, counted from the right.
    final delays = List<Duration>.filled(n, Duration.zero);
    var rank = 0;
    for (var r = 0; r < n; r++) {
      final i = n - 1 - r;
      final pi = prev.length - 1 - r;
      final changed = pi < 0 || prev[pi] != cur[i];
      if (changed) {
        delays[i] = step * rank;
        rank++;
      }
    }

    final children = <Widget>[
      for (var i = 0; i < n; i++)
        _BlurUnit(
          key: ValueKey(n - 1 - i), // keyed from the right so digits keep identity
          text: cur[i],
          style: widget.style,
          delay: delays[i],
          duration: widget.duration,
          maxBlur: widget.maxBlur,
          slide: widget.slide,
          playOnInit: widget.animateInitial || !_first,
        ),
    ];

    if (widget.byWords) {
      return Wrap(
        alignment: widget.alignment,
        spacing: 4,
        runSpacing: widget.runSpacing,
        children: children,
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}

class _BlurUnit extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Duration delay;
  final Duration duration;
  final double maxBlur;
  final double slide;
  final bool playOnInit;

  const _BlurUnit({
    super.key,
    required this.text,
    required this.style,
    required this.delay,
    required this.duration,
    required this.maxBlur,
    required this.slide,
    required this.playOnInit,
  });

  @override
  State<_BlurUnit> createState() => _BlurUnitState();
}

class _BlurUnitState extends State<_BlurUnit> with SingleTickerProviderStateMixin {
  late final AnimationController _c;
  late final Animation<double> _curve;
  String _old = '';
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: widget.duration);
    _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    if (widget.playOnInit) {
      _play();
    } else {
      _c.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant _BlurUnit old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _old = old.text;
      _play();
    }
  }

  void _play() {
    final gen = ++_gen;
    _c.value = 0;
    if (widget.delay == Duration.zero) {
      _c.forward(from: 0);
    } else {
      Future.delayed(widget.delay, () {
        if (mounted && gen == _gen) _c.forward(from: 0);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, _) {
        final p = _curve.value;
        final showOld = _old.isNotEmpty && p < 1;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (showOld)
              Positioned(
                left: 0,
                top: 0,
                child: blurFadeSlide(
                  child: Text(_old, style: widget.style),
                  t: 1 - p,
                  maxBlur: widget.maxBlur,
                  hiddenOffset: Offset(0, -widget.slide),
                ),
              ),
            blurFadeSlide(
              child: Text(widget.text, style: widget.style),
              t: p,
              maxBlur: widget.maxBlur,
              hiddenOffset: Offset(0, widget.slide),
            ),
          ],
        );
      },
    );
  }
}