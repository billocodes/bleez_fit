import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../services/db_service.dart';
import '../theme.dart';
import '../widgets/blur_animations.dart';
import '../widgets/supplement_ui.dart';

/// Add, edit and delete the supplements shown on the home screen.
class SupplementsScreen extends StatefulWidget {
  const SupplementsScreen({super.key});

  @override
  State<SupplementsScreen> createState() => _SupplementsScreenState();
}

class _SupplementsScreenState extends State<SupplementsScreen> {
  List<Supplement> _items = [];
  bool _loading = true;

  // Cards stagger in on the first load; items added later appear right away.
  bool _loadedOnce = false;
  bool _stagger = true;
  final Set<String> _seen = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await DbService.instance.allSupplements();
    if (!mounted) return;
    final isFirst = !_loadedOnce;
    setState(() {
      _items = items;
      _loading = false;
      _stagger = isFirst;
      _loadedOnce = true;
    });
  }

  Future<void> _edit([Supplement? existing]) async {
    HapticFeedback.selectionClick();
    final result = await showModalBottomSheet<Supplement>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _SupplementEditor(existing: existing),
    );
    if (result == null) return;
    final order = existing?.sortOrder ?? await DbService.instance.nextSupplementOrder();
    await DbService.instance.upsertSupplement(result.copyWith(sortOrder: order));
    await _load();
  }

  Future<void> _delete(Supplement s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${s.name}?'),
        content: const Text('It will disappear from your daily list. Past check-ins are kept.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await DbService.instance.deleteSupplement(s.id);
    await _load();
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  BlurFadeIn(child: _buildHeaderCard()),
                  const SizedBox(height: 16),
                  if (_items.isEmpty)
                    BlurFadeIn(
                      delay: const Duration(milliseconds: 100),
                      child: _buildEmptyState(),
                    )
                  else
                    for (var i = 0; i < _items.length; i++) _card(i, _items[i]),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: BlurFadeIn(
            delay: const Duration(milliseconds: 250),
            child: _PillButton(
              enabled: true,
              onTap: () => _edit(),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: 22, color: Colors.white),
                  SizedBox(width: 8),
                  Text('Add supplement', style: _pillText),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Material(
            color: AppColors.card,
            shape: CircleBorder(side: BorderSide(color: Colors.black.withOpacity(0.06))),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.maybePop(context),
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Icon(Icons.arrow_back_rounded, size: 22, color: Colors.black87),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Same pastel gradient card as the Home greeting, with live counts.
  Widget _buildHeaderCard() {
    final total = _items.length;
    final weekday = DateTime.now().weekday;
    final today = _items.where((s) => s.weekdays.contains(weekday)).length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFFFAEBFF), Color(0xFFE5EEFF)]),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Supplements',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Your daily stack. These show up on the home screen. Tap one to edit it.',
            style: TextStyle(fontSize: 13.5, height: 1.4, color: Colors.black54),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _StatChip(count: total, label: total == 1 ? 'supplement' : 'supplements'),
              const SizedBox(width: 10),
              _StatChip(count: today, label: 'today'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 24),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: const Column(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: Color(0xFFE5EEFF),
            child: Icon(Icons.medication_outlined, size: 28, color: Colors.black87),
          ),
          SizedBox(height: 14),
          Text(
            'No supplements yet',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.black87),
          ),
          SizedBox(height: 6),
          Text(
            'Add your first one below and it will show up on your home screen.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, height: 1.4, color: Colors.black54),
          ),
        ],
      ),
    );
  }

  Widget _card(int i, Supplement s) {
    final key = 'supp_${s.id}';
    final first = _seen.add(key); // true only the first time this card is built
    final detail = [
      if (s.dose.isNotEmpty) s.dose,
      if (s.timeLabel.isNotEmpty) s.timeLabel,
    ].join(' · ');

    return BlurFadeIn(
      key: ValueKey(key),
      enabled: first,
      delay: _stagger ? Duration(milliseconds: 90 + (i > 8 ? 8 : i) * 70) : Duration.zero,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _edit(s),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.black.withOpacity(0.06)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFFE5EEFF),
                    ),
                    child: Icon(supplementIcon(s.iconKey), color: Colors.black87, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15.5,
                            letterSpacing: -0.2,
                            color: Colors.black87,
                          ),
                        ),
                        if (detail.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.black54, fontSize: 12.5),
                          ),
                        ],
                        const SizedBox(height: 8),
                        // The schedule at a glance instead of a text summary.
                        Row(
                          children: [
                            for (var d = 1; d <= 7; d++) ...[
                              _DayDot(letter: weekdayLetter(d), on: s.weekdays.contains(d)),
                              if (d < 7) const SizedBox(width: 4),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.black38),
                    onPressed: () => _delete(s),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _pillText = TextStyle(
  fontSize: 17,
  fontWeight: FontWeight.w700,
  color: Colors.white,
  fontFeatures: [FontFeature.tabularFigures()],
);

// ===========================================================================
// Small widgets
// ===========================================================================

class _StatChip extends StatelessWidget {
  final int count;
  final String label;
  const _StatChip({required this.count, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.75),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          BlurTextSwitcher(
            text: '$count',
            animateInitial: false,
            maxBlur: 8,
            stagger: const Duration(milliseconds: 50),
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: Colors.black87,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 13, color: Colors.black54)),
        ],
      ),
    );
  }
}

class _DayDot extends StatelessWidget {
  final String letter;
  final bool on;
  const _DayDot({required this.letter, required this.on});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 19,
      height: 19,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? AppColors.primary : Colors.black.withOpacity(0.05),
      ),
      child: Text(
        letter,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          color: on ? Colors.white : Colors.black38,
        ),
      ),
    );
  }
}

class _MiniPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _MiniPill({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.primary.withOpacity(0.10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 200),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppColors.primary,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

class _PillButton extends StatefulWidget {
  final bool enabled;
  final VoidCallback onTap;
  final Widget child;
  const _PillButton({required this.enabled, required this.onTap, required this.child});

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTapCancel: () => setState(() => _down = false),
      onTap: enabled ? widget.onTap : null,
      child: AnimatedScale(
        scale: _down ? 0.97 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          height: 60,
          width: double.infinity,
          decoration: BoxDecoration(
            color: enabled ? AppColors.primary : Colors.black.withOpacity(0.06),
            borderRadius: BorderRadius.circular(30),
            boxShadow: enabled
                ? [
              BoxShadow(
                color: AppColors.primary.withOpacity(0.30),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ]
                : const [],
          ),
          child: Center(
            child: BlurSwitcher(
              duration: const Duration(milliseconds: 350),
              maxBlur: 6,
              slide: 0.5,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Editor sheet
// ===========================================================================

class _SupplementEditor extends StatefulWidget {
  final Supplement? existing;
  const _SupplementEditor({this.existing});

  @override
  State<_SupplementEditor> createState() => _SupplementEditorState();
}

class _SupplementEditorState extends State<_SupplementEditor> {
  late final TextEditingController _name =
  TextEditingController(text: widget.existing?.name ?? '');
  late final TextEditingController _dose =
  TextEditingController(text: widget.existing?.dose ?? '');
  late final TextEditingController _time =
  TextEditingController(text: widget.existing?.timeLabel ?? '');
  late String _icon = widget.existing?.iconKey ?? 'pill';
  late Set<int> _days = {...(widget.existing?.weekdays ?? Supplement.allDays)};

  static const _weekdaysOnly = {1, 2, 3, 4, 5};
  static const _weekendOnly = {6, 7};
  static const _everyDay = {1, 2, 3, 4, 5, 6, 7};

  @override
  void dispose() {
    _name.dispose();
    _dose.dispose();
    _time.dispose();
    super.dispose();
  }

  /// Why Save is disabled, or null when it's fine to save.
  String? get _blocker {
    if (_name.text.trim().isEmpty) return 'Enter a name';
    if (_days.isEmpty) return 'Pick at least one day';
    return null;
  }

  void _save() {
    if (_blocker != null) return;
    HapticFeedback.mediumImpact();
    final base = widget.existing;
    final s = Supplement(
      id: base?.id,
      name: _name.text.trim(),
      dose: _dose.text.trim(),
      timeLabel: _time.text.trim(),
      iconKey: _icon,
      weekdays: _days,
      sortOrder: base?.sortOrder ?? 0,
    );
    Navigator.pop(context, s);
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: Colors.black.withOpacity(0.04),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide.none,
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: AppColors.primary, width: 1.6),
    ),
  );

  Widget _label(String text) => Text(
    text,
    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: Colors.black87),
  );

  void _setDays(Set<int> days) {
    HapticFeedback.selectionClick();
    setState(() => _days = {...days});
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    final blocker = _blocker;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            BlurFadeIn(
              maxBlur: 8,
              child: Text(
                isNew ? 'New supplement' : 'Edit supplement',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: Colors.black87,
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (isNew) ...[
              BlurFadeIn(
                delay: const Duration(milliseconds: 50),
                maxBlur: 8,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in supplementSuggestions)
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _name.text = s.name;
                            _dose.text = s.dose;
                            _icon = s.icon;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppColors.primary.withOpacity(0.10),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(supplementIcon(s.icon), size: 15, color: AppColors.primary),
                              const SizedBox(width: 6),
                              Text(
                                s.name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],
            BlurFadeIn(
              delay: const Duration(milliseconds: 100),
              maxBlur: 8,
              child: Column(
                children: [
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                    decoration: _dec('Name'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(controller: _dose, decoration: _dec('Dose', hint: 'e.g. 5g')),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(controller: _time, decoration: _dec('When', hint: 'e.g. Night')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            BlurFadeIn(
              delay: const Duration(milliseconds: 150),
              maxBlur: 8,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label('Icon'),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final e in supplementIcons.entries)
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _icon = e.key);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _icon == e.key
                                  ? AppColors.primary.withOpacity(0.12)
                                  : Colors.black.withOpacity(0.05),
                              border: Border.all(
                                color: _icon == e.key ? AppColors.primary : Colors.transparent,
                                width: 2,
                              ),
                            ),
                            child: Icon(e.value, size: 21, color: Colors.black87),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            BlurFadeIn(
              delay: const Duration(milliseconds: 200),
              maxBlur: 8,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _label('Days'),
                      const Spacer(),
                      _MiniPill(
                        label: 'Every day',
                        active: setEquals(_days, _everyDay),
                        onTap: () => _setDays(_everyDay),
                      ),
                      const SizedBox(width: 6),
                      _MiniPill(
                        label: 'Weekdays',
                        active: setEquals(_days, _weekdaysOnly),
                        onTap: () => _setDays(_weekdaysOnly),
                      ),
                      const SizedBox(width: 6),
                      _MiniPill(
                        label: 'Weekends',
                        active: setEquals(_days, _weekendOnly),
                        onTap: () => _setDays(_weekendOnly),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (int d = 1; d <= 7; d++)
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _days.contains(d) ? _days.remove(d) : _days.add(d);
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _days.contains(d)
                                  ? AppColors.primary
                                  : Colors.black.withOpacity(0.05),
                            ),
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 180),
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: _days.contains(d) ? Colors.white : Colors.black54,
                              ),
                              child: Text(weekdayLetter(d)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            BlurFadeIn(
              delay: const Duration(milliseconds: 250),
              maxBlur: 8,
              child: _PillButton(
                enabled: blocker == null,
                onTap: _save,
                // The label says why you can't save yet, instead of a red hint.
                child: blocker != null
                    ? Text(
                  blocker,
                  key: ValueKey(blocker),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: Colors.black38,
                  ),
                )
                    : Text(
                  isNew ? 'Add supplement' : 'Save changes',
                  key: const ValueKey('ok'),
                  style: _pillText,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}