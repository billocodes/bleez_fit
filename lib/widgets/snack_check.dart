import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/db_service.dart';
import '../theme.dart';
import 'blur_animations.dart';
import 'quick_add.dart';

// Added after classmate feedback (Iroda Xasanova, 260323): "check whether the
// user ate or drank any additional food between meals". Written with AI
// assistance (Claude).

/// A playful "Snack Detective" card, styled like the other home cards. If a while has passed since the last
/// logged food, it asks whether any sneaky snacks or sips happened in between.
/// One tap logs the snack (so the day's total stays honest), "Nope, clean!"
/// hides the card for a few hours.
class SnackCheck extends StatefulWidget {
  /// Time of the most recent food log today, or null if nothing is logged yet.
  final DateTime? lastLogged;

  /// Called after a snack was saved so the home screen can reload.
  final VoidCallback onLogged;

  /// DEMO ONLY: when true the card shows regardless of time of day / last log.
  /// Triggered by a long-press on the nudge banner. Remove after the demo.
  final bool force;

  const SnackCheck({
    super.key,
    required this.lastLogged,
    required this.onLogged,
    this.force = false,
  });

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

  @override
  void didUpdateWidget(SnackCheck old) {
    super.didUpdateWidget(old);
    // demo switch turned on again: forget the previous answer and show the question
    if (widget.force && !old.force) setState(() => _reply = null);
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
    // Same blur + slide animation as the rest of the app: BlurFadeIn on first
    // appearance, BlurSwitcher when the card changes between question and reply.
    final Widget content;
    if (_reply != null) {
      content = _card(
        key: const ValueKey('reply'),
        child: Text(_reply!, style: _body),
      );
    } else if (!widget.force && (_hidden || !_timeToAsk)) {
      content = const SizedBox.shrink(key: ValueKey('none'));
    } else {
      content = _card(key: const ValueKey('ask'), child: _question());
    }
    return BlurFadeIn(child: BlurSwitcher(alignment: Alignment.topCenter, child: content));
  }

  Widget _question() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.search_rounded, color: AppColors.primary, size: 22),
              const SizedBox(width: 8),
              const Text('Snack Detective',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Psst... any sneaky bites or sips since your last meal? Tap it to log it.',
            style: _body,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in _snacks)
                _pill('${s.emoji} ${s.label}', () => _logSnack(s)),
              _pill('+ Something else', _other),
              _pill('Nope, clean!', _clean, color: AppColors.good.withOpacity(0.35)),
            ],
          ),
        ],
      );

  Widget _pill(String text, VoidCallback onTap, {Color? color}) => Material(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Text(text,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
        ),
      );

  static const _body = TextStyle(fontSize: 13.5, height: 1.35);

  // Same look as the other home cards (macro card): card color, radius 22.
  Widget _card({required Key key, required Widget child}) => Container(
        key: key,
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 20),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: Colors.white.withOpacity(0.06)),
        ),
        child: child,
      );
}
