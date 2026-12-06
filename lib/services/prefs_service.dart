import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/models.dart';

class PrefsService {
  PrefsService._();
  static final PrefsService instance = PrefsService._();

  static const _goalsKey = 'daily_goals';
  static const _apiKeyKey = 'gemini_api_key';
  static const _notifKey = 'notifications_enabled';
  static const _maxMissingKey = 'suggest_max_missing_items';
  static const _nameKey = 'user_name';
  static const _avoidKey = 'diet_avoid';
  static const _bodyKey = 'body_profile';
  static const _onboardingKey = 'onboarding_done';
  static const _tourKey = 'app_tour_done';

  final _secure = const FlutterSecureStorage();

  Future<DailyGoals> getGoals() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_goalsKey);
    if (raw == null) return DailyGoals.defaults();
    try {
      return DailyGoals.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return DailyGoals.defaults();
    }
  }

  Future<void> saveGoals(DailyGoals goals) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_goalsKey, jsonEncode(goals.toJson()));
  }

  Future<void> saveApiKey(String key) async {
    await _secure.write(key: _apiKeyKey, value: key);
  }

  Future<String?> getApiKey() async {
    return _secure.read(key: _apiKeyKey);
  }

  /// Name shown in the Home / Sleep greetings (empty = no name).
  Future<String> getUserName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_nameKey) ?? '';
  }

  Future<void> saveUserName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_nameKey, name.trim());
  }

  /// How many products the user is OK buying for one suggested meal.
  /// 0 (default) = only meals made from what they already have.
  Future<int> getMaxMissingItems() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getInt(_maxMissingKey) ?? 0).clamp(0, 5);
  }

  Future<void> setMaxMissingItems(int value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_maxMissingKey, value.clamp(0, 5));
  }

  /// Diet / allergy words the C++ engine understands: meat, fish, dairy,
  /// gluten, nuts, egg, vegetarian, vegan. Meals containing them are never
  /// suggested.
  Future<List<String>> getAvoidList() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_avoidKey) ?? <String>[];
  }

  Future<void> setAvoidList(List<String> words) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_avoidKey, words);
  }

  /// Body details for the calorie calculator (stored as JSON, null = never set).
  Future<Map<String, dynamic>?> getBodyProfileJson() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_bodyKey);
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveBodyProfileJson(Map<String, dynamic> json) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_bodyKey, jsonEncode(json));
  }

  Future<void> setNotificationsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_notifKey, enabled);
  }

  Future<bool> getNotificationsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_notifKey) ?? true;
  }

  /// True once the first-launch welcome flow has been completed.
  Future<bool> isOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_onboardingKey) ?? false;
  }

  Future<void> setOnboardingDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onboardingKey, true);
  }

  /// True once the first-launch app tour has been shown (finished or skipped).
  Future<bool> isTourDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_tourKey) ?? false;
  }

  Future<void> setTourDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_tourKey, true);
  }
}