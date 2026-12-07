import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/db_service.dart';
import '../theme.dart';
import 'quick_add.dart';

// Added after classmate feedback (Iroda Xasanova, 260323): "check whether the
// user ate or drank any additional food between meals". Written with AI
// assistance (Claude); the idea, wiring and testing are mine.

/// A playful "Snack Detective" card. If a while has passed since the last
/// logged food, it asks whether any sneaky snacks or sips happened in between.
/// One tap logs the snack (so the day's total stays honest), "Nope, clean!"
/// hides the card for a few hours.
class SnackCheck extends StatefulWidget {
  /// Time of the most recent food log today, or null if nothing is logged yet.
  final DateTime? lastLogged;

  /// Called after a snack was saved so the home screen can reload.
  final VoidCallback onLogged;

  const SnackCheck({super.key, required this.lastLogged, required this.onLogged});

  @override
  State<SnackCheck> createState() => _SnackCheckState();
}

class _Snack {
  final String emoji;
  final String label;
  final double kcal, protein, carbs, fat;
  const _Snack(this.emoji, this.label, this.kcal, this.protein, this.carbs, this.fat);
}

// Typical single portions (rounded USDA FoodData Central values).
const _snacks = [
  _Snack('🍎', 'Apple', 95, 0.5, 25, 0.3),
  _Snack('🍌', 'Banana', 105, 1.3, 27, 0.4),
  _Snack('🥜', 'Handful of nuts', 170, 5, 6, 15),
  _Snack('🍫', 'Chocolate bar', 230, 3, 26, 13),
  _Snack('🍪', 'Cookie', 80, 1, 11, 4),
  _Snack('☕', 'Latte', 190, 10, 19, 7),
  _Snack('🥤', 'Soda', 140, 0, 39, 0),
];

class _SnackCheckState extends State<SnackCheck> {
  static const _kvKey = 'snack_check_hidden_until';
  static const _gap = Duration(hours: 2);

  bool _hidden = true; // stay hidden until we know the saved state
  String? _reply; // playful message after the user answers

  @override
  void initState() {
    super.initState();
    _loadHidden();
  }

  Future<void> _loadHidden() async {
    final raw = await DbService.instance.getKv(_kvKey);
    final until = raw == null ? null : DateTime.tryParse(raw);
    if (!mounted) return;
    setState(() => _hidden = until != null && until.isAfter(DateTime.now()));
  }

  bool get _timeToAsk {
    final now = DateTime.now();
    if (now.hour < 9 || now.hour >= 23) return false; // not at night
    final last = widget.lastLogged;
    if (last == null) return now.hour >= 11; // nothing logged by late morning
    return now.difference(last) >= _gap;
  }

  Future<void> _hideFor(Duration d) async {
    await DbService.instance
        .setKv(_kvKey, DateTime.now().add(d).toIso8601String());
  }

  Future<void> _logSnack(_Snack s) async {
    await DbService.instance.insertFood(FoodLog(
      timestamp: DateTime.now(),
      description: s.label,
      calories: s.kcal,
      proteinG: s.protein,
      carbsG: s.carbs,
      fatG: s.fat,
      source: 'snack',
    ));
    await _hideFor(const Duration(hours: 2));
    if (!mounted) return;
    setState(() => _reply = 'Caught you! ${s.emoji} ${s.label} is in the log. '
        'The detective never tells. 🤫');
    widget.onLogged();
  }

  Future<void> _other() async {
    final preset = await showQuickAddSheet(context);
    if (preset == null) return;
    await DbService.instance.insertFood(preset.build());
    await _hideFor(const Duration(hours: 2));
    if (!mounted) return;
    setState(() => _reply = 'Case closed: ${preset.label} logged. 🕵️');
    widget.onLogged();
  }

  Future<void> _clean() async {
    await _hideFor(const Duration(hours: 3));
    if (!mounted) return;
    setState(() => _reply = 'Squeaky clean. Detective is impressed! ✨');
  }

  @override
  Widget build(BuildContext context) {
    if (_reply != null) return _card(Text(_reply!, style: _body));
    if (_hidden || !_timeToAsk) return const SizedBox.shrink();

    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('🕵️ Snack Detective', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 4),
        const Text(
          'Psst... any sneaky bites or sips since your last meal? '
          'Tap it to log it, no judgement.',
          style: _body,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in _snacks)
              ActionChip(
                label: Text('${s.emoji} ${s.label}'),
                onPressed: () => _logSnack(s),
              ),
            ActionChip(label: const Text('➕ Something else'), onPressed: _other),
            ActionChip(
              label: const Text('😇 Nope, clean!'),
              backgroundColor: AppColors.good.withOpacity(0.35),
              onPressed: _clean,
            ),
          ],
        ),
      ],
    ));
  }

  static const _body = TextStyle(fontSize: 13.5, color: Colors.black87);

  Widget _card(Widget child) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.warn.withOpacity(0.22),
          borderRadius: BorderRadius.circular(18),
        ),
        child: child,
      );
}
