import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/calorie_service.dart';
import '../services/gemini_service.dart';
import '../theme.dart';

/// Calorie calculator card for the Settings screen.
///
/// Flow: the C++ engine answers first. Only if it is not confident does the
/// app ask permission to use the AI, and the AI answer is re-checked by C++.
class CalorieCalculatorCard extends StatefulWidget {
  /// Used to pre-fill the weight the first time.
  final double startWeightKg;

  /// Read at tap time from the "Weight goal" card.
  final double? Function() targetWeightKg;
  final DateTime Function() targetDate;

  /// Called when the user taps "Use these targets".
  final void Function(TargetPlan plan) onApply;

  const CalorieCalculatorCard({
    super.key,
    required this.startWeightKg,
    required this.targetWeightKg,
    required this.targetDate,
    required this.onApply,
  });

  @override
  State<CalorieCalculatorCard> createState() => _CalorieCalculatorCardState();
}

class _CalorieCalculatorCardState extends State<CalorieCalculatorCard> {
  final _age = TextEditingController();
  final _height = TextEditingController();
  final _weight = TextEditingController();
  final _bodyFat = TextEditingController();
  int _sex = 0;
  int _activity = 2;
  int _workouts = 3;
  int _goal = 3;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  @override
  void dispose() {
    for (final c in [_age, _height, _weight, _bodyFat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _loadSaved() async {
    final p = await CalorieService.instance.loadProfile();
    if (!mounted) return;
    setState(() {
      if (p != null) {
        _sex = p.sex;
        _age.text = p.age.toString();
        _height.text = p.heightCm.toStringAsFixed(0);
        _weight.text = p.weightKg.toStringAsFixed(1);
        _bodyFat.text = p.bodyFatPct?.toStringAsFixed(0) ?? '';
        _activity = p.activity;
        _workouts = p.workoutsPerWeek;
        _goal = p.goal;
      } else if (widget.startWeightKg > 0) {
        _weight.text = widget.startWeightKg.toStringAsFixed(1);
      }
    });
  }

  // ------------------------------------------------------------------ run

  Future<void> _run() async {
    final age = int.tryParse(_age.text.trim());
    final h = double.tryParse(_height.text.trim());
    final w = double.tryParse(_weight.text.trim());
    if (age == null || h == null || w == null) {
      _info('Missing details', ['Please fill in age, height and weight.']);
      return;
    }
    final bf = double.tryParse(_bodyFat.text.trim());
    final target = widget.targetWeightKg();
    final profile = BodyProfile(
      sex: _sex,
      age: age,
      heightCm: h,
      weightKg: w,
      bodyFatPct: (bf != null && bf > 0) ? bf : null,
      activity: _activity,
      workoutsPerWeek: _workouts,
      goal: _goal,
      targetWeightKg: (target != null && target > 0) ? target : null,
      targetDate: widget.targetDate(),
    );
    HapticFeedback.mediumImpact();
    await CalorieService.instance.saveProfile(profile);

    // 1) C++ first.
    final outcome = CalorieService.instance.calculate(profile);
    if (!mounted) return;

    switch (outcome.step) {
      case CalorieStep.ready:
        await _showPlan(outcome.plan!, outcome.messages);
        break;
      case CalorieStep.invalidInput:
        await _info('Check your details', outcome.messages);
        break;
      case CalorieStep.blocked:
        await _info('Not something we can calculate', outcome.messages);
        break;
      case CalorieStep.askAiPermission:
        // 2) C++ is not sure -> ask before using the AI.
        final yes = await _askPermission(profile, outcome.messages);
        if (!mounted) return;
        if (yes != true) {
          if (outcome.plan != null) {
            await _showPlan(outcome.plan!, outcome.messages, rough: true);
          }
          return;
        }
        setState(() => _busy = true);
        try {
          final plan =
              await CalorieService.instance.askAi(profile, outcome.native);
          if (!mounted) return;
          setState(() => _busy = false);
          await _showPlan(plan, outcome.messages);
        } catch (e) {
          if (!mounted) return;
          setState(() => _busy = false);
          await _info('AI could not help', [
            e is GeminiException ? e.message : 'Something went wrong.',
            if (outcome.plan != null) 'Showing the on-device estimate instead.',
          ]);
          if (mounted && outcome.plan != null) {
            await _showPlan(outcome.plan!, outcome.messages, rough: true);
          }
        }
        break;
    }
  }

  // ------------------------------------------------------------------ dialogs

  Future<void> _info(String title, List<String> lines) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final l in lines) Padding(
              padding: const EdgeInsets.only(bottom: 6), child: Text(l))],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );

  Future<bool?> _askPermission(BodyProfile p, List<String> reasons) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Ask the AI for a second opinion?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    "The on-device calculator isn't confident about your numbers:"),
                const SizedBox(height: 6),
                for (final r in reasons) Text('• $r',
                    style: const TextStyle(fontSize: 13)),
                const SizedBox(height: 12),
                const Text('If you agree, these details are sent to the AI '
                    'service (Groq):',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(p.describeForAi().trim(),
                    style: const TextStyle(fontSize: 13, color: Colors.black54)),
                const SizedBox(height: 8),
                const Text(
                    "The AI's answer is checked by the on-device engine "
                    'before you see it.',
                    style: TextStyle(fontSize: 12.5, color: Colors.black54)),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('No, thanks')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Allow once')),
          ],
        ),
      );

  Future<void> _showPlan(TargetPlan plan, List<String> notes,
      {bool rough = false}) async {
    final apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                plan.source == TargetSource.ai
                    ? '✨ AI estimate (checked on your phone)'
                    : rough
                        ? 'Rough estimate (low confidence)'
                        : 'Calculated on your phone',
                style: const TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 6),
              Text('${plan.kcal.round()} kcal / day',
                  style: const TextStyle(
                      fontSize: 30, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              Row(children: [
                _macro('Protein', '${plan.proteinG.round()} g', AppColors.protein),
                const SizedBox(width: 8),
                _macro('Carbs', '${plan.carbsG.round()} g', AppColors.carbs),
                const SizedBox(width: 8),
                _macro('Fat', '${plan.fatG.round()} g', AppColors.fat),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                _macro('Water', '${plan.waterMl} ml', AppColors.water),
                const SizedBox(width: 8),
                _macro('Sleep', '${plan.sleepHours.toStringAsFixed(1)} h',
                    AppColors.sleep),
              ]),
              if (plan.bmr != null && plan.tdee != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Resting burn ${plan.bmr!.round()} kcal · '
                  'daily burn ${plan.tdee!.round()} kcal'
                  '${(plan.kgPerWeek ?? 0) > 0 ? ' · pace ${plan.kgPerWeek!.toStringAsFixed(2)} kg/week' : ''}'
                  '${(plan.weeks ?? 0) > 0 ? ' · ~${plan.weeks!.round()} weeks to goal' : ''}',
                  style: const TextStyle(fontSize: 12.5, color: Colors.black54),
                ),
              ],
              for (final n in {...plan.notes, ...notes}) Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('• $n', style: const TextStyle(fontSize: 12.5)),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.good,
                    foregroundColor: Colors.black87,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Use these targets',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (apply == true && mounted) {
      widget.onApply(plan);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Targets filled in. Tap "Save settings" to keep them.'),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  Widget _macro(String label, String value, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          decoration: BoxDecoration(
            color: color.withOpacity(0.25),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
              const SizedBox(height: 2),
              Text(value,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      );

  // ------------------------------------------------------------------ build

  InputDecoration _dec(String label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: Colors.black.withOpacity(0.04),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: AppColors.good, width: 1.6),
        ),
      );

  Widget _field(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: _dec(label),
      );

  Widget _chip(String text, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(text),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) {
          HapticFeedback.selectionClick();
          onTap();
        },
        selectedColor: AppColors.good.withOpacity(0.25),
        labelStyle: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
        shape: StadiumBorder(
          side: BorderSide(
              color: selected ? AppColors.good : Colors.black.withOpacity(0.1)),
        ),
      );

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(t,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Calorie calculator',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
          const SizedBox(height: 6),
          const Text(
            'Works out your daily calories and macros on your phone. '
            'Uses your target weight and date from "Weight goal" below.',
            style: TextStyle(color: Colors.black54, fontSize: 12.5),
          ),
          _label('Sex'),
          Wrap(spacing: 8, children: [
            _chip('Male', _sex == 0, () => setState(() => _sex = 0)),
            _chip('Female', _sex == 1, () => setState(() => _sex = 1)),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _field(_age, 'Age')),
            const SizedBox(width: 10),
            Expanded(child: _field(_height, 'Height (cm)')),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _field(_weight, 'Weight (kg)')),
            const SizedBox(width: 10),
            Expanded(child: _field(_bodyFat, 'Body fat % (optional)')),
          ]),
          _label('Daily activity'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < BodyProfile.activityNames.length; i++)
              _chip(BodyProfile.activityNames[i], _activity == i,
                  () => setState(() => _activity = i)),
          ]),
          _label('Workouts per week: $_workouts'),
          Slider(
            value: _workouts.toDouble(),
            min: 0,
            max: 7,
            divisions: 7,
            activeColor: AppColors.good,
            onChanged: (v) => setState(() => _workouts = v.round()),
          ),
          _label('Goal'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip('Auto', _goal == 3, () => setState(() => _goal = 3)),
            _chip('Lose', _goal == 0, () => setState(() => _goal = 0)),
            _chip('Maintain', _goal == 1, () => setState(() => _goal = 1)),
            _chip('Gain', _goal == 2, () => setState(() => _goal = 2)),
          ]),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy ? null : _run,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.good,
                foregroundColor: Colors.black87,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: _busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Calculate my targets',
                      style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
