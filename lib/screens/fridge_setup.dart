import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/pantry_service.dart';
import '../theme.dart';
import '../widgets/blur_animations.dart';

/// Lets the user tell the app what's in their fridge/pantry and what they
/// can cook with — entirely by tapping tiles, no keyboard involved.
///
/// Pops with `true` if the user saved a selection, `false`/null if they
/// backed out without saving.
class FridgeSetupPage extends StatefulWidget {
  final PantryProfile? existing;

  const FridgeSetupPage({super.key, this.existing});

  @override
  State<FridgeSetupPage> createState() => _FridgeSetupPageState();
}

/// Tiny view-model so ingredients and tools can share one grid.
class _Opt {
  final String emoji;
  final String name;
  const _Opt(this.emoji, this.name);
}

class _FridgeSetupPageState extends State<FridgeSetupPage>
    with SingleTickerProviderStateMixin {
  late final Set<String> _selectedItems;
  late final Set<String> _selectedEquipment;

  static const _categoryTabs = [
    'Protein',
    'Grains & Carbs',
    'Vegetables',
    'Fruits',
    'Dairy & Eggs',
    'Fats, Sauces & Extras',
  ];
  static const _tabs = [..._categoryTabs, 'Tools'];

  late final TabController _tab;
  final List<GlobalKey> _pillKeys = List.generate(_tabs.length, (_) => GlobalKey());
  int _lastTab = 0;

  /// Tiles that have already played their entrance. The grids build tiles
  /// lazily, so without this a tile would replay the animation every time it
  /// scrolls back into view.
  final Set<String> _seenTiles = {};

  @override
  void initState() {
    super.initState();
    _selectedItems = {...?widget.existing?.items};
    _selectedEquipment = {...?widget.existing?.equipment};
    _tab = TabController(length: _tabs.length, vsync: this)..addListener(_onTab);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  void _onTab() {
    if (_tab.index == _lastTab) return;
    _lastTab = _tab.index;
    setState(() {});
    final ctx = _pillKeys[_tab.index].currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.5,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _saveAndClose() async {
    HapticFeedback.mediumImpact();
    await PantryService.instance.save(
      items: _selectedItems.toList(),
      equipment: _selectedEquipment.toList(),
    );
    if (mounted) Navigator.pop(context, true);
  }

  int _countIn(String tab) {
    if (tab == 'Tools') return _selectedEquipment.length;
    final defs = PantryCatalog.categories[tab]!;
    return defs.where((d) => _selectedItems.contains(d.name)).length;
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: BlurFadeIn(child: _buildHeaderCard()),
            ),
            const SizedBox(height: 14),
            BlurFadeIn(
              delay: const Duration(milliseconds: 90),
              child: _buildPills(),
            ),
            Expanded(
              child: TabBarView(
                controller: _tab,
                children: _tabs.map((tab) {
                  if (tab == 'Tools') {
                    return _gridTab(
                      tabKey: 'Tools',
                      title: 'Your tools',
                      note: "Keeps suggestions realistic, so no oven recipes if you don't have one.",
                      options: PantryCatalog.equipmentOptions
                          .map((d) => _Opt(d.emoji, d.name))
                          .toList(),
                      selection: _selectedEquipment,
                    );
                  }
                  return _gridTab(
                    tabKey: tab,
                    title: tab,
                    options: PantryCatalog.categories[tab]!
                        .map((d) => _Opt(d.emoji, d.name))
                        .toList(),
                    selection: _selectedItems,
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Material(
            color: AppColors.card,
            shape: CircleBorder(side: BorderSide(color: Colors.black.withOpacity(0.06))),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.pop(context, false),
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Icon(Icons.arrow_back_rounded, size: 22, color: Colors.black87),
              ),
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'Skip for now',
              style: TextStyle(color: Colors.black54, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  /// Same pastel gradient card as the Home greeting, with live counts.
  Widget _buildHeaderCard() {
    final items = _selectedItems.length;
    final tools = _selectedEquipment.length;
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
            "What's in your kitchen?",
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              color: Colors.black87,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tap what you have and we will suggest meals you can actually cook.',
            style: TextStyle(fontSize: 13.5, height: 1.4, color: Colors.black54),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _StatChip(count: items, label: items == 1 ? 'item' : 'items'),
              const SizedBox(width: 10),
              _StatChip(count: tools, label: tools == 1 ? 'tool' : 'tools'),
            ],
          ),
        ],
      ),
    );
  }

  /// Category pills with a live count badge. Replaces the scrolling TabBar.
  Widget _buildPills() {
    return SizedBox(
      height: 44,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (var i = 0; i < _tabs.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: KeyedSubtree(
                  key: _pillKeys[i],
                  child: _CategoryPill(
                    label: _tabs[i],
                    count: _countIn(_tabs[i]),
                    selected: _tab.index == i,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _tab.animateTo(i);
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- grids

  /// Blur + fade + slide entrance, staggered row by row. Plays once per tile.
  Widget _animatedTile({
    required String tabKey,
    required int index,
    required int baseMs,
    required Widget child,
  }) {
    final key = '$tabKey/$index';
    final first = _seenTiles.add(key); // true only the first time
    final row = index ~/ 3;
    final col = index % 3;
    final ms = baseMs + math.min(row * 70 + col * 30, 560);
    return BlurFadeIn(
      key: ValueKey(key),
      enabled: first,
      delay: Duration(milliseconds: ms.toInt()),
      maxBlur: 10,
      slide: 0.2,
      child: child,
    );
  }

  Widget _gridTab({
    required String tabKey,
    required String title,
    String? note,
    required List<_Opt> options,
    required Set<String> selection,
  }) {
    final names = options.map((o) => o.name).toList();
    final count = names.where(selection.contains).length;
    final allOn = count == names.length;

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              BlurTextSwitcher(
                                text: '$count',
                                animateInitial: false,
                                maxBlur: 5,
                                stagger: const Duration(milliseconds: 35),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.black54,
                                ),
                              ),
                              Text(
                                ' of ${names.length} selected',
                                style: const TextStyle(fontSize: 13, color: Colors.black45),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    _ActionPill(
                      label: allOn ? 'Clear' : 'Select all',
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (allOn) {
                            selection.removeAll(names);
                          } else {
                            selection.addAll(names);
                          }
                        });
                      },
                    ),
                  ],
                ),
                if (note != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    note,
                    style: const TextStyle(fontSize: 13, height: 1.4, color: Colors.black45),
                  ),
                ],
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.9,
            ),
            delegate: SliverChildBuilderDelegate(
                  (context, i) {
                final o = options[i];
                final selected = selection.contains(o.name);
                return _animatedTile(
                  tabKey: tabKey,
                  index: i,
                  baseMs: 120,
                  child: _IngredientTile(
                    emoji: o.emoji,
                    label: o.name,
                    selected: selected,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        selected ? selection.remove(o.name) : selection.add(o.name);
                      });
                    },
                  ),
                );
              },
              childCount: options.length,
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- save

  Widget _buildBottomBar() {
    final itemCount = _selectedItems.length;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: BlurFadeIn(
          delay: const Duration(milliseconds: 300),
          child: _SavePill(
            enabled: itemCount > 0,
            onTap: _saveAndClose,
            child: itemCount > 0
                ? Row(
              key: const ValueKey('on'),
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_rounded, size: 22, color: Colors.white),
                const SizedBox(width: 8),
                const Text('Save ', style: _saveStyle),
                BlurTextSwitcher(
                  text: '$itemCount',
                  animateInitial: false,
                  maxBlur: 6,
                  stagger: const Duration(milliseconds: 40),
                  style: _saveStyle,
                ),
                Text(' item${itemCount == 1 ? '' : 's'}', style: _saveStyle),
              ],
            )
                : const Text(
              'Pick at least one item',
              key: ValueKey('off'),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: Colors.black38,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _saveStyle = TextStyle(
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

class _CategoryPill extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: selected ? AppColors.primary : AppColors.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected ? AppColors.primary : Colors.black.withOpacity(0.06),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : Colors.black54,
              ),
              child: Text(label),
            ),
            if (count > 0) ...[
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 20),
                height: 20,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : AppColors.primary.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: BlurTextSwitcher(
                  text: '$count',
                  animateInitial: false,
                  maxBlur: 4,
                  stagger: const Duration(milliseconds: 30),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _ActionPill({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: AppColors.primary.withOpacity(0.10),
          borderRadius: BorderRadius.circular(18),
        ),
        child: BlurSwitcher(
          duration: const Duration(milliseconds: 300),
          maxBlur: 5,
          slide: 0.5,
          child: Text(
            label,
            key: ValueKey(label),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _SavePill extends StatefulWidget {
  final bool enabled;
  final VoidCallback onTap;
  final Widget child;
  const _SavePill({required this.enabled, required this.onTap, required this.child});

  @override
  State<_SavePill> createState() => _SavePillState();
}

class _SavePillState extends State<_SavePill> {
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

/// A single tappable ingredient/tool tile: emoji in a soft circle, clear
/// selected state, press-in feedback.
class _IngredientTile extends StatefulWidget {
  final String emoji;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _IngredientTile({
    required this.emoji,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_IngredientTile> createState() => _IngredientTileState();
}

class _IngredientTileState extends State<_IngredientTile> {
  bool _pressed = false;

  void _setPressed(bool v) => setState(() => _pressed = v);

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return GestureDetector(
      onTapDown: (_) => _setPressed(true),
      onTapCancel: () => _setPressed(false),
      onTapUp: (_) => _setPressed(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 90),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: selected ? AppColors.primary.withOpacity(0.10) : AppColors.card,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: selected ? AppColors.primary : Colors.black.withOpacity(0.06),
              width: selected ? 2 : 1,
            ),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? Colors.white : const Color(0xFFE5EEFF),
                      ),
                      child: AnimatedScale(
                        scale: selected ? 1.15 : 1.0,
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutBack,
                        child: Text(widget.emoji, style: const TextStyle(fontSize: 26)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.2,
                          fontWeight: FontWeight.w600,
                          color: selected ? Colors.black87 : Colors.black54,
                        ),
                        child: Text(widget.label),
                      ),
                    ),
                  ],
                ),
              ),
              // The check badge blurs/slides in and out instead of popping.
              Positioned(
                top: 8,
                right: 8,
                child: BlurSwitcher(
                  duration: const Duration(milliseconds: 260),
                  maxBlur: 4,
                  slide: 0.5,
                  child: selected
                      ? Container(
                    key: const ValueKey('check'),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check_rounded, size: 12, color: Colors.white),
                  )
                      : const SizedBox(key: ValueKey('none'), width: 18, height: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}