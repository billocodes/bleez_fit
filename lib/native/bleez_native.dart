// lib/native/bleez_native.dart
// Bridge between Dart and the C++ food engine in /native (dart:ffi).
// Needs in pubspec.yaml:   ffi: ^2.1.0

import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

/// One meal returned by the C++ recipe engine. Nutrition is PER SERVING.
class NativeMeal {
  final int id;
  final String name;
  final double kcal, protein, carbs, fat;
  final double coveragePercent;   // share of ingredients the user already has
  final double score;             // 0..100, higher = better fit
  final List<String> used;        // ingredients the user has
  final List<String> missing;     // ingredients the user would need to buy
  final String cuisine;
  final int minutes;
  final String prep;

  NativeMeal({
    required this.id,
    required this.name,
    required this.kcal,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.coveragePercent,
    required this.score,
    required this.used,
    required this.missing,
    required this.cuisine,
    required this.minutes,
    required this.prep,
  });

  /// Parses one engine line:
  /// id|name|kcal|protein|carbs|fat|coverage%|score|used|missing|cuisine|minutes|prep
  static NativeMeal? fromLine(String line) {
    final f = line.split('|');
    if (f.length < 13) return null;
    List<String> list(String s) => s.isEmpty ? <String>[] : s.split(',');
    try {
      return NativeMeal(
        id: int.parse(f[0]),
        name: f[1],
        kcal: double.parse(f[2]),
        protein: double.parse(f[3]),
        carbs: double.parse(f[4]),
        fat: double.parse(f[5]),
        coveragePercent: double.parse(f[6]),
        score: double.parse(f[7]),
        used: list(f[8]),
        missing: list(f[9]),
        cuisine: f[10],
        minutes: int.parse(f[11]),
        prep: f.sublist(12).join('|'),
      );
    } catch (_) {
      return null;
    }
  }
}

/// One ingredient line of a cooking guide (grams already scaled to servings).
class CookIngredient {
  final String name;
  final int grams;
  CookIngredient(this.name, this.grams);
}

/// One cooking step. [seconds] > 0 means the step has a timer.
class CookStep {
  final String text;
  final int seconds;
  CookStep(this.text, this.seconds);
}

/// Everything cook mode needs, built by the C++ engine (cook.cpp).
class CookGuide {
  final String title;
  final int servings;
  final int minutes;
  final String cuisine;
  final String tools;
  final List<CookIngredient> ingredients;
  final List<CookStep> steps;

  CookGuide({
    required this.title,
    required this.servings,
    required this.minutes,
    required this.cuisine,
    required this.tools,
    required this.ingredients,
    required this.steps,
  });

  /// Parses lines: H|name|servings|minutes|cuisine|tools,
  /// I|ingredient|grams, S|step text|timer seconds
  static CookGuide? parse(String text) {
    String title = '', cuisine = '', tools = '';
    int servings = 1, minutes = 0;
    final ingredients = <CookIngredient>[];
    final steps = <CookStep>[];
    bool sawHeader = false;
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final f = line.split('|');
      if (f[0] == 'H' && f.length >= 6) {
        title = f[1];
        servings = int.tryParse(f[2]) ?? 1;
        minutes = int.tryParse(f[3]) ?? 0;
        cuisine = f[4];
        tools = f[5];
        sawHeader = true;
      } else if (f[0] == 'I' && f.length >= 3) {
        ingredients.add(CookIngredient(f[1], int.tryParse(f[2]) ?? 0));
      } else if (f[0] == 'S' && f.length >= 3) {
        steps.add(CookStep(f.sublist(1, f.length - 1).join('|'),
            int.tryParse(f.last) ?? 0));
      }
    }
    if (!sawHeader || steps.isEmpty) return null;
    return CookGuide(
      title: title, servings: servings, minutes: minutes, cuisine: cuisine,
      tools: tools, ingredients: ingredients, steps: steps,
    );
  }
}

/// One line of the pantry report: how the engine understood a fridge item.
/// Engine format: STATUS|typed name|matched food|grams
/// STATUS = EXACT, FUZZY (typo fixed) or UNKNOWN (not recognised).
class PantryReportLine {
  final String status;
  final String typed;
  final String matched;
  final int grams;
  PantryReportLine(this.status, this.typed, this.matched, this.grams);

  bool get isUnknown => status == 'UNKNOWN';
  bool get isFuzzy => status == 'FUZZY';

  static PantryReportLine? fromLine(String line) {
    final f = line.split('|');
    if (f.length < 4) return null;
    return PantryReportLine(f[0], f[1], f[2], int.tryParse(f[3]) ?? 0);
  }
}

/// A reason / warning from the calorie coach (code is stable, text is for people).
class TargetWarning {
  final String code;
  final String text;
  TargetWarning(this.code, this.text);
}

/// Result of the C++ calorie coach (calorie.cpp).
/// status: OK, ADJUSTED (goal made safer), UNRELIABLE (formulas weak for this
/// person), BLOCKED (unsafe request) or INVALID (impossible input).
class NativeTargets {
  /// The app treats a confidence below this as "not a good answer".
  static const int goodConfidence = 70;

  final String status;
  final int confidence; // 0..100
  final String method;
  final double bmr, tdee, kcal, proteinG, carbsG, fatG;
  final int waterMl;
  final double sleepHours, kgPerWeek, weeks, bmi, activityMultiplier;
  final List<TargetWarning> warnings;

  NativeTargets({
    required this.status,
    required this.confidence,
    required this.method,
    required this.bmr,
    required this.tdee,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.waterMl,
    required this.sleepHours,
    required this.kgPerWeek,
    required this.weeks,
    required this.bmi,
    required this.activityMultiplier,
    required this.warnings,
  });

  bool get isGood =>
      (status == 'OK' || status == 'ADJUSTED') && confidence >= goodConfidence;

  /// UNRELIABLE results still carry numbers (a rough estimate).
  bool get hasNumbers =>
      status == 'OK' || status == 'ADJUSTED' || status == 'UNRELIABLE';

  /// Parses: R|status|confidence|method|bmr|tdee|kcal|protein|carbs|fat|
  ///         waterMl|sleepH|kgPerWeek|weeks|bmi|activityMult  (+ W|code|text)
  static NativeTargets? parse(String text) {
    List<String>? r;
    final warnings = <TargetWarning>[];
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final f = line.split('|');
      if (f[0] == 'R' && f.length >= 16) r = f;
      if (f[0] == 'W' && f.length >= 3) {
        warnings.add(TargetWarning(f[1], f.sublist(2).join('|')));
      }
    }
    if (r == null) return null;
    double d(int i) => double.tryParse(r![i]) ?? 0;
    return NativeTargets(
      status: r[1],
      confidence: int.tryParse(r[2]) ?? 0,
      method: r[3],
      bmr: d(4),
      tdee: d(5),
      kcal: d(6),
      proteinG: d(7),
      carbsG: d(8),
      fatG: d(9),
      waterMl: d(10).round(),
      sleepHours: d(11),
      kgPerWeek: d(12),
      weeks: d(13),
      bmi: d(14),
      activityMultiplier: d(15),
      warnings: warnings,
    );
  }
}

/// One food the C++ meal calculator understood.
class MealItem {
  final String food;        // name in the food table
  final String typed;       // what the user wrote
  final double grams, kcal, proteinG, carbsG, fatG;
  final String matchKind;   // EXACT, ALIAS, PLURAL, CONTAINS, FUZZY
  final String amountKind;  // EXACT (grams given), UNIT (cups/pieces), DEFAULT (assumed)
  MealItem(this.food, this.typed, this.grams, this.kcal, this.proteinG,
      this.carbsG, this.fatG, this.matchKind, this.amountKind);
}

/// Result of the C++ food calorie calculator (meal.cpp).
/// status: OK, PARTIAL (part not recognised), UNKNOWN (nothing recognised), EMPTY.
class MealAnalysis {
  /// The app treats a confidence below this as "not a good answer".
  static const int goodConfidence = 70;

  final String status;
  final int confidence; // 0..100
  final double kcal, proteinG, carbsG, fatG, grams;
  final String description;
  final List<MealItem> items;
  final List<String> unknown;
  final List<TargetWarning> warnings;

  MealAnalysis({
    required this.status,
    required this.confidence,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.grams,
    required this.description,
    required this.items,
    required this.unknown,
    required this.warnings,
  });

  bool get isGood => status == 'OK' && confidence >= goodConfidence;

  /// Numbers exist for at least part of the meal.
  bool get hasNumbers => status == 'OK' || status == 'PARTIAL';

  /// Parses: R|status|conf|kcal|p|c|f|grams, D|text, I|..., U|text, W|code|text
  static MealAnalysis? parse(String text) {
    List<String>? r;
    String desc = '';
    final items = <MealItem>[];
    final unknown = <String>[];
    final warnings = <TargetWarning>[];
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final f = line.split('|');
      switch (f[0]) {
        case 'R':
          if (f.length >= 8) r = f;
          break;
        case 'D':
          desc = f.sublist(1).join('|');
          break;
        case 'I':
          if (f.length >= 10) {
            double d(int i) => double.tryParse(f[i]) ?? 0;
            items.add(MealItem(f[1], f[2], d(3), d(4), d(5), d(6), d(7), f[8], f[9]));
          }
          break;
        case 'U':
          if (f.length >= 2) unknown.add(f.sublist(1).join('|'));
          break;
        case 'W':
          if (f.length >= 3) warnings.add(TargetWarning(f[1], f.sublist(2).join('|')));
          break;
      }
    }
    if (r == null) return null;
    double d(int i) => double.tryParse(r![i]) ?? 0;
    return MealAnalysis(
      status: r[1],
      confidence: int.tryParse(r[2]) ?? 0,
      kcal: d(3),
      proteinG: d(4),
      carbsG: d(5),
      fatG: d(6),
      grams: d(7),
      description: desc,
      items: items,
      unknown: unknown,
      warnings: warnings,
    );
  }
}

class BleezNative {
  BleezNative._(DynamicLibrary lib)
      : _toolsFromCsv = lib.lookupFunction<_StrToIntC, _StrToIntD>('bf_tools_from_csv'),
        _avoidFromCsv = lib.lookupFunction<_StrToIntC, _StrToIntD>('bf_avoid_from_csv'),
        _pantrySync = lib.lookupFunction<_StrToIntC, _StrToIntD>('bf_pantry_sync'),
        _profileSave = lib.lookupFunction<_ProfileSaveC, _ProfileSaveD>('bf_profile_save'),
        _profileLoad = lib.lookupFunction<_StrToIntC, _StrToIntD>('bf_profile_load'),
        _pantryReport = lib.lookupFunction<_NoArgStrC, _NoArgStrD>('bf_pantry_report'),
        _analyzeMeal = lib.lookupFunction<_StrToStrC, _StrToStrD>('bf_analyze_meal'),
        _calcTargets = lib.lookupFunction<_CalcC, _CalcD>('bf_calc_targets'),
        _checkTargets = lib.lookupFunction<_CheckC, _CheckD>('bf_check_targets'),
        _suggest = lib.lookupFunction<_SuggestC, _SuggestD>('bf_suggest'),
        _cookGuide = lib.lookupFunction<_CookC, _CookD>('bf_cook_guide');

  /// One shared instance for the whole app (loads the library on first use).
  static final BleezNative instance = BleezNative._(_openLibrary());

  static DynamicLibrary _openLibrary() {
    if (Platform.isAndroid) return DynamicLibrary.open('libbleez_engine.so');
    if (Platform.isIOS) {
      return DynamicLibrary.open('bleez_native.framework/bleez_native'); // CocoaPod
    }
    if (Platform.isMacOS) return DynamicLibrary.open('libbleez_engine.dylib');
    if (Platform.isWindows) return DynamicLibrary.open('bleez_engine.dll');
    return DynamicLibrary.open('libbleez_engine.so'); // Linux
  }

  final _StrToIntD _toolsFromCsv;
  final _StrToIntD _avoidFromCsv;
  final _StrToIntD _pantrySync;
  final _ProfileSaveD _profileSave;
  final _StrToIntD _profileLoad;
  final _NoArgStrD _pantryReport;
  final _StrToStrD _analyzeMeal;
  final _CalcD _calcTargets;
  final _CheckD _checkTargets;
  final _SuggestD _suggest;
  final _CookD _cookGuide;

  // Dart String -> C string, call f, free the C string.
  int _callWithText(String text, int Function(Pointer<Utf8>) f) {
    final ptr = text.toNativeUtf8();
    try {
      return f(ptr);
    } finally {
      malloc.free(ptr);
    }
  }

  /// Equipment names from the app ("Stove", "Air fryer", ...) -> bit flags.
  int toolsFromNames(List<String> names) =>
      _callWithText(names.join(','), _toolsFromCsv);

  /// Diet words ("vegan", "nuts", ...) -> bit flags of things to avoid.
  int avoidFromNames(List<String> names) =>
      _callWithText(names.join(','), _avoidFromCsv);

  /// Loads the fridge/pantry into the engine. Returns how many items it
  /// recognised (items are matched by name; typos are fixed by fuzzy search).
  int syncPantry(List<String> items) =>
      _callWithText(items.join(';'), _pantrySync);

  /// Saves the kitchen-tool flags to a profile file at [path] (C++ writes it).
  /// Returns true on success.
  bool saveProfile(String path, int toolFlags) {
    final ptr = path.toNativeUtf8();
    try {
      return _profileSave(ptr, toolFlags) == 1;
    } finally {
      malloc.free(ptr);
    }
  }

  /// Reads the profile file at [path]. Returns the saved tool flags, or -1
  /// when there is no valid profile yet (first launch).
  int loadProfile(String path) => _callWithText(path, _profileLoad);

  /// How the last [syncPantry] call understood each item (exact / typo fixed /
  /// unknown). Call right after [syncPantry].
  List<PantryReportLine> pantryReport() {
    final text = _pantryReport().toDartString(); // copy at once
    final lines = <PantryReportLine>[];
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final l = PantryReportLine.fromLine(line);
      if (l != null) lines.add(l);
    }
    return lines;
  }

  /// Food calorie calculator: reads free text like "2 eggs, 150g rice and a
  /// banana" and adds up calories + macros on the device. Returns null only if
  /// the engine's text could not be read.
  MealAnalysis? analyzeMeal(String text) {
    final ptr = text.toNativeUtf8();
    try {
      final out = _analyzeMeal(ptr).toDartString(); // copy at once
      return MealAnalysis.parse(out);
    } finally {
      malloc.free(ptr);
    }
  }

  /// Calorie coach. sex: 0 male / 1 female. activity: 0 sedentary .. 4 very
  /// active. goal: 0 lose, 1 maintain, 2 gain, 3 auto (from the target weight).
  /// bodyFatPct <= 0 = unknown, targetWeightKg 0 = none, daysToTarget 0 = no
  /// deadline. Returns null only if the engine's text could not be read.
  NativeTargets? calcTargets({
    required int sex,
    required int age,
    required double heightCm,
    required double weightKg,
    double bodyFatPct = 0,
    required int activity,
    int workoutsPerWeek = 0,
    int goal = 3,
    double targetWeightKg = 0,
    int daysToTarget = 0,
  }) {
    final text = _calcTargets(sex, age, heightCm, weightKg, bodyFatPct,
            activity, workoutsPerWeek, goal, targetWeightKg, daysToTarget)
        .toDartString(); // copy at once
    return NativeTargets.parse(text);
  }

  /// Safety check for targets that came from elsewhere (e.g. the AI).
  /// Empty list = they look sane.
  List<TargetWarning> checkTargets({
    required int sex,
    required int age,
    required double weightKg,
    required double kcal,
    required double proteinG,
    required double carbsG,
    required double fatG,
  }) {
    final text = _checkTargets(sex, age, weightKg, kcal, proteinG, carbsG, fatG)
        .toDartString();
    final out = <TargetWarning>[];
    for (final line in text.split('\n')) {
      final f = line.split('|');
      if (f[0] == 'E' && f.length >= 3) {
        out.add(TargetWarning(f[1], f.sublist(2).join('|')));
      }
    }
    return out;
  }

  /// Step-by-step guide for a recipe id (NativeMeal.id), scaled to [servings].
  CookGuide? cookGuide(int recipeId, int servings) {
    final text = _cookGuide(recipeId, servings).toDartString(); // copy at once
    return CookGuide.parse(text);
  }

  /// One pass of the recipe engine. Call [syncPantry] first.
  ///
  /// [maxMissing] = the most products the user is willing to buy for one
  /// meal (0 = only what they already have). Recipes needing a cooking tool
  /// outside [toolFlags] are never returned.
  List<NativeMeal> suggestOnce({
    required int toolFlags,
    required int avoidFlags,
    required double kcal,
    required double protein,
    required double carbs,
    required double fat,
    int topN = 10,
    int maxMissing = 0,
  }) {
    // The engine returns a pointer to its own buffer; copy the text at once.
    final text = _suggest(toolFlags, avoidFlags, kcal, protein, carbs, fat,
        topN, maxMissing)
        .toDartString();
    final meals = <NativeMeal>[];
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      final m = NativeMeal.fromLine(line);
      if (m != null) meals.add(m);
    }
    return meals;
  }
}

// ---- FFI signatures: C type (left) and matching Dart type (right) ----
typedef _StrToIntC = Int32 Function(Pointer<Utf8>);
typedef _StrToIntD = int Function(Pointer<Utf8>);
typedef _SuggestC = Pointer<Utf8> Function(
    Int32, Int32, Double, Double, Double, Double, Int32, Int32);
typedef _SuggestD = Pointer<Utf8> Function(
    int, int, double, double, double, double, int, int);
typedef _ProfileSaveC = Int32 Function(Pointer<Utf8>, Int32);
typedef _ProfileSaveD = int Function(Pointer<Utf8>, int);
typedef _NoArgStrC = Pointer<Utf8> Function();
typedef _NoArgStrD = Pointer<Utf8> Function();
typedef _StrToStrC = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _StrToStrD = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _CalcC = Pointer<Utf8> Function(
    Int32, Int32, Double, Double, Double, Int32, Int32, Int32, Double, Int32);
typedef _CalcD = Pointer<Utf8> Function(
    int, int, double, double, double, int, int, int, double, int);
typedef _CheckC = Pointer<Utf8> Function(
    Int32, Int32, Double, Double, Double, Double, Double);
typedef _CheckD = Pointer<Utf8> Function(
    int, int, double, double, double, double, double);
typedef _CookC = Pointer<Utf8> Function(Int32, Int32);
typedef _CookD = Pointer<Utf8> Function(int, int);
