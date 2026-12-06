import 'package:flutter/material.dart';

/// Icons a supplement can use. Keys are what's stored in the DB.
const Map<String, IconData> supplementIcons = {
  'pill': Icons.medication_rounded,
  'bolt': Icons.bolt_rounded,
  'sun': Icons.wb_sunny_rounded,
  'moon': Icons.nightlight_round,
  'leaf': Icons.eco_rounded,
  'heart': Icons.favorite_rounded,
  'drop': Icons.water_drop_rounded,
  'coffee': Icons.coffee_rounded,
};

IconData supplementIcon(String key) =>
    supplementIcons[key] ?? Icons.medication_rounded;

/// One-tap starting points when adding a supplement.
const List<({String name, String dose, String icon})> supplementSuggestions = [
  (name: 'Creatine', dose: '5g', icon: 'bolt'),
  (name: 'Vitamin D3', dose: '', icon: 'sun'),
  (name: 'Magnesium', dose: '', icon: 'moon'),
  (name: 'Omega-3', dose: '', icon: 'drop'),
  (name: 'Zinc', dose: '', icon: 'pill'),
  (name: 'Multivitamin', dose: '', icon: 'leaf'),
];

const _dayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String weekdaysSummary(Set<int> days) {
  if (days.length == 7) return 'Every day';
  if (days.length == 5 && !days.contains(6) && !days.contains(7)) return 'Weekdays';
  if (days.length == 2 && days.contains(6) && days.contains(7)) return 'Weekends';
  final sorted = days.toList()..sort();
  return sorted.map((d) => _dayNames[d - 1]).join(', ');
}

String weekdayLetter(int weekday) => _dayLetters[weekday - 1];
