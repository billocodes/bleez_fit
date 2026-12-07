import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/db_service.dart';
import '../services/food_suggestion_engine.dart';
import '../services/pantry_service.dart';
import '../services/prefs_service.dart';
import '../models/models.dart';
import '../theme.dart';
import '../widgets/blur_motion.dart';
import 'fridge_setup.dart';
import 'cook_mode_page.dart';

enum _SortMode { bestFit, fastest, protein }

/// Shows how much of today's calorie ring is left, and a ranked list of
/// freshly-generated meal ideas to close it — built from what the user
/// tapped as "in my fridge," and never a repeat of something already eaten.
///
/// NOTE: calorie/macro goals below are placeholder editable fields. Wire
/// `_calorieGoal`/`_proteinGoal`/`_carbsGoal`/`_fatGoal` to your real
/// PrefsService/DailyGoals values (see DailyGoals in models.dart) instead.
class CloseRingPage extends StatefulWidget {
  const CloseRingPage({super.key});

  @override
  State<CloseRingPage> createState() => _CloseRingPageState();
}

class _CloseRingPageState extends State<CloseRingPage> {
  final _engine = FoodSuggestionEngine();

  double _calorieGoal = 2800;
  double _proteinGoal = 190;
  double _carbsGoal = 300;
  double _fatGoal = 80;

  RemainingTargets? _remaining;
  List<FoodSuggestion> _suggestions = [];
  PantryProfile _pantry = PantryProfile.empty();
  bool _loading = true; // only true for the very first load
  bool _suggestionsFailed = false;

  /// How many products the user is OK buying for one meal (0 = only what
  /// they already have). Saved between launches. This is the only filter
  /// that re-runs the C++ engine.
  int _maxMissing = 0;
  List<String> _avoid = [];            // diet / allergy words for the C++ engine
  List<String> _unrecognised = [];     // fridge items the engine did not understand

  // ---- On-screen filters (applied instantly to the engine's results) ----
  int? _maxTime; // null = any
  String? _cuisine; // null = any
  bool _onlyWithRecipe = false;
  _SortMode _sort = _SortMode.bestFit;

  /// What we actually show: `_suggestions` after filters and sorting.
  List<FoodSuggestion> get _visible {
    final list = _suggestions.where((s) {
      if (_maxTime != null &&
          (s.timeMinutes == null || s.timeMinutes! > _maxTime!)) {
        return false;
      }
      if (_cuisine != null && s.cuisineTag != _cuisine) return false;
      if (_onlyWithRecipe && s.recipeId == null) return false;
      return true;
    }).toList();

    switch (_sort) {
      case _SortMode.fastest:
        list.sort((a, b) =>
            (a.timeMinutes ?? 9999).compareTo(b.timeMinutes ?? 9999));
        break;
      case _SortMode.protein:
        list.sort((a, b) => b.proteinG.compareTo(a.proteinG));
        break;
      case _SortMode.bestFit:
        break; // keep the engine's own ranking
    }
    return list;
  }

  List<String> get _cuisines {
    final set = <String>{};
    for (final s in _suggestions) {
      final t = s.cuisineTag;
      if (t != null && t.isNotEmpty) set.add(t);
    }
    return set.toList()..sort();
  }

  int get _activeFilterCount =>
      (_maxMissing > 0 ? 1 : 0) +
          (_avoid.isNotEmpty ? 1 : 0) +
          (_maxTime != null ? 1 : 0) +
          (_cuisine != null ? 1 : 0) +
          (_onlyWithRecipe ? 1 : 0) +
          (_sort != _SortMode.bestFit ? 1 : 0);

  void _clearScreenFilters() => setState(() {
    _maxTime = null;
    _cuisine = null;
    _onlyWithRecipe = false;
    _sort = _SortMode.bestFit;
  });

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _maxMissing = await PrefsService.instance.getMaxMissingItems();
    _avoid = await PrefsService.instance.getAvoidList();
    await _refresh();
  }

  Future<void> _refresh() async {
    // No full-screen spinner on later refreshes: the page stays visible and
    // the numbers blur-swap to their new values instead.
    setState(() => _suggestionsFailed = false);
    final pantry = await PantryService.instance.load();
    final remaining = await _engine.remainingFor(
      calorieGoal: _calorieGoal,
      proteinGoal: _proteinGoal,
      carbsGoal: _carbsGoal,
      fatGoal: _fatGoal,
    );
    List<FoodSuggestion> suggestions = [];
    if (!remaining.ringClosed) {
      suggestions = await _engine.suggestForRing(
        calorieGoal: _calorieGoal,
        proteinGoal: _proteinGoal,
        carbsGoal: _carbsGoal,
        fatGoal: _fatGoal,
        fridgeItems: pantry.items,
        equipment: pantry.equipment,
        maxMissing: _maxMissing,
      );
    }
    if (!mounted) return;
    setState(() {
      _pantry = pantry;
      _remaining = remaining;
      _suggestions = suggestions;
      // Only a real engine failure counts as an error; "no match" is a normal
      // result and shows the empty state instead.
      _suggestionsFailed = _engine.lastError != null;
      _unrecognised = _engine.lastUnrecognised;
      _loading = false;
      // If the chosen cuisine isn't in the new results, clear it.
      if (_cuisine != null && !_cuisines.contains(_cuisine)) _cuisine = null;
    });
  }

  Future<void> _openFridgeSetup() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => FridgeSetupPage(existing: _pantry)),
    );
    if (saved == true) await _refresh();
  }

  /// Opens the full-screen step-by-step cook mode. If the user taps
  /// "Log this meal" on its last page, it pops with true and we log it.
  Future<void> _openCook(FoodSuggestion s) async {
    final logIt = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CookModePage(suggestion: s),
      ),
    );
    if (logIt == true) await _logSuggestion(s);
  }

  Future<void> _logSuggestion(FoodSuggestion s) async {
    final log = FoodLog(
      timestamp: DateTime.now(),
      description: s.description,
      calories: s.calories,
      proteinG: s.proteinG,
      carbsG: s.carbsG,
      fatG: s.fatG,
      source: 'suggestion',
    );
    await DbService.instance.insertFood(log);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Logged ${s.description}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    await _refresh();
  }

  Future<void> _editGoals() async {
    final controllers = {
      'calories': TextEditingController(text: _calorieGoal.round().toString()),
      'protein': TextEditingController(text: _proteinGoal.round().toString()),
      'carbs': TextEditingController(text: _carbsGoal.round().toString()),
      'fat': TextEditingController(text: _fatGoal.round().toString()),
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Daily goals'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _goalField('Calories (kcal)', controllers['calories']!),
            _goalField('Protein (g)', controllers['protein']!),
            _goalField('Carbs (g)', controllers['carbs']!),
            _goalField('Fat (g)', controllers['fat']!),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (saved == true) {
      setState(() {
        _calorieGoal =
            double.tryParse(controllers['calories']!.text) ?? _calorieGoal;
        _proteinGoal =
            double.tryParse(controllers['protein']!.text) ?? _proteinGoal;
        _carbsGoal = double.tryParse(controllers['carbs']!.text) ?? _carbsGoal;
        _fatGoal = double.tryParse(controllers['fat']!.text) ?? _fatGoal;
      });
      await _refresh();
    }
  }

  Widget _goalField(String label, TextEditingController c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: c,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Food Suggestions',
            style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3)),
        backgroundColor: Colors.transparent,
        // Transparent app bars make Flutter pick white status bar icons,
        // which vanish on the light background.
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        actions: [
          // IconButton(
          //   icon: const Icon(Icons.flag_rounded),
          //   tooltip: 'Edit goals',
          //   onPressed: _editGoals,
          // ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: _loading
            ? const _LoadingState()
            : ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
          //   _Animated(index: 0, child: _buildHero()),
          //   const SizedBox(height: 20),
          //   _Animated(index: 1, child: _buildMacroCard()),
          //   const SizedBox(height: 20),
            _Animated(index: 0, child: _buildFridgeBanner()),
            const SizedBox(height: 26),
            if (_remaining != null && _remaining!.ringClosed)
              const _Animated(index: 3, child: _ClosedState())
            else ...[
              _Animated(index: 1, child: _buildFilterBar()),
              const SizedBox(height: 22),
              _Animated(
                index: 1,
                child: const Text('New ideas for you',
                    style: TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15.5)),
              ),
              const SizedBox(height: 2),
              _Animated(
                index: 2,
                child: const Text(
                  'Matched to your kitchen — not repeated from the last few days',
                  style: TextStyle(color: Colors.black54, fontSize: 12.5),
                ),
              ),
              const SizedBox(height: 14),
              if (_suggestionsFailed)
                _Animated(index: 3, child: _ErrorState(onRetry: _refresh))
              else if (_suggestions.isEmpty)
                _Animated(
                    index: 3,
                    child: _EmptyState(
                      hasPantry: !_pantry.isEmpty,
                      maxMissing: _maxMissing,
                    ))
              else if (visible.isEmpty)
                  _Animated(
                      index: 3,
                      child: _FilteredOutState(
                        total: _suggestions.length,
                        onClear: _clearScreenFilters,
                      ))
                else
                  ...visible.asMap().entries.map(
                        (e) => _Animated(
                      // Keyed by description: a NEW suggestion blurs in,
                      // unchanged ones keep their state.
                      key: ValueKey('sug_${e.value.description}'),
                      index: 3 + e.key,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _SuggestionBlock(
                          suggestion: e.value,
                          onLog: () => _logSuggestion(e.value),
                          onCook: () => _openCook(e.value),
                        ),
                      ),
                    ),
                  ),
            ],

            SizedBox(height: 70,)
          ],
        ),
      ),
    );
  }

  Widget _buildHero() {
    final r = _remaining;
    final consumedCalories = r == null ? 0.0 : _calorieGoal - r.calories;
    final progress =
    r == null ? 0.0 : (consumedCalories / _calorieGoal).clamp(0.0, 1.0);
    final over = r != null && r.ringClosed;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24),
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
      child: Center(
        child: SizedBox(
          width: 200,
          height: 200,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 200,
                height: 200,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => CircularProgressIndicator(
                    value: value,
                    strokeWidth: 14,
                    strokeCap: StrokeCap.round,
                    backgroundColor: Colors.black.withOpacity(0.10),
                    valueColor: AlwaysStoppedAnimation(
                        over ? Colors.redAccent : AppColors.good),
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (r == null)
                    const Text('—',
                        style: TextStyle(
                            fontSize: 46, fontWeight: FontWeight.w800))
                  else
                    AnimatedNumberText(
                      value: r.calories.round().abs(),
                      style: const TextStyle(
                        fontSize: 46,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                  const SizedBox(height: 2),
                  BlurSwitcher(
                    valueKey: r == null ? 'none' : (over ? 'over' : 'left'),
                    child: Text(
                      r == null ? '' : (over ? 'kcal over' : 'kcal left'),
                      style: const TextStyle(
                          color: Colors.black54, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMacroCard() {
    final r = _remaining;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: r == null
          ? const SizedBox(height: 60)
          : Row(
        children: [
          _macroColumn(
              'Protein', r.proteinG, _proteinGoal, AppColors.protein),
          _macroDivider(),
          _macroColumn('Carbs', r.carbsG, _carbsGoal, AppColors.carbs),
          _macroDivider(),
          _macroColumn('Fat', r.fatG, _fatGoal, AppColors.fat),
        ],
      ),
    );
  }

  Widget _macroDivider() => Container(
    width: 1,
    height: 46,
    color: Colors.black.withOpacity(0.08),
    margin: const EdgeInsets.symmetric(horizontal: 8),
  );

  Widget _macroColumn(
      String label, double remainingG, double goalG, Color color) {
    final consumed = (goalG - remainingG).clamp(0, goalG);
    final progress = goalG <= 0 ? 0.0 : (consumed / goalG).clamp(0.0, 1.0);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(color: Colors.black54, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 6),
          AnimatedNumberText(
            value: remainingG.round(),
            suffix: 'g',
            alignment: Alignment.centerLeft,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: progress),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 5,
                backgroundColor: Colors.black.withOpacity(0.08),
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Filters
  // ---------------------------------------------------------------------------

  /// "Filters" button + a scrolling row of the currently active filters.
  Widget _buildFilterBar() {
    final count = _activeFilterCount;
    final chips = <Widget>[
      _activeChip(
        _maxMissing == 0 ? '🛒 Only what I have' : '🛒 Buy up to $_maxMissing',
        onRemove: _maxMissing == 0
            ? null
            : () async {
          setState(() => _maxMissing = 0);
          await PrefsService.instance.setMaxMissingItems(0);
          await _refresh();
        },
      ),
      if (_avoid.isNotEmpty)
        _activeChip('🥗 ${_avoid.join(', ')}', onRemove: () async {
          setState(() => _avoid = []);
          await PrefsService.instance.setAvoidList([]);
          await _refresh();
        }),
      if (_maxTime != null)
        _activeChip('⏱ ≤ $_maxTime min',
            onRemove: () => setState(() => _maxTime = null)),
      if (_cuisine != null)
        _activeChip(_cuisine!, onRemove: () => setState(() => _cuisine = null)),
      if (_onlyWithRecipe)
        _activeChip('With recipe',
            onRemove: () => setState(() => _onlyWithRecipe = false)),
      if (_sort != _SortMode.bestFit)
        _activeChip(
            _sort == _SortMode.fastest ? 'Fastest first' : 'Most protein',
            onRemove: () => setState(() => _sort = _SortMode.bestFit)),
    ];

    return Row(
      children: [
        FilledButton.tonalIcon(
          onPressed: _openFilters,
          icon: Badge(
            isLabelVisible: count > 0,
            label: Text('$count'),
            child: const Icon(Icons.filter_list_rounded, size: 20),
          ),
          label: const Text('Filters',
              style: TextStyle(fontWeight: FontWeight.w700)),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.good.withOpacity(0.18),
            foregroundColor: Colors.black87,
            shape: const StadiumBorder(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final c in chips)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: c,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _activeChip(String label, {VoidCallback? onRemove}) {
    return Container(
      padding: EdgeInsets.fromLTRB(12, 6, onRemove == null ? 12 : 6, 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black.withOpacity(0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          if (onRemove != null) ...[
            const SizedBox(width: 2),
            GestureDetector(
              onTap: onRemove,
              behavior: HitTestBehavior.opaque,
              child: const Padding(
                padding: EdgeInsets.all(2),
                child:
                Icon(Icons.close_rounded, size: 15, color: Colors.black45),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openFilters() async {
    // Work on local copies; nothing changes until "Show meals" is tapped.
    var buy = _maxMissing;
    var time = _maxTime;
    var cuisine = _cuisine;
    var recipe = _onlyWithRecipe;
    var sort = _sort;
    final avoid = {..._avoid};

    Widget choice(String text, bool selected, VoidCallback onTap) {
      return ChoiceChip(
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
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? AppColors.good : Colors.black.withOpacity(0.1),
          ),
        ),
      );
    }

    Widget sectionLabel(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Text(text,
          style:
          const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
    );

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final caption = buy == 0
              ? 'Only meals made from what you already have'
              : buy == 1
              ? 'Meals missing at most 1 item you would buy'
              : 'Meals missing at most $buy items you would buy';

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.85,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Filters',
                              style: TextStyle(
                                  fontSize: 20, fontWeight: FontWeight.w800)),
                        ),
                        TextButton(
                          onPressed: () => setSheet(() {
                            buy = 0;
                            time = null;
                            cuisine = null;
                            recipe = false;
                            sort = _SortMode.bestFit;
                            avoid.clear();
                          }),
                          child: const Text('Reset'),
                        ),
                      ],
                    ),

                    // --- Products I can buy ---
                    sectionLabel('🛒 Products I can buy'),
                    Text(caption,
                        style: const TextStyle(
                            color: Colors.black54, fontSize: 12.5)),
                    StepSlider(
                      value: buy,
                      max: 5,
                      color: AppColors.good,
                      onChanged: (v) => setSheet(() => buy = v),
                      onChangeEnd: (_) {},
                    ),

                    // --- Diet / allergies (enforced by the C++ engine) ---
                    sectionLabel('🥗 Diet & allergies'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final w in const [
                          'vegetarian', 'vegan', 'meat', 'fish',
                          'dairy', 'gluten', 'nuts', 'egg',
                        ])
                          choice(
                            w == 'vegetarian' || w == 'vegan'
                                ? w[0].toUpperCase() + w.substring(1)
                                : 'No $w',
                            avoid.contains(w),
                                () => setSheet(() => avoid.contains(w)
                                ? avoid.remove(w)
                                : avoid.add(w)),
                          ),
                      ],
                    ),

                    // --- Cook time ---
                    sectionLabel('⏱ Cook time'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        choice('Any', time == null,
                                () => setSheet(() => time = null)),
                        for (final m in const [15, 30, 45])
                          choice('Up to $m min', time == m,
                                  () => setSheet(() => time = m)),
                      ],
                    ),

                    // --- Cuisine ---
                    if (_cuisines.isNotEmpty) ...[
                      sectionLabel('🍽 Cuisine'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          choice('Any', cuisine == null,
                                  () => setSheet(() => cuisine = null)),
                          for (final c in _cuisines)
                            choice(c, cuisine == c,
                                    () => setSheet(() => cuisine = c)),
                        ],
                      ),
                    ],

                    // --- Recipe toggle ---
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeColor: AppColors.good,
                      title: const Text('Only meals with a recipe',
                          style: TextStyle(
                              fontSize: 14.5, fontWeight: FontWeight.w700)),
                      subtitle: const Text('Shows the step-by-step Cook button',
                          style: TextStyle(fontSize: 12.5)),
                      value: recipe,
                      onChanged: (v) => setSheet(() => recipe = v),
                    ),

                    // --- Sort ---
                    sectionLabel('Sort by'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        choice('Best fit', sort == _SortMode.bestFit,
                                () => setSheet(() => sort = _SortMode.bestFit)),
                        choice('Fastest', sort == _SortMode.fastest,
                                () => setSheet(() => sort = _SortMode.fastest)),
                        choice('Most protein', sort == _SortMode.protein,
                                () => setSheet(() => sort = _SortMode.protein)),
                      ],
                    ),

                    const SizedBox(height: 24),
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
                        child: const Text('Show meals',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (applied != true || !mounted) return;

    final buyChanged = buy != _maxMissing;
    final avoidChanged = avoid.length != _avoid.length ||
        !avoid.containsAll(_avoid);
    setState(() {
      _avoid = avoid.toList();
      _maxMissing = buy;
      _maxTime = time;
      _cuisine = cuisine;
      _onlyWithRecipe = recipe;
      _sort = sort;
    });
    // Only the buy limit and the diet flags change which meals are possible,
    // so only they need the C++ engine again.
    if (avoidChanged) await PrefsService.instance.setAvoidList(_avoid);
    if (buyChanged) await PrefsService.instance.setMaxMissingItems(buy);
    if (buyChanged || avoidChanged) await _refresh();
  }

  Widget _buildFridgeBanner() {
    final empty = _pantry.isEmpty;
    return
      Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: _openFridgeSetup,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 260),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              color: empty ? AppColors.good.withOpacity(0.10) : AppColors.card,
              border: Border.all(
                color: empty
                    ? AppColors.good.withOpacity(0.4)
                    : Colors.black.withOpacity(0.06),
              ),
            ),
            child: Row(
              children: [
                BlurSwitcher(
                  valueKey: empty,
                  child: Text(empty ? '🧊' : '🧺',
                      style: const TextStyle(fontSize: 40)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BlurSwitcher(
                        valueKey: empty
                            ? 'e'
                            : '${_pantry.items.length}-${_pantry.equipment.length}',
                        alignment: Alignment.centerLeft,
                        child: Text(
                          empty
                              ? "What's in your kitchen?"
                              : '${_pantry.items.length} items · ${_pantry.equipment.length} tools',
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        empty
                            ? 'Pick your ingredients — no typing needed'
                            : _unrecognised.isNotEmpty
                            ? "Not in recipes yet: ${_unrecognised.join(', ')}"
                            : 'Tap to update what you have',
                        style: const TextStyle(
                            color: Colors.black54, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    color: empty ? AppColors.good : Colors.black38),
              ],
            ),
          ),
        ),
      );
  }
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

class _SuggestionBlock extends StatelessWidget {
  final FoodSuggestion suggestion;
  final VoidCallback onLog;
  final VoidCallback onCook;

  const _SuggestionBlock({
    required this.suggestion,
    required this.onLog,
    required this.onCook,
  });

  @override
  Widget build(BuildContext context) {
    final s = suggestion;
    final tagBits = [
      if (s.cuisineTag != null && s.cuisineTag!.isNotEmpty) s.cuisineTag!,
      if (s.timeMinutes != null) '${s.timeMinutes} min',
    ];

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
          if (tagBits.isNotEmpty) ...[
            Text(tagBits.join(' · '),
                style: const TextStyle(color: Colors.black54, fontSize: 11.5)),
            const SizedBox(height: 6),
          ],
          Text(s.description,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          Row(
            children: [
              _stat('${s.calories.round()}', 'kcal'),
              _statDivider(),
              _stat('${s.proteinG.round()}g', 'protein',
                  color: AppColors.protein),
              _statDivider(),
              _stat('${s.carbsG.round()}g', 'carbs', color: AppColors.carbs),
              _statDivider(),
              _stat('${s.fatG.round()}g', 'fat', color: AppColors.fat),
            ],
          ),
          const SizedBox(height: 10),
          Text(s.reason,
              style: const TextStyle(color: Colors.black54, fontSize: 13)),
          if (s.ingredientsUsed.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Uses ${s.ingredientsUsed.join(', ')}',
              style: const TextStyle(color: Colors.black45, fontSize: 12),
            ),
          ],
          if (s.prepNote != null && s.prepNote!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            // (A Border with only one side + borderRadius crashes in Flutter,
            //  so the accent bar is a separate child instead.)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                color: AppColors.good.withOpacity(0.10),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: 3, color: AppColors.good),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          child: Text(s.prepNote!,
                              style: const TextStyle(fontSize: 12.5)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          _FitMeter(score: s.fitScore),
          const SizedBox(height: 12),
          Row(
            children: [
              if (s.recipeId != null) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onCook,
                    icon: const Icon(Icons.restaurant_menu_rounded, size: 18),
                    label: const Text('Cook',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.black87,
                      side: BorderSide(color: AppColors.good.withOpacity(0.8)),
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FilledButton(
                  onPressed: onLog,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.good,
                    foregroundColor: Colors.black87,
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  child: const Text('Log this',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(String value, String label, {Color? color}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: color ?? Colors.black87)),
        Text(label,
            style: const TextStyle(color: Colors.black45, fontSize: 10.5)),
      ],
    );
  }

  Widget _statDivider() => Container(
    width: 1,
    height: 26,
    color: Colors.black.withOpacity(0.08),
    margin: const EdgeInsets.symmetric(horizontal: 12),
  );
}

/// A quiet horizontal fit indicator instead of a raw "72/100" number.
class _FitMeter extends StatelessWidget {
  final double score;
  const _FitMeter({required this.score});

  @override
  Widget build(BuildContext context) {
    final fraction = (score / 100).clamp(0.0, 1.0);
    final color = score >= 70
        ? AppColors.good
        : (score >= 45 ? AppColors.carbs : Colors.black38);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 46,
          height: 5,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: fraction),
              duration: const Duration(milliseconds: 800),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                backgroundColor: Colors.black.withOpacity(0.08),
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Text('Fit',
            style: TextStyle(color: Colors.black45, fontSize: 11)),
      ],
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    return const Center(child: CircularProgressIndicator());
  }
}

class _ClosedState extends StatelessWidget {
  const _ClosedState();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.good.withOpacity(0.12),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.good.withOpacity(0.4)),
      ),
      child: const Row(
        children: [
          Icon(Icons.check_circle_rounded, color: AppColors.good),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Ring closed for today. Nice work — no suggestions needed.',
              style: TextStyle(fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final bool hasPantry;
  final int maxMissing;
  const _EmptyState({required this.hasPantry, this.maxMissing = 0});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Column(
        children: [
          const Icon(Icons.restaurant_rounded, color: Colors.black38, size: 30),
          const SizedBox(height: 8),
          Text(
            hasPantry
                ? (maxMissing == 0
                ? "No meal fits exactly what you have and your cooking tools"
                : "Couldn't find a match with what you have and your cooking tools")
                : "Tell me what's in your kitchen above to get started",
            style: const TextStyle(fontSize: 14),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            hasPantry
                ? (maxMissing < 5
                ? 'Open Filters and raise "Products I can buy", or add more ingredients or tools'
                : 'Try adding more ingredients or cooking tools')
                : "Or log a few meals so today's numbers fill in",
            style: const TextStyle(color: Colors.black45, fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _FilteredOutState extends StatelessWidget {
  final int total;
  final VoidCallback onClear;
  const _FilteredOutState({required this.total, required this.onClear});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: Column(
        children: [
          const Icon(Icons.filter_alt_off_rounded,
              color: Colors.black38, size: 30),
          const SizedBox(height: 8),
          const Text('No meals match these filters',
              style: TextStyle(fontSize: 14)),
          const SizedBox(height: 4),
          Text(
            '$total ${total == 1 ? 'idea is' : 'ideas are'} hidden by your filters',
            style: const TextStyle(color: Colors.black45, fontSize: 12),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: onClear, child: const Text('Clear filters')),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final VoidCallback onRetry;
  const _ErrorState({required this.onRetry});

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
          const Text("Couldn't load meal ideas",
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text(
            'Something went wrong while preparing your suggestions. Please try again.',
            style: TextStyle(color: Colors.black54, fontSize: 13),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: onRetry,
            child: const Text('Try again'),
          ),
        ],
      ),
    );
  }
}

/// A snapping slider with visible stops, tap-to-jump, haptics and a thumb
/// that follows the finger smoothly, then settles on the nearest stop.
class StepSlider extends StatefulWidget {
  final int value;
  final int max;
  final Color color;
  final ValueChanged<int> onChanged; // fires live as the step changes
  final ValueChanged<int> onChangeEnd; // fires when the finger lifts / tap

  const StepSlider({
    super.key,
    required this.value,
    required this.max,
    required this.color,
    required this.onChanged,
    required this.onChangeEnd,
  });

  @override
  State<StepSlider> createState() => _StepSliderState();
}

class _StepSliderState extends State<StepSlider> {
  static const double _pad = 16; // space at both ends so the thumb fits
  static const double _thumb = 28;
  static const double _trackH = 8;
  static const double _centerY = 18;

  double? _drag; // fractional position while dragging, null otherwise

  double _fracFor(double dx, double width) {
    final usable = width - _pad * 2;
    return ((dx - _pad) / usable).clamp(0.0, 1.0) * widget.max;
  }

  void _emit(int step) {
    if (step != widget.value) {
      HapticFeedback.selectionClick();
      widget.onChanged(step);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final usable = w - _pad * 2;
      final dragging = _drag != null;
      double xOf(double s) => _pad + usable * s / widget.max;

      return Semantics(
        slider: true,
        value: '${widget.value}',
        increasedValue: '${(widget.value + 1).clamp(0, widget.max)}',
        decreasedValue: '${(widget.value - 1).clamp(0, widget.max)}',
        onIncrease: () {
          if (widget.value < widget.max) {
            widget.onChanged(widget.value + 1);
            widget.onChangeEnd(widget.value + 1);
          }
        },
        onDecrease: () {
          if (widget.value > 0) {
            widget.onChanged(widget.value - 1);
            widget.onChangeEnd(widget.value - 1);
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final step = _fracFor(d.localPosition.dx, w).round();
            _emit(step);
            widget.onChangeEnd(step);
          },
          onHorizontalDragStart: (d) {
            final f = _fracFor(d.localPosition.dx, w);
            setState(() => _drag = f);
            _emit(f.round());
          },
          onHorizontalDragUpdate: (d) {
            final f = _fracFor(d.localPosition.dx, w);
            setState(() => _drag = f);
            _emit(f.round());
          },
          onHorizontalDragEnd: (_) {
            setState(() => _drag = null);
            widget.onChangeEnd(widget.value);
          },
          onHorizontalDragCancel: () {
            setState(() => _drag = null);
            widget.onChangeEnd(widget.value);
          },
          child: SizedBox(
            height: 62,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: _drag ?? widget.value.toDouble()),
              // No lag while dragging; a soft settle when snapping/tapping.
              duration:
              dragging ? Duration.zero : const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              builder: (context, pos, _) {
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Empty track
                    Positioned(
                      left: _pad,
                      right: _pad,
                      top: _centerY - _trackH / 2,
                      height: _trackH,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(_trackH),
                        ),
                      ),
                    ),
                    // Filled track
                    Positioned(
                      left: _pad,
                      top: _centerY - _trackH / 2,
                      height: _trackH,
                      width: usable * pos / widget.max,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [
                            widget.color.withOpacity(0.55),
                            widget.color,
                          ]),
                          borderRadius: BorderRadius.circular(_trackH),
                        ),
                      ),
                    ),
                    // Stop dots
                    for (var i = 0; i <= widget.max; i++)
                      Positioned(
                        left: xOf(i.toDouble()) - 2.5,
                        top: _centerY - 2.5,
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i <= pos + 0.01
                                ? Colors.white.withOpacity(0.85)
                                : Colors.black.withOpacity(0.18),
                          ),
                        ),
                      ),
                    // Thumb
                    Positioned(
                      left: xOf(pos) - _thumb / 2,
                      top: _centerY - _thumb / 2,
                      child: AnimatedScale(
                        scale: dragging ? 1.15 : 1.0,
                        duration: const Duration(milliseconds: 150),
                        curve: Curves.easeOut,
                        child: Container(
                          width: _thumb,
                          height: _thumb,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: widget.color,
                            border: Border.all(color: Colors.white, width: 3),
                            boxShadow: [
                              BoxShadow(
                                color: widget.color
                                    .withOpacity(dragging ? 0.55 : 0.35),
                                blurRadius: dragging ? 14 : 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // Labels, centered exactly under each stop
                    for (var i = 0; i <= widget.max; i++)
                      Positioned(
                        left: xOf(i.toDouble()) - 16,
                        width: 32,
                        top: 40,
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 180),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: i == widget.value ? 13 : 11.5,
                            fontWeight: i == widget.value
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: i == widget.value
                                ? Colors.black87
                                : Colors.black38,
                          ),
                          child: Text(i == 0 ? 'None' : '$i',
                              textAlign: TextAlign.center,
                              softWrap: false,
                              overflow: TextOverflow.visible),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    });
  }
}