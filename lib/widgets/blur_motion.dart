import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

/// Blurs [child] by [sigma]. The ImageFiltered node is ALWAYS kept in the tree
/// (just disabled at ~0) so child state is never reset when the blur ends.
Widget blurred(double sigma, Widget child) {
  return ImageFiltered(
    enabled: sigma >= 0.05,
    imageFilter: ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: TileMode.decal,
    ),
    child: child,
  );
}

/// ENTRANCE animation: starts blurred, transparent and shifted down,
/// then sharpens, fades in and slides to its place.
/// Use [delay] to stagger several widgets one after another.
class BlurFadeSlide extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;
  final double blur;
  final Offset offset;
  final Curve curve;

  const BlurFadeSlide({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 650),
    this.blur = 10,
    this.offset = const Offset(0, 24),
    this.curve = Curves.easeOutCubic,
  });

  @override
  State<BlurFadeSlide> createState() => _BlurFadeSlideState();
}

class _BlurFadeSlideState extends State<BlurFadeSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c =
  AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _a =
  CurvedAnimation(parent: _c, curve: widget.curve);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (context, child) {
        final v = _a.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0).toDouble(),
          child: Transform.translate(
            offset: Offset(
              widget.offset.dx * (1 - v),
              widget.offset.dy * (1 - v),
            ),
            child: blurred(widget.blur * (1 - v), child!),
          ),
        );
      },
    );
  }
}

/// CHANGE animation: when [valueKey] changes, the old child blurs out,
/// fades and slides UP while the new child blurs in, fades and slides
/// up from below.
class BlurSwitcher extends StatelessWidget {
  final Object valueKey;
  final Widget child;
  final Duration duration;
  final double blur;

  /// Slide distance as a fraction of the child's own height.
  final double slide;
  final AlignmentGeometry alignment;

  const BlurSwitcher({
    super.key,
    required this.valueKey,
    required this.child,
    this.duration = const Duration(milliseconds: 450),
    this.blur = 8,
    this.slide = 0.45,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    final currentKey = ValueKey<Object>(valueKey);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        clipBehavior: Clip.none,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (w, anim) {
        final incoming = w.key == currentKey;
        return AnimatedBuilder(
          animation: anim,
          child: w,
          builder: (context, c) {
            final v = anim.value;
            final dy = (1 - v) * slide * (incoming ? 1 : -1);
            return Opacity(
              opacity: v.clamp(0.0, 1.0).toDouble(),
              child: FractionalTranslation(
                translation: Offset(0, dy),
                child: blurred(blur * (1 - v), c!),
              ),
            );
          },
        );
      },
      child: KeyedSubtree(key: currentKey, child: child),
    );
  }
}

/// Animates text CHARACTER BY CHARACTER: only the characters that actually
/// changed blur-fade-slide; the rest stay still. Characters are keyed from the
/// right, so "199" -> "200" swaps each digit, and a timer "01:00" -> "00:59"
/// only animates the digits that tick.
class AnimatedDigits extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final AlignmentGeometry alignment;
  final Duration duration;

  const AnimatedDigits({
    super.key,
    required this.text,
    this.style,
    this.alignment = Alignment.center,
    this.duration = const Duration(milliseconds: 380),
  });

  @override
  Widget build(BuildContext context) {
    // Tabular figures = every digit has the same width, so nothing jitters.
    final base = style ?? DefaultTextStyle.of(context).style;
    final s = base.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final chars = text.runes.map(String.fromCharCode).toList();
    return Align(
      alignment: alignment,
      widthFactor: 1,
      heightFactor: 1,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < chars.length; i++)
            BlurSwitcher(
              // key = position counted from the RIGHT (stable when length changes)
              key: ValueKey('d${chars.length - i}'),
              valueKey: chars[i],
              duration: duration,
              blur: 6,
              slide: 0.55,
              child: Text(chars[i], style: s),
            ),
        ],
      ),
    );
  }
}

/// A number that animates digit by digit when its value changes.
/// Example: AnimatedNumberText(value: 1840, style: ..., suffix: ' kcal')
class AnimatedNumberText extends StatelessWidget {
  final num value;
  final int decimals;
  final String prefix;
  final String suffix;
  final TextStyle? style;
  final AlignmentGeometry alignment;

  const AnimatedNumberText({
    super.key,
    required this.value,
    this.decimals = 0,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedDigits(
      text: '$prefix${value.toStringAsFixed(decimals)}$suffix',
      style: style,
      alignment: alignment,
    );
  }
}