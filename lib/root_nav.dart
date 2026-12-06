import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';
import 'services/db_service.dart';
import 'screens/home_screen.dart';
import 'screens/water_screen.dart';
import 'screens/sleep_screen.dart';
import 'screens/stats_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/log_food_screen.dart';
import 'screens/food_suggest.dart';
import 'widgets/floating_nav.dart';
import 'widgets/speed_dial.dart';
import 'widgets/quick_add.dart';
import 'widgets/app_tour.dart';
import 'services/prefs_service.dart';

class RootNav extends StatefulWidget {
  const RootNav({super.key});

  @override
  State<RootNav> createState() => _RootNavState();
}

class _RootNavState extends State<RootNav> {
  static const _wideBreakpoint = 720.0;

  static const _items = [
    NavItem(
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: 'Home',
    ),
    NavItem(
      icon: Icons.bedtime_outlined,
      activeIcon: Icons.bedtime_rounded,
      label: 'Sleep',
    ),
    NavItem(
      icon: Icons.kitchen_outlined,
      activeIcon: Icons.kitchen_rounded,
      label: 'Cook',
    ),
    NavItem(
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings_rounded,
      label: 'Settings',
    ),
  ];

  static const _screens = <Widget>[
    HomeScreen(),
    SleepScreen(),
    CloseRingPage(),
    SettingsScreen(),
  ];

  final _dialKey = GlobalKey<SpeedDialState>();

  int _index = 0;

  /// Bumped when data may have changed, so the visible screen rebuilds
  /// and re-queries instead of showing stale numbers.
  int _refreshTick = 0;
  bool _dialOpen = false;

  // ------------------------------------------------------------- app tour

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeStartTour());
  }

  Rect _fabRect() {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= _wideBreakpoint;
    final bottom = wide ? 24.0 : MediaQuery.paddingOf(context).bottom + 12;
    final right = wide ? 24.0 : 16.0;
    const s = SpeedDialState.fabSize;
    return Rect.fromLTWH(
        size.width - right - s, size.height - bottom - s, s, s);
  }

  List<TourStep> _tourSteps() => [
    const TourStep(
      targetId: TourIds.ring,
      icon: Icons.donut_large_rounded,
      color: AppColors.primary,
      title: 'Your day in one ring',
      body: 'The ring fills as you log meals. Close it and you have '
          "hit today's calorie goal.",
      scrollTo: true,
      radius: 999,
      padding: 12,
    ),
    const TourStep(
      targetId: TourIds.macros,
      icon: Icons.pie_chart_rounded,
      color: AppColors.protein,
      title: 'Protein, carbs and fat',
      body: 'Each bar shows how far along you are against your daily '
          'targets, the ones we worked out from your details.',
      scrollTo: true,
    ),
    const TourStep(
      targetId: TourIds.supplements,
      icon: Icons.medication_rounded,
      color: AppColors.sleep,
      title: 'Supplements checklist',
      body: 'Tap one to tick it off for today, tap again to undo. '
          'Add, edit or remove them any time from Settings.',
      scrollTo: true,
    ),
    TourStep(
      rect: _fabRect,
      icon: Icons.add_rounded,
      color: AppColors.good,
      title: 'Log in one tap',
      body: 'Open this button to add what you ate or drank. '
          'It is the fastest way to keep your ring moving.',
      radius: 999,
      padding: 8,
      chips: const [
        TourChip(Icons.restaurant_menu_rounded, 'Log food', AppColors.protein),
        TourChip(Icons.water_drop_rounded, 'Add water', AppColors.water),
        TourChip(Icons.bolt_rounded, 'Quick add', AppColors.good),
      ],
    ),
    const TourStep(
      targetId: TourIds.nav,
      icon: Icons.explore_rounded,
      color: AppColors.water,
      title: 'Move around',
      body: 'Tap the bar, or drag the highlight, to switch screens.',
      radius: 36,
      padding: 6,
      chips: [
        TourChip(Icons.home_rounded, 'Home', AppColors.primary),
        TourChip(Icons.bedtime_rounded, 'Sleep', AppColors.sleep),
        TourChip(Icons.kitchen_rounded, 'Cook from your fridge', AppColors.carbs),
        TourChip(Icons.settings_rounded, 'Settings', AppColors.protein),
      ],
    ),
  ];

  Future<void> _maybeStartTour() async {
    if (await PrefsService.instance.isTourDone()) return;
    // Wait for the Home screen to finish loading and animating in.
    for (var i = 0; i < 50; i++) {
      if (!mounted) return;
      if (TourRegistry.context(TourIds.ring) != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted || TourRegistry.context(TourIds.ring) == null) return;
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!mounted || _index != 0 || _dialOpen) return;
    await AppTour.start(context, _tourSteps());
    await PrefsService.instance.setTourDone();
  }

  // ---------------------------------------------------------------- actions

  void _refresh() {
    if (!mounted) return;
    setState(() => _refreshTick++);
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    _refresh();
  }

  Future<void> _quickAdd() async {
    final preset = await showQuickAddSheet(context);
    if (preset == null || !mounted) return;

    HapticFeedback.mediumImpact();
    final messenger = ScaffoldMessenger.of(context);
    final bottomMargin = MediaQuery.paddingOf(context).bottom + 96;

    try {
      final log = preset.build();
      await DbService.instance.insertFood(log);
      _refresh();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(_snack(
          '${preset.label} logged · ${log.calories.round()} kcal',
          bottomMargin,
        ));
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(_snack("Couldn't save that. Try again.", bottomMargin));
    }
  }

  SnackBar _snack(String text, double bottomMargin) => SnackBar(
    content: Text(text),
    behavior: SnackBarBehavior.floating,
    margin: EdgeInsets.fromLTRB(16, 0, 16, bottomMargin),
    duration: const Duration(seconds: 2),
  );

  List<SpeedDialAction> get _actions => [
    SpeedDialAction(
      icon: Icons.restaurant_menu_rounded,
      label: 'Log food',
      color: AppColors.protein,
      onTap: () => _openScreen(const LogFoodScreen()),
    ),
    SpeedDialAction(
      icon: Icons.water_drop_rounded,
      label: 'Add water',
      color: AppColors.water,
      onTap: () => _openScreen(const WaterScreen()),
    ),
    SpeedDialAction(
      icon: Icons.bolt_rounded,
      label: 'Quick add',
      color: AppColors.good,
      onTap: _quickAdd,
    ),
  ];

  void _selectTab(int i) {
    _dialKey.currentState?.close();
    if (i != _index) setState(() => _index = i);
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final bottomInset = MediaQuery.paddingOf(context).bottom + 12;

    final screen = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: KeyedSubtree(
        key: ValueKey(_index),
        // Inner key forces a rebuild when data changes, without re-fading.
        child: KeyedSubtree(
          key: ValueKey(_refreshTick),
          child: _screens[_index],
        ),
      ),
    );

    final content = Stack(
      children: [
        Positioned.fill(child: screen),

        if (!wide) ...[
          // Bottom fade behind the floating nav
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: Container(
                height: 120,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [bg.withValues(alpha: 0), bg],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16 + SpeedDialState.fabSize + 8,
            bottom: bottomInset,
            child: TourTarget(
              id: TourIds.nav,
              child: FloatingNav(
                items: _items,
                currentIndex: _index,
                onChanged: _selectTab,
              ),
            ),
          ),
        ],

        SpeedDial(
          key: _dialKey,
          actions: _actions,
          bottom: wide ? 24 : bottomInset,
          right: wide ? 24 : 16,
          onOpenChanged: (open) => setState(() => _dialOpen = open),
        ),
      ],
    );

    return PopScope(
      // Back closes the speed dial first instead of leaving the app.
      canPop: !_dialOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _dialKey.currentState?.close();
      },
      child: Scaffold(
        backgroundColor: bg,
        body: wide
            ? Row(
          children: [
            TourTarget(id: TourIds.nav, child: NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: _selectTab,
              labelType: NavigationRailLabelType.all,
              backgroundColor: bg,
              destinations: [
                for (final it in _items)
                  NavigationRailDestination(
                    icon: Icon(it.icon),
                    selectedIcon: Icon(it.activeIcon),
                    label: Text(it.label),
                  ),
              ],
            )),
            const VerticalDivider(width: 1),
            Expanded(child: content),
          ],
        )
            : content,
      ),
    );
  }
}