import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/models.dart';

class DbService {
  DbService._();
  static final DbService instance = DbService._();

  Database? _db;

  Future<Database> get db async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final path = join(await getDatabasesPath(), 'gaintrack.db');
    return openDatabase(
      path,
      version: 3, // v2: app_kv table, v3: user-defined supplements
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE food_logs (
            id TEXT PRIMARY KEY,
            timestamp TEXT,
            description TEXT,
            calories REAL,
            protein REAL,
            carbs REAL,
            fat REAL,
            source TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE water_logs (
            id TEXT PRIMARY KEY,
            timestamp TEXT,
            amount_ml INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE sleep_logs (
            id TEXT PRIMARY KEY,
            date TEXT,
            bed_time TEXT,
            wake_time TEXT,
            quality INTEGER
          )
        ''');
        await db.execute('''
          CREATE TABLE supplement_logs (
            id TEXT PRIMARY KEY,
            timestamp TEXT,
            type TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE weight_logs (
            id TEXT PRIMARY KEY,
            date TEXT,
            kg REAL
          )
        ''');
        await _createKvTable(db);
        await _createSupplementsTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createKvTable(db);
        }
        if (oldVersion < 3) {
          await _createSupplementsTable(db);
          // Existing users had three fixed supplements; carry them over as
          // normal, deletable entries (same ids, so history stays linked).
          for (final s in _legacySupplements()) {
            await db.insert('supplements', s.toMap(),
                conflictAlgorithm: ConflictAlgorithm.ignore);
          }
        }
      },
    );
  }

  Future<void> _createSupplementsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS supplements (
        id TEXT PRIMARY KEY,
        name TEXT,
        dose TEXT,
        time_label TEXT,
        icon TEXT,
        weekdays TEXT,
        sort_order INTEGER
      )
    ''');
  }

  List<Supplement> _legacySupplements() => [
        Supplement(
            id: 'creatine',
            name: 'Creatine',
            dose: '5g',
            timeLabel: '4:30 PM',
            iconKey: 'bolt',
            sortOrder: 0),
        Supplement(
            id: 'vitamin_d3',
            name: 'Vitamin D3',
            dose: 'high dose',
            iconKey: 'sun',
            weekdays: {DateTime.tuesday},
            sortOrder: 1),
        Supplement(
            id: 'magnesium_b6',
            name: 'Magnesium + B6',
            timeLabel: 'Night',
            iconKey: 'moon',
            sortOrder: 2),
      ];

  Future<void> _createKvTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS app_kv (
        k TEXT PRIMARY KEY,
        v TEXT
      )
    ''');
  }

  // ---------- Key/value (small app state, e.g. "currently sleeping") ----------
  Future<void> setKv(String key, String value) async {
    final d = await db;
    await d.insert('app_kv', {'k': key, 'v': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<String?> getKv(String key) async {
    final d = await db;
    final rows = await d.query('app_kv', where: 'k = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['v'] as String?;
  }

  Future<void> deleteKv(String key) async {
    final d = await db;
    await d.delete('app_kv', where: 'k = ?', whereArgs: [key]);
  }

  // ---------- Food ----------
  Future<void> insertFood(FoodLog f) async {
    final d = await db;
    await d.insert('food_logs', f.toMap());
  }

  Future<void> deleteFood(String id) async {
    final d = await db;
    await d.delete('food_logs', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<FoodLog>> foodForDay(DateTime day) async {
    final d = await db;
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final rows = await d.query('food_logs',
        where: 'timestamp >= ? AND timestamp < ?',
        whereArgs: [start.toIso8601String(), end.toIso8601String()],
        orderBy: 'timestamp DESC');
    return rows.map(FoodLog.fromMap).toList();
  }

  Future<List<FoodLog>> foodSince(DateTime since) async {
    final d = await db;
    final rows = await d.query('food_logs',
        where: 'timestamp >= ?',
        whereArgs: [since.toIso8601String()],
        orderBy: 'timestamp ASC');
    return rows.map(FoodLog.fromMap).toList();
  }

  /// Sum of calories/protein/carbs/fat logged on [day]. Used to compute how
  /// much of the calorie ring is left to close.
  Future<Map<String, double>> totalsForDay(DateTime day) async {
    final d = await db;
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final rows = await d.rawQuery('''
      SELECT
        COALESCE(SUM(calories), 0) as totalCalories,
        COALESCE(SUM(protein), 0) as totalProtein,
        COALESCE(SUM(carbs), 0) as totalCarbs,
        COALESCE(SUM(fat), 0) as totalFat
      FROM food_logs
      WHERE timestamp >= ? AND timestamp < ?
    ''', [start.toIso8601String(), end.toIso8601String()]);
    final r = rows.first;
    return {
      'calories': (r['totalCalories'] as num?)?.toDouble() ?? 0,
      'protein': (r['totalProtein'] as num?)?.toDouble() ?? 0,
      'carbs': (r['totalCarbs'] as num?)?.toDouble() ?? 0,
      'fat': (r['totalFat'] as num?)?.toDouble() ?? 0,
    };
  }

  /// Aggregated per-food history: average macros, how many times it's been
  /// logged, and when it was last eaten. Grouped case/whitespace-insensitively
  /// so "Chicken rice" and "chicken rice " count as the same food. This is
  /// the candidate pool the suggestion engine scores against your remaining
  /// macros.
  Future<List<FoodProfile>> foodHistoryProfiles({int lookbackDays = 90}) async {
    final d = await db;
    final since = DateTime.now().subtract(Duration(days: lookbackDays));
    final rows = await d.rawQuery('''
      SELECT
        description,
        AVG(calories) as avgCalories,
        AVG(protein) as avgProtein,
        AVG(carbs) as avgCarbs,
        AVG(fat) as avgFat,
        COUNT(*) as timesLogged,
        MAX(timestamp) as lastEaten
      FROM food_logs
      WHERE timestamp >= ? AND TRIM(description) != ''
      GROUP BY LOWER(TRIM(description))
      ORDER BY timesLogged DESC
    ''', [since.toIso8601String()]);

    return rows.map((r) {
      return FoodProfile(
        description: (r['description'] as String?)?.trim() ?? 'Unknown food',
        avgCalories: (r['avgCalories'] as num?)?.toDouble() ?? 0,
        avgProtein: (r['avgProtein'] as num?)?.toDouble() ?? 0,
        avgCarbs: (r['avgCarbs'] as num?)?.toDouble() ?? 0,
        avgFat: (r['avgFat'] as num?)?.toDouble() ?? 0,
        timesLogged: (r['timesLogged'] as num?)?.toInt() ?? 0,
        lastEaten: DateTime.tryParse(r['lastEaten'] as String? ?? '') ??
            DateTime.now().subtract(const Duration(days: 9999)),
      );
    }).toList();
  }

  // ---------- Water ----------
  Future<void> insertWater(WaterLog w) async {
    final d = await db;
    await d.insert('water_logs', w.toMap());
  }

  Future<List<WaterLog>> waterForDay(DateTime day) async {
    final d = await db;
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final rows = await d.query('water_logs',
        where: 'timestamp >= ? AND timestamp < ?',
        whereArgs: [start.toIso8601String(), end.toIso8601String()],
        orderBy: 'timestamp DESC');
    return rows.map(WaterLog.fromMap).toList();
  }

  Future<List<WaterLog>> waterSince(DateTime since) async {
    final d = await db;
    final rows = await d.query('water_logs',
        where: 'timestamp >= ?',
        whereArgs: [since.toIso8601String()],
        orderBy: 'timestamp ASC');
    return rows.map(WaterLog.fromMap).toList();
  }

  // ---------- Sleep ----------
  Future<void> insertSleep(SleepLog s) async {
    final d = await db;
    await d.insert('sleep_logs', s.toMap());
  }

  Future<List<SleepLog>> sleepSince(DateTime since) async {
    final d = await db;
    final rows = await d.query('sleep_logs',
        where: 'date >= ?',
        whereArgs: [since.toIso8601String()],
        orderBy: 'date ASC');
    return rows.map(SleepLog.fromMap).toList();
  }

  Future<void> deleteSleep(String id) async {
    final d = await db;
    await d.delete('sleep_logs', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateSleep(SleepLog s) async {
    final d = await db;
    await d.update('sleep_logs', s.toMap(), where: 'id = ?', whereArgs: [s.id]);
  }

  Future<SleepLog?> sleepForDate(DateTime date) async {
    final d = await db;
    final start = DateTime(date.year, date.month, date.day);
    final end = start.add(const Duration(days: 1));
    final rows = await d.query('sleep_logs',
        where: 'date >= ? AND date < ?',
        whereArgs: [start.toIso8601String(), end.toIso8601String()],
        limit: 1);
    if (rows.isEmpty) return null;
    return SleepLog.fromMap(rows.first);
  }

  // ---------- Supplements ----------
  Future<List<Supplement>> allSupplements() async {
    final d = await db;
    final rows = await d.query('supplements', orderBy: 'sort_order ASC, name ASC');
    return rows.map(Supplement.fromMap).toList();
  }

  Future<void> upsertSupplement(Supplement s) async {
    final d = await db;
    await d.insert('supplements', s.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Removes the supplement definition. Past "taken" logs are kept.
  Future<void> deleteSupplement(String id) async {
    final d = await db;
    await d.delete('supplements', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> nextSupplementOrder() async {
    final d = await db;
    final r = await d.rawQuery('SELECT COALESCE(MAX(sort_order), -1) + 1 AS n FROM supplements');
    return (r.first['n'] as num?)?.toInt() ?? 0;
  }

  Future<void> insertSupplementLog(SupplementLog s) async {
    final d = await db;
    await d.insert('supplement_logs', s.toMap());
  }

  /// Un-checks a supplement for [day] (for accidental taps).
  Future<void> deleteSupplementLogsForDay(String supplementId, DateTime day) async {
    final d = await db;
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    await d.delete('supplement_logs',
        where: 'type = ? AND timestamp >= ? AND timestamp < ?',
        whereArgs: [supplementId, start.toIso8601String(), end.toIso8601String()]);
  }

  Future<List<SupplementLog>> supplementsForDay(DateTime day) async {
    final d = await db;
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    final rows = await d.query('supplement_logs',
        where: 'timestamp >= ? AND timestamp < ?',
        whereArgs: [start.toIso8601String(), end.toIso8601String()]);
    return rows.map(SupplementLog.fromMap).toList();
  }

  // ---------- Weight ----------
  Future<void> insertWeight(WeightLog w) async {
    final d = await db;
    await d.insert('weight_logs', w.toMap());
  }

  Future<List<WeightLog>> allWeights() async {
    final d = await db;
    final rows = await d.query('weight_logs', orderBy: 'date ASC');
    return rows.map(WeightLog.fromMap).toList();
  }
}

/// Aggregated history for one distinct food description. Not stored in the
/// DB directly — built on the fly by [DbService.foodHistoryProfiles].
class FoodProfile {
  final String description;
  final double avgCalories;
  final double avgProtein;
  final double avgCarbs;
  final double avgFat;
  final int timesLogged;
  final DateTime lastEaten;

  FoodProfile({
    required this.description,
    required this.avgCalories,
    required this.avgProtein,
    required this.avgCarbs,
    required this.avgFat,
    required this.timesLogged,
    required this.lastEaten,
  });
}