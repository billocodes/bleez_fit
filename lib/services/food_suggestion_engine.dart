import 'dart:math';
import '../native/bleez_native.dart';
import 'db_service.dart';
import 'pantry_service.dart';
import 'prefs_service.dart';

/// One recommended meal to help close today's calorie ring.
/// (Same shape the UI already uses; now filled by the C++ engine.)
class FoodSuggestion {
  final String description;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  /// 0-100, computed by the C++ recipe engine: how well one serving matches
  /// what this meal should provide, blended with how many of the ingredients
  /// the user already has.
  final double fitScore;

  /// Where the idea came from. Always 'engine' (the on-device C++ engine).
  final String source;

  /// Short human-readable explanation of why this was picked.
  final String reason;

  /// Which of the user's selected fridge items this suggestion uses.
  final List<String> ingredientsUsed;

  /// Short prep instructions.
  final String? prepNote;

  /// Optional cuisine tag for display.
  final String? cuisineTag;

  /// Rough prep + cook time in minutes.
  final int? timeMinutes;

  /// Id of the recipe in the C++ engine; cook mode uses it to fetch the steps.
  final int? recipeId;

  FoodSuggestion({
    required this.description,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.fitScore,
    required this.reason,
    this.source = 'engine',
    this.ingredientsUsed = const [],
    this.prepNote,
    this.cuisineTag,
    this.timeMinutes,
    this.recipeId,
  });
}

/// Remaining calories/macros for the day — what's left to hit today's goals.
class RemainingTargets {
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  RemainingTargets({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  bool get ringClosed => calories <= 0;
}

class FoodSuggestionEngine {
  final DbService _dbService;

  FoodSuggestionEngine({DbService? dbService})
      : _dbService = dbService ?? DbService.instance;

  /// Meals eaten within this many days are not suggested again. The built-in
  /// recipe list is finite, so "never ever repeat" would run out; raise this
  /// number for stricter variety.
  static const int _repeatLookbackDays = 7;

  /// No single meal is aimed above this many kcal, even when lots of the
  /// day's budget is left.
  static const double _maxMealKcal = 900;

  /// Set when the C++ engine could not run (e.g. library not built).
  /// null means the last call worked, even if it found no meals.
  String? lastError;

  /// Fridge items the C++ pantry sync could not recognise (from
  /// bf_pantry_report). Empty when everything was understood.
  List<String> lastUnrecognised = [];

  /// Names served this app session, so a refresh doesn't hand back the
  /// same batch again.
  final Set<String> _servedThisSession = {};

  /// Computes what's left of today's calorie/macro goals.
  Future<RemainingTargets> remainingFor({
    required double calorieGoal,
    required double proteinGoal,
    required double carbsGoal,
    required double fatGoal,
    DateTime? day,
  }) async {
    final totals = await _dbService.totalsForDay(day ?? DateTime.now());
    return RemainingTargets(
      calories: calorieGoal - (totals['calories'] ?? 0),
      proteinG: max(0, proteinGoal - (totals['protein'] ?? 0)),
      carbsG: max(0, carbsGoal - (totals['carbs'] ?? 0)),
      fatG: max(0, fatGoal - (totals['fat'] ?? 0)),
    );
  }

  /// Main entry point. Flow = the project flowchart:
  ///   pantry sync (C++) -> recipe engine (C++) -> top matches.
  Future<List<FoodSuggestion>> suggestForRing({
    required double calorieGoal,
    required double proteinGoal,
    required double carbsGoal,
    required double fatGoal,
    List<String> fridgeItems = const [],
    List<String> equipment = const [],
    DateTime? day,
    int maxSuggestions = 6,

    /// Most products the user is willing to buy for one meal.
    /// 0 = only meals made entirely from what they already have.
    int maxMissing = 0,
  }) async {
    maxMissing = maxMissing.clamp(0, 5);
    lastError = null;
    lastUnrecognised = [];

    final today = day ?? DateTime.now();
    final remaining = await remainingFor(
      calorieGoal: calorieGoal,
      proteinGoal: proteinGoal,
      carbsGoal: carbsGoal,
      fatGoal: fatGoal,
      day: today,
    );
    if (remaining.ringClosed) return [];

    // Recently eaten meals are skipped.
    final profiles =
        await _dbService.foodHistoryProfiles(lookbackDays: _repeatLookbackDays);
    final neverSuggest = <String>{
      ...profiles.map((p) => _normalize(p.description)),
      ..._servedThisSession,
    };

    // What this ONE meal should provide = what is left / meals still to eat.
    final target = _targetForNextMeal(remaining, DateTime.now());

    List<NativeMeal> meals = [];
    try {
      final native = BleezNative.instance;
      // Kitchen setup (B): tool flags come from the C++ profile file. If there
      // is none yet (first launch / app updated), build them from the saved
      // equipment names and store the profile for next time.
      var toolFlags = await PantryService.instance.loadToolFlags();
      if (toolFlags < 0) {
        toolFlags = native.toolsFromNames(equipment);
        if (equipment.isNotEmpty) {
          native.saveProfile(
              await PantryService.instance.profilePath(), toolFlags);
        }
      }
      // Diet / allergies chosen by the user -> flags the engine always enforces.
      final avoidFlags =
          native.avoidFromNames(await PrefsService.instance.getAvoidList());

      native.syncPantry(fridgeItems);                        // pantry sync (C)
      lastUnrecognised = native
          .pantryReport()
          .where((l) => l.isUnknown)
          .map((l) => l.typed)
          .toList();

      // Recipe engine (D). The C++ side enforces cooking tools (a recipe
      // needing a tool the user lacks is never returned) and the "products I
      // can buy" limit; the length check below is a safety net for the latter.
      final candidates = native
          .suggestOnce(
            toolFlags: toolFlags,
            avoidFlags: avoidFlags,
            kcal: target.calories,
            protein: target.proteinG,
            carbs: target.carbsG,
            fat: target.fatG,
            topN: 10,
            maxMissing: maxMissing,
          )
          .where((m) => m.missing.length <= maxMissing)
          .toList();

      // Never repeat recent meals. If that leaves nothing, allow repeats of
      // what was already shown THIS session (not of what was eaten).
      final eaten = profiles.map((p) => _normalize(p.description)).toSet();
      meals = candidates
          .where((m) => !neverSuggest.contains(_normalize(m.name)))
          .toList();
      if (meals.isEmpty) {
        meals = candidates
            .where((m) => !eaten.contains(_normalize(m.name)))
            .toList();
      }
    } catch (e) {
      lastError = 'suggestions_unavailable'; // flag only; never shown
      return [];
    }

    final result = meals
        .take(maxSuggestions)
        .map((m) => _toSuggestion(m, target))
        .toList();

    _servedThisSession.addAll(result.map((s) => _normalize(s.description)));
    if (_servedThisSession.length > 80) {
      final excess = _servedThisSession.length - 80;
      _servedThisSession.removeAll(_servedThisSession.take(excess));
    }
    return result;
  }

  FoodSuggestion _toSuggestion(NativeMeal m, RemainingTargets target) {
    final String reason;
    if (m.missing.isEmpty) {
      reason = 'You have everything for this one — about ${m.kcal.round()} kcal '
          'per serving, aimed at ~${target.calories.round()} kcal for your next meal.';
    } else {
      final n = m.missing.length;
      reason = 'About ${m.kcal.round()} kcal per serving for your next meal. '
          'You would need to buy $n ${n == 1 ? 'item' : 'items'}: '
          '${m.missing.join(', ')}.';
    }
    return FoodSuggestion(
      description: m.name,
      calories: m.kcal,
      proteinG: m.protein,
      carbsG: m.carbs,
      fatG: m.fat,
      fitScore: m.score,
      reason: reason,
      ingredientsUsed: m.used.map(_capitalize).toList(),
      prepNote: '${m.prep.split(';').length} steps · tap Cook to follow along.',
      cuisineTag: m.cuisine,
      timeMinutes: m.minutes,
      recipeId: m.id,
    );
  }

  /// Splits what is left of the day across the meals still to come, and caps
  /// the size of one meal.
  RemainingTargets _targetForNextMeal(RemainingTargets r, DateTime now) {
    final mealsLeft = _mealsLeftFor(now);
    double factor = 1.0 / mealsLeft;
    final kcalPerMeal = r.calories * factor;
    if (kcalPerMeal > _maxMealKcal) factor = _maxMealKcal / r.calories;
    return RemainingTargets(
      calories: r.calories * factor,
      proteinG: r.proteinG * factor,
      carbsG: r.carbsG * factor,
      fatG: r.fatG * factor,
    );
  }

  /// Meals still to eat today, including the one being suggested.
  int _mealsLeftFor(DateTime time) {
    final h = time.hour;
    if (h < 11) return 3; // breakfast, lunch, dinner
    if (h < 15) return 2; // lunch, dinner
    return 1;             // dinner or late snack
  }

  String _normalize(String s) => s.trim().toLowerCase();

  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
