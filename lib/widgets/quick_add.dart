import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/db_service.dart';
import '../theme.dart';

/// A one-tap food entry the user defines. [build] creates a fresh FoodLog
/// (new timestamp) every time it's used.
class QuickPreset {
  final String label;
  final double calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  const QuickPreset({
    required this.label,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  FoodLog build() => FoodLog(
        timestamp: DateTime.now(),
        description: label,
        calories: calories,
        proteinG: proteinG,
        carbsG: carbsG,
        fatG: fatG,
        source: 'preset',
      );

  Map<String, dynamic> toJson() => {
        'label': label,
        'calories': calories,
        'protein': proteinG,
        'carbs': carbsG,
        'fat': fatG,
      };

  factory QuickPreset.fromJson(Map<String, dynamic> j) => QuickPreset(
        label: (j['label'] as String?) ?? 'Food',
        calories: (j['calories'] as num?)?.toDouble() ?? 0,
        proteinG: (j['protein'] as num?)?.toDouble() ?? 0,
        carbsG: (j['carbs'] as num?)?.toDouble() ?? 0,
        fatG: (j['fat'] as num?)?.toDouble() ?? 0,
      );
}

/// Presets used until the user changes anything.
const _defaultPresets = [
  QuickPreset(label: 'Protein shake', calories: 786, proteinG: 33, carbsG: 136, fatG: 11),
  QuickPreset(label: 'Banana', calories: 105, proteinG: 1, carbsG: 27, fatG: 0),
  QuickPreset(label: 'Glass of whole milk', calories: 150, proteinG: 8, carbsG: 12, fatG: 8),
];

const _kvKey = 'quick_presets';

Future<List<QuickPreset>> loadQuickPresets() async {
  final raw = await DbService.instance.getKv(_kvKey);
  if (raw == null) return [..._defaultPresets];
  try {
    return (jsonDecode(raw) as List)
        .map((e) => QuickPreset.fromJson(e as Map<String, dynamic>))
        .toList();
  } catch (_) {
    return [..._defaultPresets];
  }
}

Future<void> _saveQuickPresets(List<QuickPreset> list) => DbService.instance
    .setKv(_kvKey, jsonEncode(list.map((p) => p.toJson()).toList()));

/// Shows the preset sheet; returns the chosen preset or null if dismissed.
/// The sheet also lets the user add, edit (long-press) and delete presets.
Future<QuickPreset?> showQuickAddSheet(BuildContext context) {
  return showModalBottomSheet<QuickPreset>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _QuickAddSheet(),
  );
}

class _QuickAddSheet extends StatefulWidget {
  const _QuickAddSheet();

  @override
  State<_QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends State<_QuickAddSheet> {
  List<QuickPreset>? _presets;

  static const _colors = [AppColors.good, AppColors.protein, AppColors.water, AppColors.carbs, AppColors.fat];

  @override
  void initState() {
    super.initState();
    loadQuickPresets().then((l) {
      if (mounted) setState(() => _presets = l);
    });
  }

  Future<void> _editPreset({int? index}) async {
    final existing = index == null ? null : _presets![index];
    final result = await showDialog<QuickPreset>(
      context: context,
      builder: (_) => _PresetDialog(existing: existing),
    );
    if (result == null) return;
    final list = [..._presets!];
    if (index == null) {
      list.add(result);
    } else {
      list[index] = result;
    }
    await _saveQuickPresets(list);
    setState(() => _presets = list);
  }

  Future<void> _delete(int index) async {
    final list = [..._presets!]..removeAt(index);
    await _saveQuickPresets(list);
    setState(() => _presets = list);
  }

  @override
  Widget build(BuildContext context) {
    final presets = _presets;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: presets == null
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text('Quick add', style: Theme.of(context).textTheme.titleLarge),
                    ),
                    for (int i = 0; i < presets.length; i++)
                      ListTile(
                        leading: CircleAvatar(
                          backgroundColor: _colors[i % _colors.length].withValues(alpha: 0.2),
                          child: Icon(Icons.restaurant_rounded, color: Colors.black87, size: 20),
                        ),
                        title: Text(presets[i].label),
                        subtitle: Text('${presets[i].calories.round()} kcal · '
                            '${presets[i].proteinG.round()}g protein'),
                        trailing: PopupMenuButton<String>(
                          icon: const Icon(Icons.more_vert_rounded),
                          onSelected: (v) => v == 'edit' ? _editPreset(index: i) : _delete(i),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('Edit')),
                            PopupMenuItem(value: 'delete', child: Text('Delete')),
                          ],
                        ),
                        onTap: () => Navigator.of(context).pop(presets[i]),
                      ),
                    if (presets.isEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: Text('No presets yet. Add the foods you eat all the time.',
                            style: TextStyle(color: Colors.black54)),
                      ),
                    ListTile(
                      leading: const CircleAvatar(
                          backgroundColor: Color(0x14000000),
                          child: Icon(Icons.add_rounded, color: Colors.black87)),
                      title: const Text('New preset'),
                      onTap: () => _editPreset(),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _PresetDialog extends StatefulWidget {
  final QuickPreset? existing;
  const _PresetDialog({this.existing});

  @override
  State<_PresetDialog> createState() => _PresetDialogState();
}

class _PresetDialogState extends State<_PresetDialog> {
  late final _name = TextEditingController(text: widget.existing?.label ?? '');
  late final _cal = TextEditingController(text: _fmt(widget.existing?.calories));
  late final _pro = TextEditingController(text: _fmt(widget.existing?.proteinG));
  late final _carb = TextEditingController(text: _fmt(widget.existing?.carbsG));
  late final _fat = TextEditingController(text: _fmt(widget.existing?.fatG));

  static String _fmt(double? v) => v == null ? '' : v.round().toString();

  @override
  void dispose() {
    for (final c in [_name, _cal, _pro, _carb, _fat]) {
      c.dispose();
    }
    super.dispose();
  }

  double _n(TextEditingController c) => double.tryParse(c.text.replaceAll(',', '.')) ?? 0;

  Widget _field(String label, TextEditingController c, {bool text = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: TextField(
          controller: c,
          onChanged: (_) => setState(() {}),
          keyboardType: text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
          textCapitalization: text ? TextCapitalization.sentences : TextCapitalization.none,
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'New preset' : 'Edit preset'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _field('Name', _name, text: true),
            _field('Calories (kcal)', _cal),
            _field('Protein (g)', _pro),
            _field('Carbs (g)', _carb),
            _field('Fat (g)', _fat),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.pop(
                    context,
                    QuickPreset(
                      label: _name.text.trim(),
                      calories: _n(_cal),
                      proteinG: _n(_pro),
                      carbsG: _n(_carb),
                      fatG: _n(_fat),
                    ),
                  ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
