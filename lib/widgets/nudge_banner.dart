import 'package:flutter/material.dart';
import '../theme.dart';

/// Shows an encouraging (never guilt-tripping) push to keep eating until
/// the daily calorie/protein goal is hit. Tone escalates gently later in
/// the day if there's still a big gap.
class NudgeBanner extends StatelessWidget {
  final double caloriesRemaining;
  final double proteinRemaining;
  final double calorieGoal;

  const NudgeBanner({
    super.key,
    required this.caloriesRemaining,
    required this.proteinRemaining,
    required this.calorieGoal,
  });

  String _message() {
    final hour = DateTime.now().hour;
    if (caloriesRemaining <= 0 && proteinRemaining <= 0) {
      return "Goal smashed today. Solid surplus locked in — recovery mode on. 🔥";
    }
    if (caloriesRemaining <= 0 && proteinRemaining > 0) {
      return "Calories are done, but you're ${proteinRemaining.toStringAsFixed(0)}g short on protein — a bit of chicken, eggs or shake would seal it.";
    }
    final pctGap = calorieGoal <= 0 ? 0 : caloriesRemaining / calorieGoal;
    if (hour >= 20 && pctGap > 0.3) {
      return "You're still ${caloriesRemaining.toStringAsFixed(0)} kcal short and it's getting late — a dense snack (nuts, shake, peanut butter toast) now makes a real difference for the week's average.";
    }
    if (hour >= 20) {
      return "Almost there — ${caloriesRemaining.toStringAsFixed(0)} kcal left. One more small bite before bed and you've nailed it.";
    }
    return "${caloriesRemaining.toStringAsFixed(0)} kcal and ${proteinRemaining.toStringAsFixed(0)}g protein left today. Plenty of time — keep eating toward the target.";
  }

  @override
  Widget build(BuildContext context) {
    final urgent = DateTime.now().hour >= 20 && caloriesRemaining > calorieGoal * 0.3;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: (urgent ? AppColors.warn : AppColors.primary).withOpacity(0.14),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: (urgent ? AppColors.warn : AppColors.primary).withOpacity(0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(urgent ? Icons.notifications_active : Icons.restaurant,
              color: urgent ? AppColors.warn : AppColors.primary, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(_message(),
                style: const TextStyle(fontSize: 13.5, height: 1.35)),
          ),
        ],
      ),
    );
  }
}
