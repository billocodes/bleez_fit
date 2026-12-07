import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show getDatabasesPath;
import '../native/bleez_native.dart';
import 'db_service.dart';

/// One selectable item in the fridge/pantry or tools picker.
class PantryItemDef {
  final String name;
  final String emoji;
  const PantryItemDef(this.name, this.emoji);
}

/// Static catalog powering the tap-only fridge setup UI. Kept deliberately
/// broad but not exhaustive — common real-world items, grouped the way
/// people actually think about their fridge/pantry.
class PantryCatalog {
  static const Map<String, List<PantryItemDef>> categories = {
    'Protein': [
      PantryItemDef('Chicken breast', '🍗'),
      PantryItemDef('Ground beef', '🥩'),
      PantryItemDef('Steak', '🥩'),
      PantryItemDef('Salmon', '🐟'),
      PantryItemDef('Shrimp', '🍤'),
      PantryItemDef('Eggs', '🥚'),
      PantryItemDef('Tofu', '🌱'),
      PantryItemDef('Turkey', '🦃'),
      PantryItemDef('Bacon', '🥓'),
      PantryItemDef('Canned tuna', '🥫'),
      PantryItemDef('Beans', '🫘'),
      PantryItemDef('Chickpeas', '🧆'),
      PantryItemDef('Lentils', '🍲'),
      PantryItemDef('Cottage cheese', '🧀'),
      PantryItemDef('Sardines', '🐟'), // added after feedback (AI-assisted)
    ],
    'Grains & Carbs': [
      PantryItemDef('Rice', '🍚'),
      PantryItemDef('Pasta', '🍝'),
      PantryItemDef('Bread', '🍞'),
      PantryItemDef('Potatoes', '🥔'),
      PantryItemDef('Sweet potatoes', '🍠'),
      PantryItemDef('Oats', '🌾'),
      PantryItemDef('Tortillas', '🫓'),
      PantryItemDef('Noodles', '🍜'),
      PantryItemDef('Quinoa', '🌰'),
      PantryItemDef('Corn', '🌽'),
      PantryItemDef('Bulgur', '🌾'), // added after feedback (AI-assisted)
    ],
    'Vegetables': [
      PantryItemDef('Broccoli', '🥦'),
      PantryItemDef('Carrots', '🥕'),
      PantryItemDef('Tomatoes', '🍅'),
      PantryItemDef('Spinach', '🥬'),
      PantryItemDef('Onion', '🧅'),
      PantryItemDef('Garlic', '🧄'),
      PantryItemDef('Bell pepper', '🫑'),
      PantryItemDef('Cucumber', '🥒'),
      PantryItemDef('Mushrooms', '🍄'),
      PantryItemDef('Avocado', '🥑'),
      PantryItemDef('Lettuce', '🥗'),
      PantryItemDef('Chili', '🌶️'),
      // Added after classmate feedback (AI-assisted):
      PantryItemDef('Cabbage', '🥬'),
      PantryItemDef('Zucchini', '🥒'),
      PantryItemDef('Eggplant', '🍆'),
      PantryItemDef('Green peas', '🫛'),
      PantryItemDef('Cauliflower', '🥦'),
      PantryItemDef('Pumpkin', '🎃'),
      PantryItemDef('Beets', '🟣'),
    ],
    'Fruits': [
      PantryItemDef('Banana', '🍌'),
      PantryItemDef('Apple', '🍎'),
      PantryItemDef('Berries', '🫐'),
      PantryItemDef('Orange', '🍊'),
      PantryItemDef('Grapes', '🍇'),
      PantryItemDef('Mango', '🥭'),
      PantryItemDef('Pineapple', '🍍'),
      PantryItemDef('Lemon', '🍋'), // added after feedback (AI-assisted)
      PantryItemDef('Dates', '🌴'),
    ],
    'Dairy & Eggs': [
      PantryItemDef('Milk', '🥛'),
      PantryItemDef('Greek yogurt', '🍦'),
      PantryItemDef('Cheese', '🧀'),
      PantryItemDef('Butter', '🧈'),
      PantryItemDef('Cream', '🍶'),
      PantryItemDef('Cream cheese', '🥯'),
      PantryItemDef('Parmesan', '🧀'),
      PantryItemDef('Mozzarella', '🧀'), // added after feedback (AI-assisted)
    ],
    'Fats, Sauces & Extras': [
      PantryItemDef('Olive oil', '🫒'),
      PantryItemDef('Peanut butter', '🥜'),
      PantryItemDef('Honey', '🍯'),
      PantryItemDef('Soy sauce', '🥫'),
      PantryItemDef('Hot sauce', '🌶️'),
      PantryItemDef('Salsa', '🍅'),
      PantryItemDef('Salad dressing', '🥗'),
      PantryItemDef('Nuts', '🥜'),
      PantryItemDef('Protein powder', '🥤'),
      PantryItemDef('Tomato paste', '🥫'),
    ],
  };

  static const List<PantryItemDef> equipmentOptions = [
    PantryItemDef('Stove', '🔥'),
    PantryItemDef('Oven', '🔲'),
    PantryItemDef('Microwave', '📦'),
    PantryItemDef('Air fryer', '🍳'),
    PantryItemDef('Blender', '🌀'),
    PantryItemDef('Grill', '♨️'),
    PantryItemDef('Rice cooker / Instant Pot', '⏲️'),
    PantryItemDef('No cooking — just assembling', '❄️'),
  ];
}

/// The user's saved selections.
class PantryProfile {
  final List<String> items;
  final List<String> equipment;
  final DateTime? updatedAt;

  PantryProfile({
    required this.items,
    required this.equipment,
    this.updatedAt,
  });

  bool get isEmpty => items.isEmpty;

  static PantryProfile empty() =>
      PantryProfile(items: [], equipment: [], updatedAt: null);
}

/// Persists fridge contents + available cooking tools using the app's
/// existing generic key/value table — no schema migration needed.
class PantryService {
  PantryService._();
  static final PantryService instance = PantryService._();

  static const _itemsKey = 'pantry_items';
  static const _equipmentKey = 'pantry_equipment';
  static const _updatedAtKey = 'pantry_updated_at';

  final DbService _db = DbService.instance;

  Future<PantryProfile> load() async {
    final itemsRaw = await _db.getKv(_itemsKey);
    final equipmentRaw = await _db.getKv(_equipmentKey);
    final updatedRaw = await _db.getKv(_updatedAtKey);

    return PantryProfile(
      items: itemsRaw == null
          ? []
          : (jsonDecode(itemsRaw) as List).cast<String>(),
      equipment: equipmentRaw == null
          ? []
          : (jsonDecode(equipmentRaw) as List).cast<String>(),
      updatedAt: updatedRaw == null ? null : DateTime.tryParse(updatedRaw),
    );
  }

  Future<void> save({
    required List<String> items,
    required List<String> equipment,
  }) async {
    await _db.setKv(_itemsKey, jsonEncode(items));
    await _db.setKv(_equipmentKey, jsonEncode(equipment));
    await _db.setKv(_updatedAtKey, DateTime.now().toIso8601String());
    // Also store the tool flags in the C++ profile file (kitchen.cpp).
    try {
      final native = BleezNative.instance;
      native.saveProfile(await profilePath(), native.toolsFromNames(equipment));
    } catch (_) {/* engine unavailable: DB copy above is still saved */}
  }

  /// Where the C++ engine keeps its kitchen profile file.
  Future<String> profilePath() async =>
      p.join(await getDatabasesPath(), 'bleez_profile.txt');

  /// Tool flags saved by the C++ profile, or -1 = kitchen not set up yet.
  Future<int> loadToolFlags() async {
    try {
      return BleezNative.instance.loadProfile(await profilePath());
    } catch (_) {
      return -1;
    }
  }

  Future<void> clear() async {
    await _db.deleteKv(_itemsKey);
    await _db.deleteKv(_equipmentKey);
    await _db.deleteKv(_updatedAtKey);
    // Remove the C++ profile too, so the next load reports "first launch".
    try {
      final f = File(await profilePath());
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}