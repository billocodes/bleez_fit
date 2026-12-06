import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/models.dart';
import '../root_nav.dart';
import '../services/calorie_service.dart';
import '../services/db_service.dart';
import '../services/pantry_service.dart';
import '../services/prefs_service.dart';
import '../theme.dart';
import '../widgets/blur_motion.dart';
import '../widgets/supplement_ui.dart';

/// First-launch flow:
/// welcome -> name -> sex & age -> height & weight -> goal weight ->
/// supplements -> fridge -> permissions -> summary.
///
/// Everything it collects is saved exactly where Settings, the Supplements
/// screen and the Fridge setup read it from, so nothing is asked twice.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _SuppOpt {
  final String name;
  final String dose;
  final String icon;
  const _SuppOpt(this.name, this.dose, this.icon);
}

class _WelcomeScreenState extends State<WelcomeScreen>
    with WidgetsBindingObserver {
  static const _last = 8;
  static const _suppPage = 5;
  static const _fridgePage = 6;
  static const _permPage = 7;
  static const _pageTints = [
    AppColors.primary,
    AppColors.fat,
    AppColors.protein,
    AppColors.water,
    AppColors.good,
    AppColors.sleep,
    AppColors.protein,
    AppColors.carbs,
    AppColors.good,
  ];

  static const _frameLabels = ['4 weeks', '8 weeks', '12 weeks', '6 months'];
  static const _frameDays = [28, 56, 84, 182];

  final _pc = PageController();
  final _nameCtrl = TextEditingController();
  final _nameFocus = FocusNode();
  final _suppCtrl = TextEditingController();

  int _page = 0;
  int? _sex; // 0 male, 1 female (same coding as BodyProfile)
  int _age = 25;
  double _height = 170;
  double _weight = 65;

  // Goal
  double _target = 65;
  bool _targetTouched = false;
  int _days = 56;

  // Supplements
  final Set<String> _supps = {};
  final List<_SuppOpt> _customSupps = [];

  // Fridge
  int _fridgeTab = 0;
  final Set<String> _items = {};
  final Set<String> _tools = {};

  final List<_PermItem> _perms = [
    _PermItem(
      permission: Permission.camera,
      icon: Icons.camera_alt_rounded,
      color: AppColors.protein,
      title: 'Camera',
      why: 'Snap a photo of your meal and get calories and macros back. '
          'Photos are only sent to the AI service when you choose to log with one.',
    ),
    _PermItem(
      permission: Permission.notification,
      icon: Icons.notifications_active_rounded,
      color: AppColors.carbs,
      title: 'Notifications',
      why: 'Gentle nudges for meals, water and supplements so you stay on track.',
    ),
  ];

  TargetPlan? _plan;
  List<String> _planMsgs = const [];
  bool _planLoading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pc.dispose();
    _nameCtrl.dispose();
    _nameFocus.dispose();
    _suppCtrl.dispose();
    super.dispose();
  }

  /// Coming back from system settings: re-read what the user changed.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPermissions();
  }

  // ------------------------------------------------------------ permissions

  Future<void> _refreshPermissions() async {
    for (final p in _perms) {
      p.status = await p.permission.status;
    }
    if (mounted) setState(() {});
  }

  Future<void> _request(_PermItem item) async {
    HapticFeedback.selectionClick();
    if (item.status?.isPermanentlyDenied ?? false) {
      await openAppSettings();
      return;
    }
    item.status = await item.permission.request();
    if (item.permission == Permission.notification) {
      await PrefsService.instance
          .setNotificationsEnabled(item.status?.isGranted ?? false);
    }
    if (mounted) setState(() {});
  }

  Future<void> _requestAll() async {
    for (final p in _perms) {
      if (p.status?.isGranted ?? false) continue;
      if (p.status?.isPermanentlyDenied ?? false) continue;
      await _request(p);
    }
  }

  bool get _allGranted => _perms.every((p) => p.status?.isGranted ?? false);

  // ------------------------------------------------------------- navigation

  bool get _canContinue => _page != 2 || _sex != null;

  void _go(int page) {
    FocusScope.of(context).unfocus();
    setState(() => _page = page);
    _pc.animateToPage(page,
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic);
    if (page == _last) _computePlan();
  }

  Future<void> _next() async {
    if (_saving) return;
    HapticFeedback.selectionClick();
    if (_page == _permPage && !_allGranted) {
      await _requestAll();
      if (!mounted) return;
    }
    if (_page == _last) {
      await _finish();
    } else {
      _go(_page + 1);
    }
  }

  void _back() {
    if (_page > 0) _go(_page - 1);
  }

  String? get _skipLabel {
    switch (_page) {
      case 1:
        return 'Skip for now';
      case _suppPage:
        return "I don't take any";
      case _fridgePage:
        return 'Skip for now';
      case _permPage:
        return 'Not now';
    }
    return null;
  }

  void _skip() {
    switch (_page) {
      case 1:
        _nameCtrl.clear();
        break;
      case _suppPage:
        _supps.clear();
        break;
      case _fridgePage:
        _items.clear();
        _tools.clear();
        break;
    }
    _go(_page + 1);
  }

  // -------------------------------------------------------------- data

  bool get _sameWeight => (_target - _weight).abs() < 0.05;

  BodyProfile get _profile => BodyProfile(
    sex: _sex ?? 0,
    age: _age,
    heightCm: _height,
    weightKg: _weight,
    activity: 2,
    workoutsPerWeek: 3,
    // Auto = lose/gain decided from the target weight; maintain if equal.
    goal: _sameWeight ? 1 : 3,
    targetWeightKg: _target,
    targetDate: DateTime.now().add(Duration(days: _days)),
  );

  List<_SuppOpt> get _allSuppOpts => [
    for (final s in supplementSuggestions) _SuppOpt(s.name, s.dose, s.icon),
    ..._customSupps,
  ];

  Future<void> _computePlan() async {
    setState(() => _planLoading = true);
    TargetPlan? plan;
    List<String> msgs = const [];
    try {
      final outcome = CalorieService.instance.calculate(_profile);
      plan = outcome.plan;
      msgs = outcome.messages;
    } catch (_) {
      plan = null;
    }
    if (!mounted) return;
    setState(() {
      _plan = plan;
      _planMsgs = msgs;
      _planLoading = false;
    });
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    try {
      final prefs = PrefsService.instance;
      await prefs.saveUserName(_nameCtrl.text);
      await CalorieService.instance.saveProfile(_profile);

      var goals = (await prefs.getGoals()).copyWith(
        startWeightKg: _weight,
        targetWeightKg: _target,
        targetDate: DateTime.now().add(Duration(days: _days)),
      );
      final p = _plan;
      if (p != null) {
        goals = goals.copyWith(
          calories: p.kcal.roundToDouble(),
          proteinG: p.proteinG.roundToDouble(),
          carbsG: p.carbsG.roundToDouble(),
          fatG: p.fatG.roundToDouble(),
          waterMl: p.waterMl,
          sleepHours: p.sleepHours,
        );
      }
      await prefs.saveGoals(goals);
      await DbService.instance
          .insertWeight(WeightLog(date: DateTime.now(), kg: _weight));

      // Supplements -> same table the Supplements screen edits.
      if (_supps.isNotEmpty) {
        final have = (await DbService.instance.allSupplements())
            .map((s) => s.name.toLowerCase())
            .toSet();
        var order = await DbService.instance.nextSupplementOrder();
        for (final o in _allSuppOpts) {
          if (!_supps.contains(o.name)) continue;
          if (have.contains(o.name.toLowerCase())) continue;
          await DbService.instance.upsertSupplement(Supplement(
            name: o.name,
            dose: o.dose,
            iconKey: o.icon,
            sortOrder: order++,
          ));
        }
      }

      // Fridge + tools -> same store the Fridge setup page uses.
      if (_items.isNotEmpty || _tools.isNotEmpty) {
        await PantryService.instance
            .save(items: _items.toList(), equipment: _tools.toList());
      }

      await prefs.setOnboardingDone();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text("Couldn't save your details. Please try again."),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 600),
      pageBuilder: (_, __, ___) => const RootNav(),
      transitionsBuilder: (_, anim, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    ));
  }

  // -------------------------------------------------------------- helpers

  String get _firstName {
    final n = _nameCtrl.text.trim();
    if (n.isEmpty) return '';
    return n.split(RegExp(r'\s+')).first;
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  String get _buttonLabel {
    switch (_page) {
      case 0:
        return 'Get started';
      case _permPage:
        return _allGranted ? 'Continue' : 'Allow all';
      case _last:
        return 'Start tracking';
      default:
        return 'Continue';
    }
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: Stack(
          children: [
            _Backdrop(tint: _pageTints[_page]),
            SafeArea(
              child: Column(
                children: [
                  _buildTopBar(),
                  Expanded(
                    child: PageView(
                      controller: _pc,
                      physics: const NeverScrollableScrollPhysics(),
                      children: [
                        _pageWelcome(),
                        _pageName(),
                        _pageAbout(),
                        _pageMeasure(),
                        _pageGoal(),
                        _pageSupplements(),
                        _pageFridge(),
                        _pagePermissions(),
                        _pageDone(),
                      ],
                    ),
                  ),
                  _buildBottomBar(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 22, 0),
      child: Row(
        children: [
          AnimatedOpacity(
            opacity: _page == 0 ? 0 : 1,
            duration: const Duration(milliseconds: 250),
            child: IgnorePointer(
              ignoring: _page == 0,
              child: Material(
                color: Colors.black.withOpacity(0.05),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _back,
                  child: const SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(Icons.arrow_back_rounded, size: 20),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: (_page + 1) / (_last + 1)),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => LinearProgressIndicator(
                  value: v,
                  minHeight: 6,
                  backgroundColor: Colors.black.withOpacity(0.08),
                  color: AppColors.good,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    final skip = _skipLabel;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: (_canContinue && !_saving) ? _next : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.good,
                foregroundColor: Colors.black87,
                disabledBackgroundColor: Colors.black.withOpacity(0.08),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(vertical: 17),
              ),
              child: _saving
                  ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.2, color: Colors.black87))
                  : BlurSwitcher(
                valueKey: _buttonLabel,
                blur: 5,
                slide: 0.5,
                child: Text(_buttonLabel,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15.5)),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
            child: skip != null
                ? Padding(
              padding: const EdgeInsets.only(top: 4),
              child: TextButton(
                onPressed: _skip,
                child: Text(
                  skip,
                  style: const TextStyle(
                      color: Colors.black54,
                      fontWeight: FontWeight.w600),
                ),
              ),
            )
                : const SizedBox(height: 8, width: double.infinity),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ pages

  Widget _scroll(List<Widget> children) => SingleChildScrollView(
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );

  Widget _a(int i, Widget child) => BlurFadeSlide(
    delay: Duration(milliseconds: 80 * i),
    child: child,
  );

  Widget _title(String text) => Text(
    text,
    style: const TextStyle(
        fontSize: 32,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.9,
        height: 1.1),
  );

  Widget _subtitle(String text) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(text,
        style: const TextStyle(
            fontSize: 14.5, color: Colors.black54, height: 1.5)),
  );

  // 0 ---------------------------------------------------------------------
  Widget _pageWelcome() {
    return _scroll([
      _a(0, const _HeroRings()),
      const SizedBox(height: 18),
      _a(1, _title('Welcome to\nBleez Fit')),
      _a(
        2,
        _subtitle('Food, water, sleep and supplements in one calm place. '
            "Let's set things up around you. It takes about two minutes."),
      ),
      const SizedBox(height: 22),
      _a(
        3,
        _CardShell(
          child: Column(
            children: const [
              _FeatureRow(
                icon: Icons.restaurant_menu_rounded,
                color: AppColors.protein,
                title: 'Log meals your way',
                text: 'Type it, snap it, or tap a quick preset.',
              ),
              SizedBox(height: 14),
              _FeatureRow(
                icon: Icons.bedtime_rounded,
                color: AppColors.sleep,
                title: 'Water, sleep & supplements',
                text: 'Daily targets that fit your body.',
              ),
              SizedBox(height: 14),
              _FeatureRow(
                icon: Icons.lock_rounded,
                color: AppColors.carbs,
                title: 'Private by default',
                text: 'Your numbers are worked out on your phone.',
              ),
            ],
          ),
        ),
      ),
    ]);
  }

  // 1 ---------------------------------------------------------------------
  Widget _pageName() {
    final name = _firstName;
    return _scroll([
      const SizedBox(height: 12),
      _a(0, _title('What should we\ncall you?')),
      _a(1, _subtitle('Used in your daily greetings. You can change it any time in Settings.')),
      const SizedBox(height: 26),
      _a(
        2,
        TextField(
          controller: _nameCtrl,
          focusNode: _nameFocus,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _next(),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          decoration: _dec('Your name'),
        ),
      ),
      const SizedBox(height: 18),
      _a(
        3,
        _CardShell(
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.carbs.withOpacity(0.35),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.wb_sunny_rounded, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Preview',
                        style:
                        TextStyle(fontSize: 12, color: Colors.black54)),
                    const SizedBox(height: 2),
                    Text(
                      name.isEmpty ? _greeting : '$_greeting, $name',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ]);
  }

  // 2 ---------------------------------------------------------------------
  Widget _pageAbout() {
    return _scroll([
      const SizedBox(height: 12),
      _a(0, _title('A bit about\nyou')),
      _a(
        1,
        _subtitle('Calorie needs differ by sex and age. '
            'This stays on your phone.'),
      ),
      const SizedBox(height: 24),
      _a(
        2,
        Row(
          children: [
            Expanded(
              child: _ChoiceTile(
                icon: Icons.male_rounded,
                label: 'Male',
                selected: _sex == 0,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _sex = 0);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ChoiceTile(
                icon: Icons.female_rounded,
                label: 'Female',
                selected: _sex == 1,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _sex = 1);
                },
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _a(
        3,
        _MeasureCard(
          icon: Icons.cake_rounded,
          color: AppColors.fat,
          label: 'Age',
          unit: 'years',
          value: _age.toDouble(),
          min: 13,
          max: 90,
          step: 1,
          decimals: 0,
          majorEvery: 5,
          midEvery: 0,
          gap: 14,
          onChanged: (v) => setState(() => _age = v.round()),
        ),
      ),
    ]);
  }

  // 3 ---------------------------------------------------------------------
  Widget _pageMeasure() {
    return _scroll([
      const SizedBox(height: 12),
      _a(0, _title('Your height\nand weight')),
      _a(
        1,
        _subtitle('Swipe the ruler, tap the arrows, or tap the number to '
            'type it. Used for your starting calorie target.'),
      ),
      const SizedBox(height: 24),
      _a(
        2,
        _MeasureCard(
          icon: Icons.height_rounded,
          color: AppColors.water,
          label: 'Height',
          unit: 'cm',
          value: _height,
          min: 120,
          max: 230,
          step: 1,
          decimals: 0,
          majorEvery: 10,
          midEvery: 5,
          gap: 10,
          onChanged: (v) => setState(() => _height = v),
        ),
      ),
      const SizedBox(height: 14),
      _a(
        3,
        _MeasureCard(
          icon: Icons.monitor_weight_rounded,
          color: AppColors.carbs,
          label: 'Weight',
          unit: 'kg',
          value: _weight,
          min: 30,
          max: 250,
          step: 0.1,
          decimals: 1,
          majorEvery: 10,
          midEvery: 5,
          gap: 9,
          onChanged: (v) => setState(() {
            _weight = v;
            if (!_targetTouched) _target = v;
          }),
        ),
      ),
    ]);
  }

  // 4 ---------------------------------------------------------------------
  Widget _pageGoal() {
    final delta = _target - _weight;
    final weeks = _days / 7;
    final pace = _sameWeight ? 0.0 : delta.abs() / weeks;
    final headline = _sameWeight
        ? 'Stay at ${_weight.toStringAsFixed(1)} kg'
        : '${delta > 0 ? 'Gain' : 'Lose'} ${delta.abs().toStringAsFixed(1)} kg';
    return _scroll([
      const SizedBox(height: 12),
      _a(0, _title("What's your\ngoal weight?")),
      _a(
        1,
        _subtitle("We'll work out the daily calories to get you there. "
            'Set it to your current weight to simply maintain.'),
      ),
      const SizedBox(height: 24),
      _a(
        2,
        _MeasureCard(
          icon: Icons.flag_rounded,
          color: AppColors.good,
          label: 'Target weight',
          unit: 'kg',
          value: _target,
          min: 30,
          max: 250,
          step: 0.1,
          decimals: 1,
          majorEvery: 10,
          midEvery: 5,
          gap: 9,
          onChanged: (v) => setState(() {
            _target = v;
            _targetTouched = true;
          }),
        ),
      ),
      const SizedBox(height: 14),
      _a(
        3,
        _CardShell(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: (_sameWeight ? AppColors.water : AppColors.good)
                          .withOpacity(0.4),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _sameWeight
                          ? Icons.horizontal_rule_rounded
                          : (delta > 0
                          ? Icons.trending_up_rounded
                          : Icons.trending_down_rounded),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(headline,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16)),
                        Text('from ${_weight.toStringAsFixed(1)} kg today',
                            style: const TextStyle(
                                fontSize: 12.5, color: Colors.black54)),
                      ],
                    ),
                  ),
                ],
              ),
              if (!_sameWeight) ...[
                const SizedBox(height: 16),
                const Text('How fast?',
                    style:
                    TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < _frameLabels.length; i++)
                      _SelChip(
                        text: _frameLabels[i],
                        selected: _days == _frameDays[i],
                        onTap: () => setState(() => _days = _frameDays[i]),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  pace > 1.0
                      ? "About ${pace.toStringAsFixed(2)} kg a week. That's quick. A longer timeframe is easier to stick to."
                      : 'About ${pace.toStringAsFixed(2)} kg a week.',
                  style: const TextStyle(
                      fontSize: 12.5, color: Colors.black54, height: 1.4),
                ),
              ],
            ],
          ),
        ),
      ),
    ]);
  }

  // 5 ---------------------------------------------------------------------
  void _addCustomSupp() {
    final name = _suppCtrl.text.trim();
    if (name.isEmpty) return;
    final exists =
    _allSuppOpts.any((o) => o.name.toLowerCase() == name.toLowerCase());
    HapticFeedback.selectionClick();
    setState(() {
      if (!exists) _customSupps.add(_SuppOpt(name, '', 'pill'));
      final match = _allSuppOpts
          .firstWhere((o) => o.name.toLowerCase() == name.toLowerCase());
      _supps.add(match.name);
      _suppCtrl.clear();
    });
  }

  Widget _pageSupplements() {
    final opts = _allSuppOpts;
    return _scroll([
      const SizedBox(height: 12),
      _a(0, _title('Any supplements\nyou take?')),
      _a(
        1,
        _subtitle('Tap the ones you take and they go on your daily '
            'checklist. Doses, times and days can be edited later.'),
      ),
      const SizedBox(height: 22),
      _a(
        2,
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.2,
          padding: EdgeInsets.zero,
          children: [
            for (final o in opts)
              _SuppTile(
                icon: supplementIcon(o.icon),
                name: o.name,
                dose: o.dose,
                selected: _supps.contains(o.name),
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (!_supps.remove(o.name)) _supps.add(o.name);
                  });
                },
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _a(
        3,
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _suppCtrl,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addCustomSupp(),
                decoration: _dec('Add your own'),
              ),
            ),
            const SizedBox(width: 10),
            Material(
              color: AppColors.good,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _addCustomSupp,
                child: const SizedBox(
                  width: 52,
                  height: 52,
                  child: Icon(Icons.add_rounded, color: Colors.black87),
                ),
              ),
            ),
          ],
        ),
      ),
      if (_supps.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text('${_supps.length} selected',
            style: const TextStyle(
                fontSize: 12.5,
                color: Colors.black54,
                fontWeight: FontWeight.w600)),
      ],
    ]);
  }

  // 6 ---------------------------------------------------------------------
  Widget _pageFridge() {
    final cats = PantryCatalog.categories.keys.toList();
    final tabs = [...cats, 'Tools'];
    final isTools = _fridgeTab == tabs.length - 1;
    final defs = isTools
        ? PantryCatalog.equipmentOptions
        : PantryCatalog.categories[tabs[_fridgeTab]]!;
    final selected = isTools ? _tools : _items;

    int countFor(int tab) {
      final t = tabs[tab];
      if (tab == tabs.length - 1) return _tools.length;
      return PantryCatalog.categories[t]!
          .where((d) => _items.contains(d.name))
          .length;
    }

    return _scroll([
      const SizedBox(height: 12),
      _a(0, _title("What's in your\nfridge?")),
      _a(
        1,
        _subtitle("Pick what you usually have and what you cook with. "
            "We'll suggest meals you can actually make."),
      ),
      const SizedBox(height: 20),
      _a(
        2,
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            itemCount: tabs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final n = countFor(i);
              return _SelChip(
                text: n > 0 ? '${tabs[i]} · $n' : tabs[i],
                selected: i == _fridgeTab,
                onTap: () => setState(() => _fridgeTab = i),
              );
            },
          ),
        ),
      ),
      const SizedBox(height: 16),
      _a(
        3,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topLeft,
            children: [...previous, if (current != null) current],
          ),
          child: KeyedSubtree(
            key: ValueKey(_fridgeTab),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in defs)
                    _SelChip(
                      emoji: d.emoji,
                      text: d.name,
                      selected: selected.contains(d.name),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (!selected.remove(d.name)) selected.add(d.name);
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      Text(
        '${_items.length} ingredient${_items.length == 1 ? '' : 's'} · '
            '${_tools.length} tool${_tools.length == 1 ? '' : 's'} selected',
        style: const TextStyle(
            fontSize: 12.5,
            color: Colors.black54,
            fontWeight: FontWeight.w600),
      ),
    ]);
  }

  // 7 ---------------------------------------------------------------------
  Widget _pagePermissions() {
    return _scroll([
      const SizedBox(height: 12),
      _a(0, _title('Allow a couple\nof things')),
      _a(
        1,
        _subtitle('Only what the app actually uses. You can skip any of '
            'these and change them later in your phone settings.'),
      ),
      const SizedBox(height: 22),
      for (var i = 0; i < _perms.length; i++) ...[
        _a(
          2 + i,
          _PermCard(item: _perms[i], onAllow: () => _request(_perms[i])),
        ),
        const SizedBox(height: 12),
      ],
      _a(
        2 + _perms.length,
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Icon(Icons.shield_outlined, size: 18, color: Colors.black45),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'We never read your gallery or contacts, and nothing is '
                      'shared without you using the feature.',
                  style: TextStyle(
                      fontSize: 12.5, color: Colors.black54, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      ),
    ]);
  }

  // 8 ---------------------------------------------------------------------
  Widget _pageDone() {
    final name = _firstName;
    final plan = _plan;
    return _scroll([
      const SizedBox(height: 12),
      _a(0, _title(name.isEmpty ? "You're all\nset" : "You're all set,\n$name")),
      _a(
        1,
        _subtitle('Here is your starting point, worked out on your phone.'),
      ),
      const SizedBox(height: 22),
      _a(
        2,
        _CardShell(
          child: _planLoading
              ? const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.2),
              ),
            ),
          )
              : plan == null
              ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "We couldn't work out targets just yet. You can "
                    'set them in Settings any time.',
                style:
                TextStyle(color: Colors.black54, height: 1.45),
              ),
              for (final m in _planMsgs.take(3))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('• $m',
                      style: const TextStyle(fontSize: 12.5)),
                ),
            ],
          )
              : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Daily starting target',
                  style: TextStyle(
                      fontSize: 13, color: Colors.black54)),
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AnimatedDigits(
                    text: '${plan.kcal.round()}',
                    alignment: Alignment.centerLeft,
                    style: const TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 6, bottom: 7),
                    child: Text('kcal / day',
                        style: TextStyle(
                            fontSize: 14, color: Colors.black54)),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(children: [
                _Pill('Protein', '${plan.proteinG.round()} g',
                    AppColors.protein),
                const SizedBox(width: 8),
                _Pill('Carbs', '${plan.carbsG.round()} g',
                    AppColors.carbs),
                const SizedBox(width: 8),
                _Pill('Fat', '${plan.fatG.round()} g',
                    AppColors.fat),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                _Pill('Water', '${plan.waterMl} ml',
                    AppColors.water),
                const SizedBox(width: 8),
                _Pill(
                    'Sleep',
                    '${plan.sleepHours.toStringAsFixed(1)} h',
                    AppColors.sleep),
              ]),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      _a(
        3,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Chip(Icons.person_rounded, _sex == 1 ? 'Female' : 'Male'),
            _Chip(Icons.cake_rounded, '$_age yrs'),
            _Chip(Icons.height_rounded, '${_height.round()} cm'),
            _Chip(Icons.monitor_weight_rounded,
                '${_weight.toStringAsFixed(1)} kg'),
            _Chip(Icons.flag_rounded,
                _sameWeight ? 'Maintain' : 'Goal ${_target.toStringAsFixed(1)} kg'),
            if (_supps.isNotEmpty)
              _Chip(Icons.medication_rounded,
                  '${_supps.length} supplement${_supps.length == 1 ? '' : 's'}'),
            if (_items.isNotEmpty)
              _Chip(Icons.kitchen_rounded,
                  '${_items.length} fridge item${_items.length == 1 ? '' : 's'}'),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _a(
        4,
        const Text(
          'Fine-tune your goals, activity level and everything else any '
              'time in Settings.',
          style:
          TextStyle(fontSize: 12.5, color: Colors.black54, height: 1.45),
        ),
      ),
    ]);
  }

  InputDecoration _dec(String label) => InputDecoration(
    labelText: label,
    filled: true,
    fillColor: Colors.black.withOpacity(0.04),
    contentPadding:
    const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
    border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none),
    enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: const BorderSide(color: AppColors.good, width: 1.6),
    ),
  );
}

// ===========================================================================
// Pieces
// ===========================================================================

class _PermItem {
  final Permission permission;
  final IconData icon;
  final Color color;
  final String title;
  final String why;
  PermissionStatus? status;

  _PermItem({
    required this.permission,
    required this.icon,
    required this.color,
    required this.title,
    required this.why,
  });
}

/// Soft colour glow behind the content that eases to a new tint per page.
class _Backdrop extends StatelessWidget {
  final Color tint;
  const _Backdrop({required this.tint});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -140,
            right: -120,
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: tint),
              duration: const Duration(milliseconds: 700),
              builder: (_, c, __) => Container(
                width: 380,
                height: 380,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: [
                    (c ?? tint).withOpacity(0.38),
                    (c ?? tint).withOpacity(0.0),
                  ]),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: -170,
            left: -140,
            child: Container(
              width: 360,
              height: 360,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(colors: [
                  AppColors.card.withOpacity(0.9),
                  AppColors.card.withOpacity(0.0),
                ]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CardShell extends StatelessWidget {
  final Widget child;
  const _CardShell({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.black.withOpacity(0.06)),
      ),
      child: child,
    );
  }
}

class _FeatureRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  const _FeatureRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color.withOpacity(0.35),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, size: 21),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 14.5)),
              const SizedBox(height: 2),
              Text(text,
                  style: const TextStyle(
                      fontSize: 12.5, color: Colors.black54, height: 1.35)),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ChoiceTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(vertical: 22),
        decoration: BoxDecoration(
          color: selected ? AppColors.good.withOpacity(0.18) : AppColors.card,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected
                ? AppColors.good
                : Colors.black.withOpacity(0.06),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected
                    ? AppColors.good.withOpacity(0.45)
                    : Colors.white,
              ),
              child: Icon(icon, size: 28),
            ),
            const SizedBox(height: 10),
            Text(label,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// Big number with -/+ buttons and a ruler strip. Tap the number to type it.
class _MeasureCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String unit;
  final double value;
  final double min;
  final double max;
  final double step;
  final int decimals;
  final int majorEvery;
  final int midEvery;
  final double gap;
  final ValueChanged<double> onChanged;

  const _MeasureCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.unit,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.decimals,
    required this.majorEvery,
    required this.midEvery,
    required this.gap,
    required this.onChanged,
  });

  double _clamp(double v) => v.clamp(min, max).toDouble();

  double _round(double v) => double.parse(_clamp(v).toStringAsFixed(decimals));

  void _nudge(double delta) {
    HapticFeedback.selectionClick();
    onChanged(_round(value + delta));
  }

  Future<void> _type(BuildContext context) async {
    final ctrl = TextEditingController(text: value.toStringAsFixed(decimals));
    ctrl.selection =
        TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$label ($unit)'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            filled: true,
            fillColor: Colors.black.withOpacity(0.04),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AppColors.good, width: 1.6),
            ),
          ),
          onSubmitted: (s) =>
              Navigator.pop(ctx, double.tryParse(s.replaceAll(',', '.'))),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(
                ctx, double.tryParse(ctrl.text.replaceAll(',', '.'))),
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.good,
                foregroundColor: Colors.black87,
                shape: const StadiumBorder()),
            child: const Text('Set'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result != null) onChanged(_round(result));
  }

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 19),
              ),
              const SizedBox(width: 12),
              Text(label,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 15.5)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _RoundBtn(icon: Icons.remove_rounded, onTap: () => _nudge(-step)),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _type(context),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      AnimatedDigits(
                        text: value.toStringAsFixed(decimals),
                        style: const TextStyle(
                            fontSize: 46,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.2),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 6, bottom: 9),
                        child: Text(unit,
                            style: const TextStyle(
                                fontSize: 14, color: Colors.black54)),
                      ),
                    ],
                  ),
                ),
              ),
              _RoundBtn(icon: Icons.add_rounded, onTap: () => _nudge(step)),
            ],
          ),
          const SizedBox(height: 10),
          _RulerPicker(
            value: value,
            min: min,
            max: max,
            step: step,
            decimals: decimals,
            majorEvery: majorEvery,
            midEvery: midEvery,
            gap: gap,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Horizontal "ruler" strip: swipe it and the tick under the green marker is
/// the value. Fling it to travel far, it settles on the nearest tick, and it
/// gives a small haptic tick as it passes each mark.
class _RulerPicker extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final double step;
  final int decimals;
  final int majorEvery; // a long, labelled tick every N ticks
  final int midEvery; // a medium tick every N ticks (0 = none)
  final double gap; // px between ticks
  final ValueChanged<double> onChanged;

  const _RulerPicker({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.decimals,
    required this.majorEvery,
    required this.midEvery,
    required this.gap,
    required this.onChanged,
  });

  @override
  State<_RulerPicker> createState() => _RulerPickerState();
}

class _RulerPickerState extends State<_RulerPicker> {
  late final ScrollController _ctrl;
  late int _index;
  bool _programmatic = false;
  bool _snapping = false;
  int _lastHapticMs = 0;

  int get _count => ((widget.max - widget.min) / widget.step).round() + 1;

  int _idxOf(double v) =>
      ((v - widget.min) / widget.step).round().clamp(0, _count - 1).toInt();

  double _valOf(int i) =>
      double.parse((widget.min + i * widget.step).toStringAsFixed(widget.decimals));

  @override
  void initState() {
    super.initState();
    _index = _idxOf(widget.value);
    _ctrl = ScrollController(initialScrollOffset: _index * widget.gap);
  }

  @override
  void didUpdateWidget(covariant _RulerPicker old) {
    super.didUpdateWidget(old);
    final i = _idxOf(widget.value);
    if (i != _index && _ctrl.hasClients) {
      // Changed from outside (+/- buttons or typed value): glide the strip.
      _index = i;
      _programmatic = true;
      _ctrl
          .animateTo(i * widget.gap,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic)
          .whenComplete(() => _programmatic = false);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.horizontal) return false;
    if (n is ScrollUpdateNotification || n is ScrollEndNotification) {
      final idx = (n.metrics.pixels / widget.gap)
          .round()
          .clamp(0, _count - 1)
          .toInt();
      if (idx != _index) {
        _index = idx;
        if (!_programmatic) {
          final now = DateTime.now().millisecondsSinceEpoch;
          if (now - _lastHapticMs > 30) {
            _lastHapticMs = now;
            HapticFeedback.selectionClick();
          }
          widget.onChanged(_valOf(idx));
        }
      }
    }
    if (n is ScrollEndNotification && !_snapping && !_programmatic) {
      final target = _index * widget.gap;
      if ((n.metrics.pixels - target).abs() > 0.5) {
        _snapping = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_ctrl.hasClients) {
            _snapping = false;
            return;
          }
          _ctrl
              .animateTo(target,
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOut)
              .whenComplete(() => _snapping = false);
        });
      }
    }
    return false;
  }

  Widget _tick(BuildContext context, int i) {
    final major = i % widget.majorEvery == 0;
    final mid = !major && widget.midEvery > 0 && i % widget.midEvery == 0;
    final h = major ? 34.0 : (mid ? 24.0 : 15.0);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: major ? 2 : 1.4,
              height: h,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(major ? 0.5 : 0.25),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            if (major) ...[
              const SizedBox(height: 4),
              SizedBox(
                height: 16,
                width: widget.gap,
                child: OverflowBox(
                  maxWidth: 64,
                  minWidth: 0,
                  child: Text(
                    _valOf(i).toStringAsFixed(0),
                    softWrap: false,
                    style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black54,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final pad = math.max(0.0, c.maxWidth / 2 - widget.gap / 2);
      return SizedBox(
        height: 86,
        child: Stack(
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: ListView.builder(
                controller: _ctrl,
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: pad),
                itemExtent: widget.gap,
                itemCount: _count,
                itemBuilder: _tick,
              ),
            ),
            // soft fade at both edges
            Positioned.fill(
              child: IgnorePointer(
                child: Row(
                  children: [
                    Container(
                      width: 56,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [
                          AppColors.card,
                          Color(0x00ECF3FF),
                        ]),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 56,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(colors: [
                          Color(0x00ECF3FF),
                          AppColors.card,
                        ]),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // fixed centre marker
            Align(
              alignment: Alignment.topCenter,
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.only(top: 3),
                  width: 4,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.good,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _RoundBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _RoundBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: CircleBorder(
          side: BorderSide(color: Colors.black.withOpacity(0.08))),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 46, height: 46, child: Icon(icon, size: 22)),
      ),
    );
  }
}

class _PermCard extends StatelessWidget {
  final _PermItem item;
  final VoidCallback onAllow;
  const _PermCard({required this.item, required this.onAllow});

  @override
  Widget build(BuildContext context) {
    final granted = item.status?.isGranted ?? false;
    final blocked = item.status?.isPermanentlyDenied ?? false;
    return _CardShell(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: item.color.withOpacity(0.4),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(item.icon, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15.5)),
                const SizedBox(height: 4),
                Text(item.why,
                    style: const TextStyle(
                        fontSize: 12.5, color: Colors.black54, height: 1.45)),
                const SizedBox(height: 12),
                BlurSwitcher(
                  valueKey: granted ? 'on' : (blocked ? 'blocked' : 'off'),
                  blur: 4,
                  slide: 0.4,
                  alignment: Alignment.centerLeft,
                  child: granted
                      ? Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppColors.good.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.check_rounded, size: 16),
                        SizedBox(width: 6),
                        Text('Allowed',
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5)),
                      ],
                    ),
                  )
                      : OutlinedButton(
                    onPressed: onAllow,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.black87,
                      shape: const StadiumBorder(),
                      side: BorderSide(
                          color: Colors.black.withOpacity(0.18)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(blocked ? 'Open settings' : 'Allow',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 13)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _Pill(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: color.withOpacity(0.25),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
            const SizedBox(height: 2),
            Text(value,
                style:
                const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Chip(this.icon, this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black.withOpacity(0.1)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: Colors.black54),
          const SizedBox(width: 6),
          Text(text,
              style:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ===========================================================================
// Hero: three activity rings that fill in, with floating stat chips
// ===========================================================================

class _HeroRings extends StatefulWidget {
  const _HeroRings();

  @override
  State<_HeroRings> createState() => _HeroRingsState();
}

class _HeroRingsState extends State<_HeroRings>
    with SingleTickerProviderStateMixin {
  late final AnimationController _float = AnimationController(
      vsync: this, duration: const Duration(seconds: 6))
    ..repeat();

  @override
  void dispose() {
    _float.dispose();
    super.dispose();
  }

  Widget _chip(double phase, Alignment align, IconData icon, String text,
      Color color) {
    return AnimatedBuilder(
      animation: _float,
      builder: (_, child) {
        final dy = math.sin((_float.value + phase) * 2 * math.pi) * 5;
        return Align(
          alignment: align,
          child: Transform.translate(offset: Offset(0, dy), child: child),
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.black.withOpacity(0.06)),
          boxShadow: [
            BoxShadow(
              color: color.withOpacity(0.35),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: Colors.black87),
            const SizedBox(width: 6),
            Text(text,
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 270,
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1500),
            curve: Curves.easeOutCubic,
            builder: (_, t, __) => CustomPaint(
              size: const Size(230, 230),
              painter: _RingsPainter(t),
            ),
          ),
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withOpacity(0.4),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: const Icon(Icons.bolt_rounded, size: 32),
          ),
          _chip(0.0, const Alignment(-1.0, -0.62), Icons.egg_alt_rounded,
              'Protein', AppColors.protein),
          _chip(0.35, const Alignment(1.0, 0.05), Icons.water_drop_rounded,
              'Water', AppColors.water),
          _chip(0.7, const Alignment(-0.78, 0.82), Icons.bedtime_rounded,
              'Sleep', AppColors.sleep),
        ],
      ),
    );
  }
}

class _RingsPainter extends CustomPainter {
  final double t; // 0..1 intro progress
  _RingsPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const stroke = 15.0;
    const gap = 25.0;
    final rings = <(Color, double)>[
      (AppColors.primary, 0.82),
      (AppColors.protein, 0.66),
      (AppColors.carbs, 0.5),
    ];
    for (var i = 0; i < rings.length; i++) {
      final r = size.width / 2 - stroke / 2 - i * (stroke + gap / 2.2);
      final rect = Rect.fromCircle(center: c, radius: r);
      final track = Paint()
        ..color = rings[i].$1.withOpacity(0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(c, r, track);

      final sweep = 2 * math.pi * rings[i].$2 * t;
      if (sweep <= 0.01) continue;
      final fg = Paint()
        ..color = rings[i].$1
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, -math.pi / 2, sweep, false, fg);
    }
  }

  @override
  bool shouldRepaint(covariant _RingsPainter old) => old.t != t;
}

/// Rounded selectable pill (time frames, fridge categories, fridge items).
class _SelChip extends StatelessWidget {
  final String text;
  final String? emoji;
  final bool selected;
  final VoidCallback onTap;
  const _SelChip({
    required this.text,
    required this.selected,
    required this.onTap,
    this.emoji,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? AppColors.good.withOpacity(0.22) : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: selected ? AppColors.good : Colors.black.withOpacity(0.1),
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (emoji != null) ...[
              Text(emoji!, style: const TextStyle(fontSize: 15)),
              const SizedBox(width: 6),
            ],
            Text(text,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _SuppTile extends StatelessWidget {
  final IconData icon;
  final String name;
  final String dose;
  final bool selected;
  final VoidCallback onTap;
  const _SuppTile({
    required this.icon,
    required this.name,
    required this.dose,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.good.withOpacity(0.18) : AppColors.card,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? AppColors.good : Colors.black.withOpacity(0.06),
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color:
                selected ? AppColors.good.withOpacity(0.45) : Colors.white,
              ),
              child: Icon(selected ? Icons.check_rounded : icon, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w700)),
                  if (dose.isNotEmpty)
                    Text(dose,
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.black54)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}