import '../native/bleez_native.dart';
import 'gemini_service.dart';
import 'prefs_service.dart';

/// Body details used by the calorie calculator.
class BodyProfile {
  final int sex; // 0 male, 1 female
  final int age;
  final double heightCm;
  final double weightKg;
  final double? bodyFatPct;
  final int activity; // 0 sedentary .. 4 very active
  final int workoutsPerWeek;
  final int goal; // 0 lose, 1 maintain, 2 gain, 3 auto (from target weight)
  final double? targetWeightKg;
  final DateTime? targetDate;

  const BodyProfile({
    required this.sex,
    required this.age,
    required this.heightCm,
    required this.weightKg,
    this.bodyFatPct,
    required this.activity,
    required this.workoutsPerWeek,
    required this.goal,
    this.targetWeightKg,
    this.targetDate,
  });

  int get daysToTarget {
    if (targetDate == null) return 0;
    final d = targetDate!.difference(DateTime.now()).inDays;
    return d < 0 ? 0 : d;
  }

  Map<String, dynamic> toJson() => {
        'sex': sex,
        'age': age,
        'heightCm': heightCm,
        'weightKg': weightKg,
        'bodyFatPct': bodyFatPct,
        'activity': activity,
        'workouts': workoutsPerWeek,
        'goal': goal,
      };

  static BodyProfile? fromJson(Map<String, dynamic>? j) {
    if (j == null) return null;
    try {
      return BodyProfile(
        sex: (j['sex'] as num).toInt(),
        age: (j['age'] as num).toInt(),
        heightCm: (j['heightCm'] as num).toDouble(),
        weightKg: (j['weightKg'] as num).toDouble(),
        bodyFatPct: (j['bodyFatPct'] as num?)?.toDouble(),
        activity: (j['activity'] as num).toInt(),
        workoutsPerWeek: (j['workouts'] as num).toInt(),
        goal: (j['goal'] as num).toInt(),
      );
    } catch (_) {
      return null;
    }
  }

  static const activityNames = [
    'Sedentary',
    'Light',
    'Moderate',
    'Active',
    'Very active'
  ];
  static const goalNames = ['Lose', 'Maintain', 'Gain', 'Auto'];

  /// Plain-text description sent to the AI (only after the user agrees).
  String describeForAi() {
    final b = StringBuffer()
      ..writeln('Sex: ${sex == 0 ? 'male' : 'female'}')
      ..writeln('Age: $age')
      ..writeln('Height: ${heightCm.toStringAsFixed(0)} cm')
      ..writeln('Weight: ${weightKg.toStringAsFixed(1)} kg');
    if (bodyFatPct != null) b.writeln('Body fat: ${bodyFatPct!.toStringAsFixed(0)}%');
    b
      ..writeln('Daily activity: ${activityNames[activity]}')
      ..writeln('Workouts per week: $workoutsPerWeek')
      ..writeln('Goal: ${goalNames[goal]}');
    if (targetWeightKg != null) {
      b.writeln('Target weight: ${targetWeightKg!.toStringAsFixed(1)} kg');
      if (daysToTarget > 0) b.writeln('Days to reach it: $daysToTarget');
    }
    return b.toString();
  }
}

enum TargetSource { engine, ai }

/// Final numbers shown to the user.
class TargetPlan {
  final TargetSource source;
  final double kcal, proteinG, carbsG, fatG;
  final int waterMl;
  final double sleepHours;
  final int? confidence; // C++ confidence (engine plans only)
  final double? bmr, tdee, kgPerWeek, weeks;
  final List<String> notes;

  TargetPlan({
    required this.source,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.waterMl,
    required this.sleepHours,
    this.confidence,
    this.bmr,
    this.tdee,
    this.kgPerWeek,
    this.weeks,
    this.notes = const [],
  });
}

enum CalorieStep {
  /// C++ gave a good answer: use [CalorieOutcome.plan].
  ready,

  /// C++ is not sure (or could not run): ask the user before using the AI.
  askAiPermission,

  /// Fix the input (see [CalorieOutcome.messages]).
  invalidInput,

  /// Unsafe request: show [CalorieOutcome.messages], give no numbers.
  blocked,
}

class CalorieOutcome {
  final CalorieStep step;
  final TargetPlan? plan; // ready, or the rough C++ estimate for askAiPermission
  final NativeTargets? native;
  final List<String> messages; // reasons / warnings in plain words

  CalorieOutcome(this.step, {this.plan, this.native, this.messages = const []});
}

class CalorieService {
  CalorieService._();
  static final CalorieService instance = CalorieService._();

  /// Under-18 details are never sent to the AI.
  static const int _minAiAge = 18;

  /// An AI answer that differs from the C++ estimate by more than this
  /// fraction is rejected.
  static const double _maxAiDeviation = 0.30;

  Future<BodyProfile?> loadProfile() async =>
      BodyProfile.fromJson(await PrefsService.instance.getBodyProfileJson());

  Future<void> saveProfile(BodyProfile p) =>
      PrefsService.instance.saveBodyProfileJson(p.toJson());

  // ---------------------------------------------------------------- step 1
  /// C++ first. Never touches the network.
  CalorieOutcome calculate(BodyProfile p) {
    NativeTargets? n;
    try {
      n = BleezNative.instance.calcTargets(
        sex: p.sex,
        age: p.age,
        heightCm: p.heightCm,
        weightKg: p.weightKg,
        bodyFatPct: p.bodyFatPct ?? 0,
        activity: p.activity,
        workoutsPerWeek: p.workoutsPerWeek,
        goal: p.goal,
        targetWeightKg: p.targetWeightKg ?? 0,
        daysToTarget: p.daysToTarget,
      );
    } catch (e) {
      // Library missing / failed to load: the engine could not answer.
      return CalorieOutcome(
        p.age >= _minAiAge ? CalorieStep.askAiPermission : CalorieStep.invalidInput,
        messages: ['We couldn\'t calculate this on your device.'],
      );
    }
    if (n == null) {
      return CalorieOutcome(CalorieStep.askAiPermission,
          messages: ['We couldn\'t calculate a reliable answer on your device.']);
    }

    final msgs = n.warnings.map((w) => w.text).toList();
    if (n.status == 'INVALID') {
      return CalorieOutcome(CalorieStep.invalidInput, native: n, messages: msgs);
    }
    if (n.status == 'BLOCKED') {
      return CalorieOutcome(CalorieStep.blocked, native: n, messages: msgs);
    }

    final plan = _planFromNative(n, msgs);
    if (n.isGood) {
      return CalorieOutcome(CalorieStep.ready, plan: plan, native: n, messages: msgs);
    }
    // Not a good answer. Offer AI only for adults.
    if (p.age >= _minAiAge) {
      return CalorieOutcome(CalorieStep.askAiPermission,
          plan: plan, native: n, messages: msgs);
    }
    return CalorieOutcome(CalorieStep.ready, plan: plan, native: n, messages: msgs);
  }

  // ---------------------------------------------------------------- step 2
  /// Only call after the user said yes. The answer is checked by the C++
  /// engine; throws [GeminiException] with a readable message if it fails.
  Future<TargetPlan> askAi(BodyProfile p, NativeTargets? rough) async {
    final text = StringBuffer(p.describeForAi());
    if (rough != null && rough.hasNumbers) {
      text.writeln('A rough formula estimated ${rough.kcal.round()} kcal/day '
          '(${rough.proteinG.round()} g protein, ${rough.carbsG.round()} g carbs, '
          '${rough.fatG.round()} g fat) but is not confident. Improve it if you can.');
    }
    final j = await GeminiService().suggestTargetsJson(text.toString());

    double n(String k) => (j[k] as num?)?.toDouble() ?? 0;
    final kcal = n('calories'), pr = n('protein_g'), cb = n('carbs_g'), ft = n('fat_g');

    // 1) the C++ engine checks that the numbers are safe and consistent
    final problems = BleezNative.instance.checkTargets(
      sex: p.sex,
      age: p.age,
      weightKg: p.weightKg,
      kcal: kcal,
      proteinG: pr,
      carbsG: cb,
      fatG: ft,
    );
    if (problems.isNotEmpty) {
      throw GeminiException(
          "The AI's suggestion didn't look safe for your details, so it wasn't used.");
    }
    // 2) and it must stay close to the engine's own estimate
    if (rough != null && rough.hasNumbers && rough.kcal > 0) {
      final dev = (kcal - rough.kcal).abs() / rough.kcal;
      if (dev > _maxAiDeviation) {
        throw GeminiException(
            "The AI's suggestion was too different from the calculated estimate, so it wasn't used.");
      }
    }
    final note = (j['notes'] as String?)?.trim() ?? '';
    return TargetPlan(
      source: TargetSource.ai,
      kcal: kcal.roundToDouble(),
      proteinG: pr.roundToDouble(),
      carbsG: cb.roundToDouble(),
      fatG: ft.roundToDouble(),
      waterMl: n('water_ml') > 0 ? n('water_ml').round() : (rough?.waterMl ?? 2500),
      sleepHours: n('sleep_hours') > 0 ? n('sleep_hours') : (rough?.sleepHours ?? 8),
      notes: [if (note.isNotEmpty) note],
    );
  }

  TargetPlan _planFromNative(NativeTargets n, List<String> notes) => TargetPlan(
        source: TargetSource.engine,
        kcal: n.kcal,
        proteinG: n.proteinG,
        carbsG: n.carbsG,
        fatG: n.fatG,
        waterMl: n.waterMl,
        sleepHours: n.sleepHours,
        confidence: n.confidence,
        bmr: n.bmr,
        tdee: n.tdee,
        kgPerWeek: n.kgPerWeek,
        weeks: n.weeks,
        notes: notes,
      );
}
