import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// A single food/drink entry, logged manually, via text (Gemini), or via photo (Gemini).
class FoodLog {
  final String id;
  final DateTime timestamp;
  final String description;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final String source; // 'manual' | 'gemini_text' | 'gemini_image' | 'preset'

  FoodLog({
    String? id,
    required this.timestamp,
    required this.description,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.source,
  }) : id = id ?? _uuid.v4();

  Map<String, dynamic> toMap() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'description': description,
        'calories': calories,
        'protein': proteinG,
        'carbs': carbsG,
        'fat': fatG,
        'source': source,
      };

  factory FoodLog.fromMap(Map<String, dynamic> m) => FoodLog(
        id: m['id'] as String,
        timestamp: DateTime.parse(m['timestamp'] as String),
        description: m['description'] as String,
        calories: (m['calories'] as num).toDouble(),
        proteinG: (m['protein'] as num).toDouble(),
        carbsG: (m['carbs'] as num).toDouble(),
        fatG: (m['fat'] as num).toDouble(),
        source: m['source'] as String,
      );
}

class WaterLog {
  final String id;
  final DateTime timestamp;
  final int amountMl;

  WaterLog({String? id, required this.timestamp, required this.amountMl})
      : id = id ?? _uuid.v4();

  Map<String, dynamic> toMap() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'amount_ml': amountMl,
      };

  factory WaterLog.fromMap(Map<String, dynamic> m) => WaterLog(
        id: m['id'] as String,
        timestamp: DateTime.parse(m['timestamp'] as String),
        amountMl: m['amount_ml'] as int,
      );
}

class SleepLog {
  final String id;
  final DateTime date; // the "night of" date
  final DateTime bedTime;
  final DateTime wakeTime;
  final int quality; // 1-5

  SleepLog({
    String? id,
    required this.date,
    required this.bedTime,
    required this.wakeTime,
    required this.quality,
  }) : id = id ?? _uuid.v4();

  Duration get duration => wakeTime.difference(bedTime);

  Map<String, dynamic> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'bed_time': bedTime.toIso8601String(),
        'wake_time': wakeTime.toIso8601String(),
        'quality': quality,
      };

  factory SleepLog.fromMap(Map<String, dynamic> m) => SleepLog(
        id: m['id'] as String,
        date: DateTime.parse(m['date'] as String),
        bedTime: DateTime.parse(m['bed_time'] as String),
        wakeTime: DateTime.parse(m['wake_time'] as String),
        quality: m['quality'] as int,
      );
}

/// A supplement the user has defined (name, dose, when, which weekdays).
/// Fully user-editable; nothing about it is hardcoded.
class Supplement {
  final String id;
  final String name;
  final String dose; // free text, e.g. "5g" or "2 caps" (may be empty)
  final String timeLabel; // free text, e.g. "4:30 PM" or "Night" (may be empty)
  final String iconKey; // see supplement_ui.dart
  final Set<int> weekdays; // DateTime.monday..DateTime.sunday (1..7)
  final int sortOrder;

  static const allDays = {1, 2, 3, 4, 5, 6, 7};

  Supplement({
    String? id,
    required this.name,
    this.dose = '',
    this.timeLabel = '',
    this.iconKey = 'pill',
    Set<int>? weekdays,
    this.sortOrder = 0,
  })  : id = id ?? _uuid.v4(),
        weekdays = weekdays == null || weekdays.isEmpty ? allDays : weekdays;

  bool get everyDay => weekdays.length == 7;
  bool isDueOn(DateTime day) => weekdays.contains(day.weekday);

  /// "Creatine · 5g · 4:30 PM"
  String get label => [name, dose, timeLabel]
      .where((p) => p.trim().isNotEmpty)
      .join(' · ');

  Supplement copyWith({
    String? name,
    String? dose,
    String? timeLabel,
    String? iconKey,
    Set<int>? weekdays,
    int? sortOrder,
  }) =>
      Supplement(
        id: id,
        name: name ?? this.name,
        dose: dose ?? this.dose,
        timeLabel: timeLabel ?? this.timeLabel,
        iconKey: iconKey ?? this.iconKey,
        weekdays: weekdays ?? this.weekdays,
        sortOrder: sortOrder ?? this.sortOrder,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'dose': dose,
        'time_label': timeLabel,
        'icon': iconKey,
        'weekdays': (weekdays.toList()..sort()).join(','),
        'sort_order': sortOrder,
      };

  factory Supplement.fromMap(Map<String, dynamic> m) => Supplement(
        id: m['id'] as String,
        name: (m['name'] as String?) ?? '',
        dose: (m['dose'] as String?) ?? '',
        timeLabel: (m['time_label'] as String?) ?? '',
        iconKey: (m['icon'] as String?) ?? 'pill',
        weekdays: ((m['weekdays'] as String?) ?? '')
            .split(',')
            .map(int.tryParse)
            .whereType<int>()
            .where((d) => d >= 1 && d <= 7)
            .toSet(),
        sortOrder: (m['sort_order'] as int?) ?? 0,
      );
}

/// One "taken" checkmark. [type] holds the [Supplement.id] it belongs to
/// (legacy rows use 'creatine' / 'vitamin_d3' / 'magnesium_b6', which are
/// also the ids of the supplements migrated in DB v3).
class SupplementLog {
  final String id;
  final DateTime timestamp;
  final String type;

  SupplementLog({String? id, required this.timestamp, required this.type})
      : id = id ?? _uuid.v4();

  Map<String, dynamic> toMap() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'type': type,
      };

  factory SupplementLog.fromMap(Map<String, dynamic> m) => SupplementLog(
        id: m['id'] as String,
        timestamp: DateTime.parse(m['timestamp'] as String),
        type: m['type'] as String,
      );
}

class WeightLog {
  final String id;
  final DateTime date;
  final double kg;

  WeightLog({String? id, required this.date, required this.kg})
      : id = id ?? _uuid.v4();

  Map<String, dynamic> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'kg': kg,
      };

  factory WeightLog.fromMap(Map<String, dynamic> m) => WeightLog(
        id: m['id'] as String,
        date: DateTime.parse(m['date'] as String),
        kg: (m['kg'] as num).toDouble(),
      );
}

/// Editable daily targets, persisted via SharedPreferences (see prefs_service.dart)
class DailyGoals {
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final int waterMl;
  final double sleepHours;
  final double startWeightKg;
  final double targetWeightKg;
  final DateTime targetDate;

  const DailyGoals({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.waterMl,
    required this.sleepHours,
    required this.startWeightKg,
    required this.targetWeightKg,
    required this.targetDate,
  });

  DailyGoals copyWith({
    double? calories,
    double? proteinG,
    double? carbsG,
    double? fatG,
    int? waterMl,
    double? sleepHours,
    double? startWeightKg,
    double? targetWeightKg,
    DateTime? targetDate,
  }) =>
      DailyGoals(
        calories: calories ?? this.calories,
        proteinG: proteinG ?? this.proteinG,
        carbsG: carbsG ?? this.carbsG,
        fatG: fatG ?? this.fatG,
        waterMl: waterMl ?? this.waterMl,
        sleepHours: sleepHours ?? this.sleepHours,
        startWeightKg: startWeightKg ?? this.startWeightKg,
        targetWeightKg: targetWeightKg ?? this.targetWeightKg,
        targetDate: targetDate ?? this.targetDate,
      );

  /// Starting values for a weight-gain plan (+6kg over 8 weeks).
  /// Every one of these is editable in Settings.
  factory DailyGoals.defaults() => DailyGoals(
        calories: 3150,
        proteinG: 130,
        carbsG: 420,
        fatG: 90,
        waterMl: 3200,
        sleepHours: 8,
        startWeightKg: 55,
        targetWeightKg: 61,
        targetDate: DateTime.now().add(const Duration(days: 56)),
      );

  Map<String, dynamic> toJson() => {
        'calories': calories,
        'protein': proteinG,
        'carbs': carbsG,
        'fat': fatG,
        'water_ml': waterMl,
        'sleep_hours': sleepHours,
        'start_weight': startWeightKg,
        'target_weight': targetWeightKg,
        'target_date': targetDate.toIso8601String(),
      };

  factory DailyGoals.fromJson(Map<String, dynamic> j) => DailyGoals(
        calories: (j['calories'] as num).toDouble(),
        proteinG: (j['protein'] as num).toDouble(),
        carbsG: (j['carbs'] as num).toDouble(),
        fatG: (j['fat'] as num).toDouble(),
        waterMl: j['water_ml'] as int,
        sleepHours: (j['sleep_hours'] as num).toDouble(),
        startWeightKg: (j['start_weight'] as num).toDouble(),
        targetWeightKg: (j['target_weight'] as num).toDouble(),
        targetDate: DateTime.parse(j['target_date'] as String),
      );
}
