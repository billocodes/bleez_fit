import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';

const _kSeenKey = 'seen_messy_hands_tour';

/// Shows the "messy hands mode" tour once, the first time it is called.
/// After that it does nothing. [onTry] runs if the user taps "Try it now".
Future<void> maybeShowMessyHandsTour(
    BuildContext context, {
      required VoidCallback onTry,
    }) async {
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_kSeenKey) ?? false) return;
  await prefs.setBool(_kSeenKey, true); // mark as seen right away
  if (!context.mounted) return;

  final tryIt = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => const _MessyHandsSheet(),
  );
  if (tryIt == true) onTry();
}

class _MessyHandsSheet extends StatelessWidget {
  const _MessyHandsSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Hands messy?',
                style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: Colors.black87)),
            const SizedBox(height: 8),
            Text(
              'Turn on messy hands mode. Your phone goes sideways and the '
                  'buttons become huge, so you can tap with a wrist or knuckle '
                  'while your fingers are oily or wet.',
              style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: Colors.black.withValues(alpha: 0.65)),
            ),
            const SizedBox(height: 18),
            const _MiniPreview(),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.good,
                  foregroundColor: Colors.black87,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Try it now',
                    style:
                    TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text('Maybe later',
                    style:
                    TextStyle(color: Colors.black.withValues(alpha: 0.55))),
              ),
            ),
            Center(
              child: Text('You can turn it on any time while cooking.',
                  style: TextStyle(
                      fontSize: 12,
                      color: Colors.black.withValues(alpha: 0.4))),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small drawing of the sideways layout: step pill on top, timer band at
/// the bottom-left, Next and Back stacked on the right.
class _MiniPreview extends StatelessWidget {
  const _MiniPreview();

  Widget _bar(double w, double h, Color c) => Container(
    width: w,
    height: h,
    decoration:
    BoxDecoration(color: c, borderRadius: BorderRadius.circular(4)),
  );

  @override
  Widget build(BuildContext context) {
    final soft = Colors.black.withValues(alpha: 0.1);
    return AspectRatio(
      aspectRatio: 2.2,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.good.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.good.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    for (var i = 0; i < 5; i++) ...[
                      Expanded(
                        child: Container(
                          height: 6,
                          decoration: BoxDecoration(
                            color: i < 2 ? AppColors.good : soft,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      if (i < 4) const SizedBox(width: 3),
                    ],
                  ]),
                  const SizedBox(height: 12),
                  _bar(120, 8, soft),
                  const SizedBox(height: 6),
                  _bar(90, 8, soft),
                  const Spacer(),
                  Container(
                    height: 34,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: AppColors.good.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: const Text('02:30',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: Colors.black87)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 1,
              child: Column(
                children: [
                  Expanded(
                    flex: 3,
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppColors.good,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child: const Text('Next',
                          style: TextStyle(
                              color: Colors.black87,
                              fontWeight: FontWeight.w700,
                              fontSize: 12)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    flex: 2,
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: soft,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      alignment: Alignment.center,
                      child: const Text('Back',
                          style: TextStyle(
                              color: Colors.black87,
                              fontWeight: FontWeight.w600,
                              fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}