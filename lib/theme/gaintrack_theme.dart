import 'dart:math';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Visual identity for the "close the ring" flow: a dark, appetite-forward
/// palette built around a single warm accent (the ring itself), with
/// protein/carbs/fat each getting their own distinct hue instead of stock
/// Material red/orange/blue.
class GT {
  GT._();

  // ---------- Color ----------
  static const ink = Color(0xFF11171B); // background
  static const surface = Color(0xFF1B2429); // tiles, banners
  static const surfaceRaised = Color(0xFF232E34); // tracks, pressed states
  static const hairline = Color(0xFF2C3941); // borders/dividers
  static const paper = Color(0xFFF3EFE6); // primary text on dark
  static const paperMuted = Color(0xFFA9B4B8); // secondary text

  static const mango = Color(0xFFFF9D1C); // primary accent — the ring
  static const mangoDim = Color(0xFFB56A15);

  static const protein = Color(0xFF6FB98F); // sage
  static const carbs = Color(0xFFE7B84A); // warm gold
  static const fat = Color(0xFFA98FCB); // muted plum
  static const success = Color(0xFF5FC17E);

  // ---------- Type ----------
  static TextStyle display({double size = 44, Color? color}) =>
      GoogleFonts.fraunces(
        fontSize: size,
        fontWeight: FontWeight.w600,
        color: color ?? paper,
        height: 1.0,
        letterSpacing: -0.5,
      );

  static TextStyle headline({double size = 20, Color? color}) =>
      GoogleFonts.fraunces(
        fontSize: size,
        fontWeight: FontWeight.w600,
        color: color ?? paper,
        height: 1.2,
      );

  static TextStyle body({double size = 14, Color? color, FontWeight? weight}) =>
      GoogleFonts.inter(
        fontSize: size,
        color: color ?? paperMuted,
        height: 1.45,
        fontWeight: weight ?? FontWeight.w400,
      );

  static TextStyle label({double size = 12, Color? color}) => GoogleFonts.inter(
    fontSize: size,
    color: color ?? paperMuted,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
  );

  static TextStyle button({double size = 15}) => GoogleFonts.inter(
    fontSize: size,
    fontWeight: FontWeight.w600,
  );

  // ---------- Theme ----------
  static ThemeData get theme {
    final base = ThemeData(brightness: Brightness.dark, useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: ink,
      colorScheme: base.colorScheme.copyWith(
        primary: mango,
        secondary: protein,
        surface: surface,
        onSurface: paper,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        foregroundColor: paper,
        titleTextStyle: headline(size: 19),
        iconTheme: const IconThemeData(color: paper),
      ),
      dividerColor: hairline,
      textSelectionTheme: const TextSelectionThemeData(cursorColor: mango),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: mango,
          foregroundColor: ink,
          textStyle: button(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: paperMuted,
          textStyle: button(size: 14),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        labelStyle: label(),
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: hairline),
          borderRadius: BorderRadius.circular(10),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: mango),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        titleTextStyle: headline(size: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: mango),
      tabBarTheme: TabBarThemeData(
        labelColor: paper,
        unselectedLabelColor: paperMuted,
        labelStyle: label(size: 13),
        unselectedLabelStyle: label(size: 13),
        indicatorColor: mango,
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: hairline,
      ),
    );
  }
}

/// A hand-painted progress ring for the calorie total — thick, rounded-cap
/// stroke with a warm gradient, sitting directly on the background (no card,
/// no default spinner). Wrap in a [TweenAnimationBuilder] to animate value
/// changes; see [AnimatedCalorieRing].
class CalorieRing extends StatelessWidget {
  final double progress; // 0..1
  final double size;
  final double strokeWidth;
  final Widget? center;

  const CalorieRing({
    super.key,
    required this.progress,
    this.size = 220,
    this.strokeWidth = 16,
    this.center,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _RingPainter(progress: progress, strokeWidth: strokeWidth),
          ),
          if (center != null) center!,
        ],
      ),
    );
  }
}

/// Animates [progress] changes smoothly (e.g. right after logging a meal)
/// instead of snapping.
class AnimatedCalorieRing extends StatelessWidget {
  final double progress;
  final double size;
  final double strokeWidth;
  final Widget? center;

  const AnimatedCalorieRing({
    super.key,
    required this.progress,
    this.size = 220,
    this.strokeWidth = 16,
    this.center,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: progress.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 750),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => CalorieRing(
        progress: value,
        size: size,
        strokeWidth: strokeWidth,
        center: center,
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double progress;
  final double strokeWidth;

  _RingPainter({required this.progress, required this.strokeWidth});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final track = Paint()
      ..color = GT.surfaceRaised
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, track);

    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0) return;

    final sweep = 2 * pi * clamped;
    final fg = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: sweep,
        transform: GradientRotation(-pi / 2),
        colors: const [GT.mangoDim, GT.mango],
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, -pi / 2, sweep, false, fg);
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.strokeWidth != strokeWidth;
}