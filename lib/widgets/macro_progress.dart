import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import '../theme.dart';
import 'blur_animations.dart';

/// Circular "calories remaining" ring, Apple-Health style.
class CalorieRing extends StatelessWidget {
  final double consumed;
  final double goal;

  const CalorieRing({super.key, required this.consumed, required this.goal});

  @override
  Widget build(BuildContext context) {
    final pct = goal <= 0 ? 0.0 : (consumed / goal).clamp(0.0, 1.0);
    final remaining = (goal - consumed).clamp(0, double.infinity);
    return SizedBox(
      width: MediaQuery.of(context).size.width*0.85,
      height: MediaQuery.of(context).size.width*0.85,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: MediaQuery.of(context).size.width*0.67,
            height: MediaQuery.of(context).size.width*0.67,
            child: CircularProgressIndicator(
              value: pct,
              strokeWidth: 36,
              backgroundColor: Color(0xFFE5EEFF),
              valueColor: AlwaysStoppedAnimation(
                pct >= 1 ? AppColors.good : AppColors.primary,
              ),
              strokeCap: StrokeCap.round,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BlurTextSwitcher(
                text: remaining.toStringAsFixed(0),
                // The section entrance on the home screen already animates it in.
                animateInitial: false,
                maxBlur: 12,
                stagger: const Duration(milliseconds: 70),
                style: const TextStyle(
                  fontSize: 50,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const Text('kcal left',
                  style: TextStyle(color: Colors.black54, fontSize: 13)),
              const SizedBox(height: 24),
              BlurTextSwitcher(
                text: '${consumed.toStringAsFixed(0)} / ${goal.toStringAsFixed(0)}',
                animateInitial: false,
                maxBlur: 6,
                stagger: const Duration(milliseconds: 35),
                style: const TextStyle(
                  color: Colors.black38,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Horizontal macro bar (protein/carbs/fat/water)
class MacroBar extends StatelessWidget {
  final String label;
  final double value;
  final double goal;
  final Color color;
  final String unit;

  const MacroBar({
    super.key,
    required this.label,
    required this.value,
    required this.goal,
    required this.color,
    this.unit = 'g',
  });

  @override
  Widget build(BuildContext context) {
    final pct = goal <= 0 ? 0.0 : (value / goal).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            // Background
            Container(
              height: 60,
              decoration: BoxDecoration(
                color: AppColors.primary.withOpacity(0.2),
                borderRadius: BorderRadius.circular(15),
              ),
            ),

            // Progress
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              height: 60,
              width: constraints.maxWidth * pct,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(15),
              ),
            ),

            // Content
            Container(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  BlurTextSwitcher(
                    text: '${value.toInt()}/${goal.toStringAsFixed(0)} $unit',
                    animateInitial: false,
                    maxBlur: 6,
                    stagger: const Duration(milliseconds: 35),
                    style: const TextStyle(
                      color: Colors.black38,
                      fontSize: 14,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}