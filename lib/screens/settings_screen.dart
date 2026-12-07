import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../services/prefs_service.dart';
import '../theme.dart';
import '../widgets/blur_motion.dart';
import '../widgets/calorie_card.dart';
import '../services/calorie_service.dart';
import 'supplements_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _nameCtrl = TextEditingController();
  DailyGoals _current = DailyGoals.defaults();
  final _calCtrl = TextEditingController();
  final _proteinCtrl = TextEditingController();
  final _carbsCtrl = TextEditingController();
  final _fatCtrl = TextEditingController();
  final _waterCtrl = TextEditingController();
  final _sleepCtrl = TextEditingController();
  final _startWeightCtrl = TextEditingController();
  final _targetWeightCtrl = TextEditingController();

  DateTime _targetDate = DateTime.now().add(const Duration(days: 56));
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _calCtrl,
      _proteinCtrl,
      _carbsCtrl,
      _fatCtrl,
      _waterCtrl,
      _sleepCtrl,
      _startWeightCtrl,
      _targetWeightCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final goals = await PrefsService.instance.getGoals();
    final name = await PrefsService.instance.getUserName();
    if (!mounted) return;
    setState(() {
      _current = goals;
      _nameCtrl.text = name;
      _calCtrl.text = goals.calories.toStringAsFixed(0);
      _proteinCtrl.text = goals.proteinG.toStringAsFixed(0);
      _carbsCtrl.text = goals.carbsG.toStringAsFixed(0);
      _fatCtrl.text = goals.fatG.toStringAsFixed(0);
      _waterCtrl.text = goals.waterMl.toString();
      _sleepCtrl.text = goals.sleepHours.toStringAsFixed(1);
      _startWeightCtrl.text = goals.startWeightKg.toStringAsFixed(1);
      _targetWeightCtrl.text = goals.targetWeightKg.toStringAsFixed(1);
      _targetDate = goals.targetDate;
    });
  }

  Future<void> _save() async {
    await PrefsService.instance.saveUserName(_nameCtrl.text);
    final goals = DailyGoals(
      calories: double.tryParse(_calCtrl.text) ?? _current.calories,
      proteinG: double.tryParse(_proteinCtrl.text) ?? _current.proteinG,
      carbsG: double.tryParse(_carbsCtrl.text) ?? _current.carbsG,
      fatG: double.tryParse(_fatCtrl.text) ?? _current.fatG,
      waterMl: int.tryParse(_waterCtrl.text) ?? _current.waterMl,
      sleepHours: double.tryParse(_sleepCtrl.text) ?? _current.sleepHours,
      startWeightKg: double.tryParse(_startWeightCtrl.text) ?? _current.startWeightKg,
      targetWeightKg: double.tryParse(_targetWeightCtrl.text) ?? _current.targetWeightKg,
      targetDate: _targetDate,
    );
    await PrefsService.instance.saveGoals(goals);
    if (!mounted) return;
    setState(() {
      _current = goals;
      _saved = true;
    });
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _saved = false);
    });
  }

  /// Fills the goal fields from the calorie calculator (user still taps Save).
  void _applyPlan(TargetPlan plan) {
    setState(() {
      _calCtrl.text = plan.kcal.round().toString();
      _proteinCtrl.text = plan.proteinG.round().toString();
      _carbsCtrl.text = plan.carbsG.round().toString();
      _fatCtrl.text = plan.fatG.round().toString();
      _waterCtrl.text = plan.waterMl.toString();
      _sleepCtrl.text = plan.sleepHours.toStringAsFixed(1);
      _saved = false;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final first = _targetDate.isBefore(now) ? _targetDate : now;
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate,
      firstDate: first,
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _targetDate = picked);
  }

  String get _dateLabel =>
      '${_targetDate.year}-${_targetDate.month.toString().padLeft(2, '0')}-${_targetDate.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings',
            style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3)),
        backgroundColor: Colors.transparent,
        // Transparent app bars make Flutter pick white status bar icons,
        // which vanish on the light background.
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          _Animated(index: 0, child: _buildProfileCard()),
          const SizedBox(height: 20),
          _Animated(
            index: 1,
            child: CalorieCalculatorCard(
              startWeightKg: _current.startWeightKg,
              targetWeightKg: () => double.tryParse(_targetWeightCtrl.text),
              targetDate: () => _targetDate,
              onApply: _applyPlan,
            ),
          ),
          const SizedBox(height: 20),
          _Animated(index: 1, child: _buildGoalsCard()),
          const SizedBox(height: 20),
          _Animated(index: 2, child: _buildWeightCard()),
          const SizedBox(height: 24),
          _Animated(
            index: 3,
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.good,
                  foregroundColor: Colors.black87,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: BlurSwitcher(
                  valueKey: _saved,
                  blur: 5,
                  slide: 0.5,
                  child: Text(
                    _saved ? 'Saved ✓' : 'Save settings',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),

          SizedBox(height: 85,)
        ],
      ),
    );
  }

  // ---------- cards ----------

  BoxDecoration get _cardDeco => BoxDecoration(
    color: AppColors.card,
    borderRadius: BorderRadius.circular(22),
    border: Border.all(color: Colors.black.withOpacity(0.06)),
  );

  Widget _buildProfileCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Profile',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
          const SizedBox(height: 14),
          TextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            decoration: _dec('Your name (used in greetings)'),
          ),
          const SizedBox(height: 10),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SupplementsScreen())),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.medication_rounded, size: 20, color: Colors.black54),
                    SizedBox(width: 12),
                    Expanded(
                        child: Text('Manage supplements',
                            style: TextStyle(fontWeight: FontWeight.w600))),
                    Icon(Icons.chevron_right_rounded, color: Colors.black45),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGoalsCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDeco,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Daily goals',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
          const SizedBox(height: 14),
          _numField(_calCtrl, 'Calories (kcal)'),
          _numField(_proteinCtrl, 'Protein (g)'),
          _numField(_carbsCtrl, 'Carbs (g)'),
          _numField(_fatCtrl, 'Fat (g)'),
          _numField(_waterCtrl, 'Water (ml)'),
          _numField(_sleepCtrl, 'Sleep target (hours)', last: true),
        ],
      ),
    );
  }

  Widget _buildWeightCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.good.withOpacity(0.22),
            AppColors.protein.withOpacity(0.10),
          ],
        ),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Weight goal',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
          const SizedBox(height: 14),
          _numField(_startWeightCtrl, 'Start weight (kg)'),
          _numField(_targetWeightCtrl, 'Target weight (kg)'),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: _pickDate,
              child: Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Target date',
                              style: TextStyle(
                                  fontSize: 12.5, color: Colors.black54)),
                          const SizedBox(height: 2),
                          AnimatedDigits(
                            text: _dateLabel,
                            alignment: Alignment.centerLeft,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.calendar_today_rounded,
                        size: 20, color: Colors.black54),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- inputs ----------

  InputDecoration _dec(String label, {Widget? suffix}) => InputDecoration(
    labelText: label,
    suffixIcon: suffix,
    filled: true,
    fillColor: Colors.black.withOpacity(0.04),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: AppColors.good, width: 1.6),
    ),
  );

  Widget _numField(TextEditingController c, String label, {bool last = false}) =>
      Padding(
        padding: EdgeInsets.only(bottom: last ? 0 : 10),
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: _dec(label),
        ),
      );
}

/// Staggered blur + fade + slide-up entrance (see widgets/blur_motion.dart).
class _Animated extends StatelessWidget {
  final int index;
  final Widget child;
  const _Animated({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    return BlurFadeSlide(
      delay: Duration(milliseconds: 70 * index.clamp(0, 10)),
      child: child,
    );
  }
}