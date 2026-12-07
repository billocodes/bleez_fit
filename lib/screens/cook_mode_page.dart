import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../native/bleez_native.dart';
import '../services/food_suggestion_engine.dart';
import '../theme.dart';
import '../widgets/blur_motion.dart';
import '../widgets/messy_hands_tour.dart';

/// Full-screen, step-by-step meal prep assistant.
///
/// Pages:  [0] ingredients checklist (+ servings)  ->  [1..n] one step each
///         (with a countdown timer when the step has a time)  ->  [n+1] done.
/// The steps, scaled ingredient amounts and timers all come from the C++
/// engine (cook.cpp) through BleezNative.cookGuide().
///
/// Pops with `true` if the user taps "Log this meal" at the end.
class CookModePage extends StatefulWidget {
  final FoodSuggestion suggestion;
  const CookModePage({super.key, required this.suggestion});

  @override
  State<CookModePage> createState() => _CookModePageState();
}

class _StepTimer {
  final int total;
  int remaining;
  bool running = false;
  _StepTimer(this.total) : remaining = total;
  bool get finished => remaining <= 0;
}

class _CookModePageState extends State<CookModePage> {
  final PageController _pages = PageController();
  final Set<int> _checked = {};
  final Map<int, _StepTimer> _timers = {}; // step index -> timer
  Timer? _ticker;

  CookGuide? _guide;
  String? _error;
  int _servings = 1;
  int _page = 0;

  // Fix for the glitch after the last cooking step (feedback from Iroda Xasanova).
  // In messy-hands mode the right-hand Next/Back column disappears on the Done
  // page. Collapsing it while the PageView was still sliding changed the page
  // width mid-animation, so the page ended up misaligned and then snapped.
  // Now the layout only changes after the slide has stopped (_settledPage).
  // Written with AI assistance (Claude).
  int _settledPage = 0;

  // "Messy hands" mode: landscape screen + extra-large touch targets.
  bool _big = false;
  final GlobalKey _pageViewKey = GlobalKey();
  bool _tourChecked = false; // messy-hands tour is offered at most once per visit

  int get _stepCount => _guide?.steps.length ?? 0;
  int get _pageCount => _stepCount + 2; // ingredients + steps + done

  @override
  void initState() {
    super.initState();
    _loadGuide(resetTimers: true);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pages.dispose();
    // Leave messy-hands mode so the rest of the app isn't stuck sideways.
    // (Change this if your app locks to a different orientation elsewhere.)
    SystemChrome.setPreferredOrientations(const [DeviceOrientation.portraitUp]);
    super.dispose();
  }

  void _loadGuide({required bool resetTimers}) {
    final id = widget.suggestion.recipeId;
    if (id == null) {
      _error = 'This idea has no step-by-step guide.';
      return;
    }
    try {
      final guide = BleezNative.instance.cookGuide(id, _servings);
      if (guide == null) {
        _error = "Couldn't load the cooking steps. Please try again.";
        return;
      }
      _guide = guide;
      if (resetTimers) {
        _timers.clear();
        for (int i = 0; i < guide.steps.length; i++) {
          if (guide.steps[i].seconds > 0) {
            _timers[i] = _StepTimer(guide.steps[i].seconds);
          }
        }
      }
    } catch (e) {
      _error = "Couldn't load the cooking steps. Please try again.";
    }
  }

  // Runs every second: counts down every running timer.
  void _tick() {
    bool changed = false;
    bool justFinished = false;
    for (final t in _timers.values) {
      if (t.running) {
        t.remaining--;
        changed = true;
        if (t.remaining <= 0) {
          t.remaining = 0;
          t.running = false;
          justFinished = true;
        }
      }
    }
    if (justFinished) _alarm();
    if (changed && mounted) setState(() {});
  }

  Future<void> _alarm() async {
    for (int i = 0; i < 4; i++) {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
      await Future.delayed(const Duration(milliseconds: 450));
    }
  }

  bool _pagesHooked = false;

  /// Follows the PageView position itself: _settledPage changes only when the
  /// pager has fully arrived on a page (position is a whole number). This is
  /// what lets the side column collapse AFTER the slide, never during it.
  /// AI-assisted (Claude).
  void _syncSettled() {
    if (!_pages.hasClients) return;
    final pos = _pages.position;
    if (!pos.hasPixels || !pos.hasContentDimensions) return;
    final p = _pages.page;
    if (p == null) return;
    final r = p.roundToDouble();
    if ((p - r).abs() > 0.001) return; // still sliding
    final settled = r.toInt();
    if (settled != _settledPage && mounted) {
      setState(() => _settledPage = settled);
    }
  }

  bool _onPagesScrollEnd(ScrollEndNotification n) {
    // only the horizontal PageView itself, not scrollables inside a page
    if (n.depth != 0 || !_pages.hasClients) return false;
    final settled = (_pages.page ?? _page.toDouble()).round();
    if (settled != _settledPage && mounted) {
      setState(() => _settledPage = settled);
    }
    return false;
  }

  void _go(int page) {
    if (page < 0 || page >= _pageCount) return;
    _pages.animateToPage(
      page,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  void _changeServings(int delta) {
    final next = (_servings + delta).clamp(1, 12);
    if (next == _servings) return;
    setState(() {
      _servings = next;
      _loadGuide(resetTimers: false); // only the ingredient amounts change
    });
  }

  /// Picks a size: [normal] in regular mode, [big] in messy-hands mode.
  double _s(double normal, double big) => _big ? big : normal;

  OutlinedBorder get _shape => _big
      ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))
      : const StadiumBorder();

  /// Offers the one-time messy-hands tour when the user starts cooking
  /// (first step page). It never shows again after the first time.
  void _maybeShowTour() {
    if (_tourChecked || _big) return;
    _tourChecked = true;
    maybeShowMessyHandsTour(context, onTry: () {
      if (mounted && !_big) _toggleBig();
    });
  }

  void _toggleBig() {
    final next = !_big;
    setState(() => _big = next);
    SystemChrome.setPreferredOrientations(
      next
          ? const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]
          // portraitUp only: iPhones do not support upside-down, and asking for it
          // made iOS reject the change ("None of the requested orientations are
          // supported"), leaving the app stuck sideways. AI-assisted (Claude).
          : const [DeviceOrientation.portraitUp],
    );
    HapticFeedback.mediumImpact();
  }

  String _fmt(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  ButtonStyle get _primary => FilledButton.styleFrom(
    backgroundColor: AppColors.good,
    foregroundColor: Colors.black87,
    shape: const StadiumBorder(),
    padding: const EdgeInsets.symmetric(vertical: 16),
  );

  // Huge, chunky buttons for the side panel in messy-hands mode.
  ButtonStyle get _bigPrimary => FilledButton.styleFrom(
    backgroundColor: AppColors.good,
    foregroundColor: Colors.black87,
    padding: const EdgeInsets.symmetric(horizontal: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
  );

  ButtonStyle get _bigSecondary => OutlinedButton.styleFrom(
    foregroundColor: Colors.black87,
    side: BorderSide(color: Colors.black.withOpacity(0.25), width: 2),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
  );

  ButtonStyle get _secondary => OutlinedButton.styleFrom(
    foregroundColor: Colors.black87,
    side: BorderSide(color: Colors.black.withOpacity(0.15)),
    shape: const StadiumBorder(),
    padding: const EdgeInsets.symmetric(vertical: 16),
  );

  @override
  Widget build(BuildContext context) {
    if (!_pagesHooked) {
      _pagesHooked = true;
      _pages.addListener(_syncSettled);
    }
    return Scaffold(
      body: SafeArea(
        // messy-hands mode: the Next/Back column keeps its own small margin
        // from the right edge instead of the big system inset
        right: !_big,
        child: _error != null || _guide == null
            ? _buildError()
            : Stack(
          children: [
            Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Padding(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    // AnimatedSize: the top bar shrinks away smoothly on the Done page
                    // instead of making the layout jump. AI-assisted (Claude).
                    AnimatedSize(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: _buildTopBar(),
                    ),
                    Expanded(
                      child: NotificationListener<ScrollEndNotification>(
                        onNotification: _onPagesScrollEnd,
                        child: PageView.builder(
                        key: _pageViewKey,
                        controller: _pages,
                        itemCount: _pageCount,
                        onPageChanged: (p) {
                          setState(() => _page = p);
                          // first step page = the user has started cooking
                          if (p >= 1 && p < _pageCount - 1) _maybeShowTour();
                        },
                        itemBuilder: (context, i) {
                          if (i == 0) return _buildIngredientsPage();
                          if (i == _pageCount - 1) return _buildDonePage();
                          return _buildStepPage(i - 1);
                        },
                      ),
                      ),
                    ),
                    _big ? _buildBottomRowBig() : _buildBottomBar(),
                  ],
                ),
              ),
            ),
            // Constant-width placeholder: the PageView never changes width, so
            // the slide to the Done page can't misalign. The real buttons are
            // drawn on top (below) and grow over the page area.
            _big ? const SizedBox(width: _navW) : const SizedBox.shrink(),
          ],
        ),
            if (_big)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: _buildNavColumn(),
              ),
          ],
        ),
      ),
    );
  }

  // ---------- top bar ----------

  /// The only small control in messy-hands mode: stop cooking / go back to
  /// the normal view. The dialog's own buttons are big again.
  Future<void> _showMenuBig() async {
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) {
        Widget btn(String label, String value, {bool primary = false}) {
          return Expanded(
            child: SizedBox(
              height: 64,
              child: primary
                  ? FilledButton(
                onPressed: () => Navigator.pop(ctx, value),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.good,
                  foregroundColor: Colors.black87,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22)),
                ),
                child: Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 18)),
              )
                  : OutlinedButton(
                onPressed: () => Navigator.pop(ctx, value),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.black87,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  side: BorderSide(
                      color: Colors.black.withOpacity(0.25), width: 2),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22)),
                ),
                child: Text(label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 18)),
              ),
            ),
          );
        }

        return Dialog(
          shape:
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_guide!.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    btn('Keep cooking', 'keep', primary: true),
                    const SizedBox(width: 12),
                    btn('Normal view', 'normal'),
                    const SizedBox(width: 12),
                    btn('Stop cooking', 'stop'),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (!mounted) return;
    if (action == 'normal') {
      _toggleBig();
    } else if (action == 'stop') {
      Navigator.pop(context, false);
    }
  }

  /// One segmented pill: green = where you are, grey = what's left.
  Widget _buildTopBarBig() {
    // On the Done page the green "Done" bar and the three dots are removed
    // (the page has its own buttons). AI-assisted (Claude).
    if (_page == _pageCount - 1) return const SizedBox.shrink();
    final fraction = (_page / (_pageCount - 1)).clamp(0.0, 1.0);
    final onSteps = _page > 0 && _page < _pageCount - 1;
    final left = onSteps ? _stepCount - _page : 0;
    final doneLabel = _page == 0
        ? 'Ingredients'
        : (_page == _pageCount - 1 ? 'Done' : 'Step $_page');
    final restLabel = _page == 0
        ? '$_stepCount steps'
        : (_page == _pageCount - 1
        ? ''
        : (left == 0 ? 'Last step' : '$left left'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 0, 0),
      child: SizedBox(
        height: 44,
        child: LayoutBuilder(
          builder: (context, c) {
            // the green part never gets too small for its label
            // The menu button (48 px) sits at the right end of the same Row, so the
            // green part must leave room for it. On the Done page the bar was 100%
            // wide and overflowed by 48 px (the glitch after the last step).
            // Fix written with AI assistance (Claude).
            final maxGreen = c.maxWidth - 48;
            final target =
            (fraction * c.maxWidth).clamp(c.maxWidth * 0.3, maxGreen);
            return Container(
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.08),
                borderRadius: BorderRadius.circular(22),
              ),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: target),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (context, w, _) => Row(
                  children: [
                    Container(
                      width: w,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.good,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Text(doneLabel,
                          maxLines: 1,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(restLabel,
                            maxLines: 1,
                            style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                color: Colors.black45)),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.more_horiz_rounded,
                          color: Colors.black54),
                      iconSize: 26,
                      padding: EdgeInsets.zero,
                      constraints:
                      const BoxConstraints.tightFor(width: 48, height: 44),
                      tooltip: 'Menu',
                      onPressed: _showMenuBig,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    if (_big) return _buildTopBarBig();
    final guide = _guide!;
    final fraction = _page / (_pageCount - 1);
    final pageLabel = _page == 0
        ? 'Ingredients'
        : (_page == _pageCount - 1 ? 'Done' : 'Step $_page of $_stepCount');
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 20, 0),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.black87),
                iconSize: _s(24, 36),
                padding: EdgeInsets.all(_s(8, 14)),
                tooltip: 'Close',
                onPressed: () => Navigator.pop(context, false),
              ),
              Expanded(
                child: Text(
                  guide.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3),
                ),
              ),
              BlurSwitcher(
                valueKey: pageLabel,
                blur: 5,
                slide: 0.5,
                alignment: Alignment.centerRight,
                child: Text(
                  pageLabel,
                  style: TextStyle(color: Colors.black54, fontSize: _s(12, 17)),
                ),
              ),
              IconButton(
                icon: Icon(_big
                    ? Icons.stay_current_portrait_rounded
                    : Icons.screen_rotation_rounded),
                color: Colors.black87,
                iconSize: _s(24, 36),
                padding: EdgeInsets.all(_s(8, 14)),
                tooltip: _big ? 'Back to normal view' : 'Messy hands mode',
                onPressed: _toggleBig,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: fraction),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: 6,
                  backgroundColor: Colors.black.withOpacity(0.08),
                  valueColor: const AlwaysStoppedAnimation(AppColors.good),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- page 0: ingredients ----------

  Widget _buildIngredientsPageBig() {
    final guide = _guide!;
    final items = guide.ingredients;
    final rows = <Widget>[];
    for (int i = 0; i < items.length; i += 2) {
      rows.add(Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _ingredientRow(i, items[i])),
          const SizedBox(width: 12),
          Expanded(
            child: i + 1 < items.length
                ? _ingredientRow(i + 1, items[i + 1])
                : const SizedBox.shrink(),
          ),
        ],
      ));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 0, 16),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Get everything ready',
                      style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5)),
                  const SizedBox(height: 4),
                  Text(
                    '${guide.cuisine} · about ${guide.minutes} min',
                    style:
                    const TextStyle(color: Colors.black54, fontSize: 16),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.good.withOpacity(0.22),
                    AppColors.protein.withOpacity(0.10),
                  ],
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline_rounded),
                    iconSize: 44,
                    color: Colors.black87,
                    onPressed: _servings > 1 ? () => _changeServings(-1) : null,
                  ),
                  SizedBox(
                    width: 44,
                    child: AnimatedNumberText(
                      value: _servings,
                      style: const TextStyle(
                          fontSize: 34, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline_rounded),
                    iconSize: 44,
                    color: Colors.black87,
                    onPressed: _servings < 12 ? () => _changeServings(1) : null,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Text('Tick things off as you gather them',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
        const SizedBox(height: 10),
        ...rows,
      ],
    );
  }

  Widget _buildIngredientsPage() {
    if (_big) return _buildIngredientsPageBig();
    final guide = _guide!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      children: [
        const _Animated(
          index: 0,
          child: Text('Get everything ready',
              style: TextStyle(
                  fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
        ),
        const SizedBox(height: 8),
        _Animated(
          index: 1,
          child: Text(
            '${guide.cuisine} · about ${guide.minutes} min · ${guide.tools}',
            style: const TextStyle(color: Colors.black54, fontSize: 14),
          ),
        ),
        const SizedBox(height: 20),
        _Animated(
          index: 2,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: _s(10, 14)),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.good.withOpacity(0.22),
                  AppColors.protein.withOpacity(0.10),
                ],
              ),
              border: Border.all(color: Colors.white.withOpacity(0.08)),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Cooking for',
                      style:
                      TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ),
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                  iconSize: _s(24, 42),
                  color: Colors.black87,
                  onPressed: _servings > 1 ? () => _changeServings(-1) : null,
                ),
                SizedBox(
                  width: _s(28, 48),
                  child: AnimatedNumberText(
                    value: _servings,
                    style: TextStyle(
                        fontSize: _s(22, 34), fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline_rounded),
                  iconSize: _s(24, 42),
                  color: Colors.black87,
                  onPressed: _servings < 12 ? () => _changeServings(1) : null,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _Animated(index: 3, child: _modeTile()),
        const SizedBox(height: 22),
        const _Animated(
          index: 3,
          child: Text('Tick things off as you gather them',
              style: TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 15.5)),
        ),
        const SizedBox(height: 10),
        for (int i = 0; i < guide.ingredients.length; i++)
          _Animated(
            index: 4 + i,
            child: _ingredientRow(i, guide.ingredients[i]),
          ),
      ],
    );
  }

  /// Tappable tile that turns messy-hands mode on (or back off).
  Widget _modeTile() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _toggleBig,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: _s(14, 22)),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.black.withOpacity(0.06)),
          ),
          child: Row(
            children: [
              Icon(
                _big
                    ? Icons.stay_current_portrait_rounded
                    : Icons.screen_rotation_rounded,
                size: _s(26, 36),
                color: Colors.black87,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _big ? 'Back to normal view' : 'Messy hands mode',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: _s(15.5, 21)),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _big
                          ? 'Portrait screen, regular buttons'
                          : 'Sideways screen with huge buttons for oily or wet hands',
                      style: TextStyle(
                          color: Colors.black54, fontSize: _s(12.5, 16)),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.black45),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ingredientRow(int index, CookIngredient ing) {
    final checked = _checked.contains(index);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() {
            checked ? _checked.remove(index) : _checked.add(index);
          }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: EdgeInsets.symmetric(vertical: _s(12, 16), horizontal: 14),
            decoration: BoxDecoration(
              color: checked ? AppColors.good.withOpacity(0.10) : AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: checked
                    ? AppColors.good.withOpacity(0.4)
                    : Colors.black.withOpacity(0.06),
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: _s(30, 40),
                  height: _s(30, 40),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: checked
                        ? AppColors.good
                        : Colors.black.withOpacity(0.06),
                  ),
                  child: BlurSwitcher(
                    valueKey: checked,
                    blur: 5,
                    slide: 0.6,
                    child: checked
                        ? Icon(Icons.check_rounded,
                        size: _s(18, 28), color: Colors.black87)
                        : const SizedBox(width: 18, height: 18),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 260),
                    style: TextStyle(
                      fontSize: _s(16, 20),
                      fontWeight: FontWeight.w600,
                      decoration: checked ? TextDecoration.lineThrough : null,
                      color: checked ? Colors.black54 : Colors.black,
                    ),
                    child: Text(_cap(ing.name)),
                  ),
                ),
                AnimatedNumberText(
                  value: ing.grams,
                  suffix: ' g',
                  alignment: Alignment.centerRight,
                  style: TextStyle(color: Colors.black54, fontSize: _s(14.5, 18)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- pages 1..n: one cooking step ----------

  Widget _buildStepPage(int stepIndex) {
    if (_big) return _buildStepPageBig(stepIndex);
    final step = _guide!.steps[stepIndex];
    final timer = _timers[stepIndex];
    return ListView(
      padding: EdgeInsets.fromLTRB(_s(22, 28), _s(32, 16), _s(22, 28), 24),
      children: [
        _Animated(
          index: 0,
          child: Text(
            'STEP ${stepIndex + 1}',
            style: TextStyle(
                fontSize: _s(13, 18),
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: Colors.black45),
          ),
        ),
        SizedBox(height: _s(14, 10)),
        _Animated(
          index: 1,
          child: Text(
            step.text,
            style: TextStyle(
                fontSize: _s(28, 36),
                fontWeight: FontWeight.w800,
                height: 1.3,
                letterSpacing: -0.4),
          ),
        ),
        if (timer != null) ...[
          SizedBox(height: _s(32, 20)),
          _Animated(index: 2, child: _buildTimerCard(timer)),
        ],
      ],
    );
  }

  Widget _buildTimerCard(_StepTimer t) {
    final progress = t.total == 0 ? 0.0 : t.remaining / t.total;
    final done = t.finished;
    final ringSize = _s(180, 150);

    final ring = SizedBox(
      width: ringSize,
      height: ringSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: ringSize,
            height: ringSize,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: done ? 1.0 : progress),
              duration: const Duration(milliseconds: 1000),
              curve: Curves.linear,
              builder: (context, value, _) => CircularProgressIndicator(
                value: value,
                strokeWidth: 12,
                strokeCap: StrokeCap.round,
                backgroundColor: Colors.black.withOpacity(0.10),
                valueColor: const AlwaysStoppedAnimation(AppColors.good),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BlurSwitcher(
                valueKey: done,
                blur: 5,
                slide: 0.3,
                child: done
                    ? Text(
                  "Time's up!",
                  style: TextStyle(
                    fontSize: _s(26, 22),
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                )
                // each digit animates on its own
                    : AnimatedDigits(
                  text: _fmt(t.remaining),
                  style: TextStyle(
                    fontSize: _s(40, 34),
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
              ),
              BlurSwitcher(
                valueKey: !done && t.running,
                blur: 4,
                child: (!done && t.running)
                    ? const Text('running',
                    style: TextStyle(color: Colors.black54, fontSize: 12))
                    : const SizedBox(height: 14),
              ),
            ],
          ),
        ],
      ),
    );

    final startBtn = FilledButton.icon(
      onPressed: () => setState(() => t.running = !t.running),
      icon: Icon(
        t.running ? Icons.pause_rounded : Icons.play_arrow_rounded,
        size: _s(24, 34),
      ),
      label: Text(
        t.running
            ? 'Pause'
            : (t.remaining == t.total ? 'Start timer' : 'Resume'),
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: _s(14, 22)),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.good,
        foregroundColor: Colors.black87,
        shape: _shape,
        padding: EdgeInsets.symmetric(
            horizontal: _s(20, 28), vertical: _s(12, 22)),
      ),
    );

    final resetBtn = OutlinedButton(
      onPressed: () => setState(() {
        t.running = false;
        t.remaining = t.total;
      }),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.black87,
        side: BorderSide(
            color: Colors.black.withOpacity(0.15), width: _s(1, 2)),
        shape: _shape,
        padding: EdgeInsets.symmetric(
            horizontal: _s(20, 28), vertical: _s(12, 22)),
      ),
      child: Text('Reset',
          style: TextStyle(
              fontSize: _s(14, 22),
              fontWeight: _big ? FontWeight.w700 : FontWeight.w400)),
    );

    final Widget content = Column(
      children: [
        ring,
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (!done) startBtn,
            if (!done) const SizedBox(width: 12),
            resetBtn,
          ],
        ),
      ],
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: EdgeInsets.all(_s(22, 18)),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: done ? AppColors.good.withOpacity(0.14) : null,
        gradient: done
            ? null
            : LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.good.withOpacity(0.22),
            AppColors.protein.withOpacity(0.10),
          ],
        ),
        border: Border.all(
          color: done
              ? AppColors.good.withOpacity(0.5)
              : Colors.white.withOpacity(0.08),
        ),
      ),
      child: content,
    );
  }

  // ---------- messy-hands mode: step page ----------

  /// Just the instruction. It auto-shrinks to always fit and never scrolls.
  /// (Back + the timer sit in the bottom row, see _buildBottomRowBig.)
  Widget _buildStepPageBig(int stepIndex) {
    final step = _guide!.steps[stepIndex];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 0, 6),
      child: LayoutBuilder(
        builder: (context, c) => Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: c.maxWidth,
              child: Text(
                step.text,
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  letterSpacing: -0.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _bandH() =>
      (MediaQuery.of(context).size.height * 0.29).clamp(88.0, 132.0);

  /// Bottom of the left column: the timer band (only on steps that have one).
  /// On steps without a timer it slides away and the text gets the space.
  Widget _buildBottomRowBig() {
    final onSteps = _page > 0 && _page < _pageCount - 1;
    final timer = onSteps ? _timers[_page - 1] : null;
    final bandH = _bandH();
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: timer == null
          ? const SizedBox(width: double.infinity)
          : Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 0, 12),
        child: SizedBox(
          height: bandH,
          child: KeyedSubtree(
            key: ValueKey(_page),
            child: _buildTimerBand(timer, bandH),
          ),
        ),
      ),
    );
  }

  /// The whole band is one giant button: tap anywhere to start / pause.
  /// A green fill drains from right to left as the time runs down.
  Widget _buildTimerBand(_StepTimer t, double h) {
    final done = t.finished;
    final progress = t.total == 0 ? 0.0 : t.remaining / t.total;
    final started = t.remaining != t.total;

    void toggle() {
      HapticFeedback.lightImpact();
      setState(() {
        if (done) {
          t.remaining = t.total;
          t.running = false;
        } else {
          t.running = !t.running;
        }
      });
    }

    final hint = done
        ? 'Tap to restart'
        : (t.running
        ? 'Tap to pause'
        : (started ? 'Tap to resume' : 'Tap to start'));
    final icon = done
        ? Icons.replay_rounded
        : (t.running ? Icons.pause_rounded : Icons.play_arrow_rounded);

    final band = ClipRRect(
      borderRadius: BorderRadius.circular(32),
      child: Stack(
        children: [
          Positioned.fill(
            child: ColoredBox(color: AppColors.good.withOpacity(0.14)),
          ),
          Positioned.fill(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: done ? 1.0 : progress),
              duration: const Duration(milliseconds: 1000),
              curve: Curves.linear,
              builder: (context, v, _) => Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: v.clamp(0.0, 1.0),
                  heightFactor: 1,
                  child: ColoredBox(
                    color: AppColors.good.withOpacity(done ? 0.55 : 0.38),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: toggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  child: Row(
                    children: [
                      Icon(icon, size: h * 0.5, color: Colors.black87),
                      const SizedBox(width: 14),
                      BlurSwitcher(
                        valueKey: done,
                        blur: 5,
                        slide: 0.3,
                        child: done
                            ? Text("Time's up!",
                            style: TextStyle(
                                fontSize: h * 0.4,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5))
                            : AnimatedDigits(
                          text: _fmt(t.remaining),
                          style: TextStyle(
                              fontSize: h * 0.55,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1),
                        ),
                      ),
                      const Spacer(),
                      Flexible(
                        child: Text(
                          hint,
                          textAlign: TextAlign.end,
                          maxLines: 2,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: band),
        // Reset only shows while paused (not while running, not when finished).
        if (!done && started && !t.running) ...[
          const SizedBox(width: 10),
          SizedBox(
            width: h,
            child: OutlinedButton(
              onPressed: () => setState(() {
                t.running = false;
                t.remaining = t.total;
              }),
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                foregroundColor: Colors.black87,
                side:
                BorderSide(color: Colors.black.withOpacity(0.25), width: 2),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(32)),
              ),
              child: const Icon(Icons.replay_rounded, size: 34),
            ),
          ),
        ],
      ],
    );
  }

  // ---------- last page ----------

  Widget _buildDonePageBig() {
    final s = widget.suggestion;
    return Padding(
      // right side stays free: the Finish button grows into the buttons there
      padding: EdgeInsets.fromLTRB(20, 14, _expandedNavW - _navW, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        color: AppColors.good, size: 56),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Enjoy your meal!',
                              style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5)),
                          Text('One serving of ${s.description}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.black54, fontSize: 15)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: Colors.black.withOpacity(0.06)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _macro('${s.calories.round()}', 'kcal', Colors.black87),
                      _macro('${s.proteinG.round()}g', 'protein', AppColors.protein),
                      _macro('${s.carbsG.round()}g', 'carbs', AppColors.carbs),
                      _macro('${s.fatG.round()}g', 'fat', AppColors.fat),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDonePage() {
    if (_big) return _buildDonePageBig();
    final s = widget.suggestion;
    return ListView(
      padding: EdgeInsets.fromLTRB(22, _s(44, 18), 22, 24),
      children: [
        _Animated(
          index: 0,
          child: Icon(Icons.check_circle_rounded,
              color: AppColors.good, size: _s(76, 56)),
        ),
        const SizedBox(height: 20),
        const _Animated(
          index: 1,
          child: Center(
            child: Text('Enjoy your meal!',
                style: TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5)),
          ),
        ),
        const SizedBox(height: 10),
        _Animated(
          index: 2,
          child: Center(
            child: Text(
              'One serving of ${s.description}',
              style: const TextStyle(color: Colors.black54, fontSize: 15),
              textAlign: TextAlign.center,
            ),
          ),
        ),
        const SizedBox(height: 26),
        _Animated(
          index: 3,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.black.withOpacity(0.06)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _macro('${s.calories.round()}', 'kcal', Colors.black87),
                _macro('${s.proteinG.round()}g', 'protein', AppColors.protein),
                _macro('${s.carbsG.round()}g', 'carbs', AppColors.carbs),
                _macro('${s.fatG.round()}g', 'fat', AppColors.fat),
              ],
            ),
          ),
        ),
        const SizedBox(height: 26),
        _Animated(
          index: 4,
          child: FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: _primary,
            child: Text('Log this meal',
                style: TextStyle(
                    fontWeight: FontWeight.w800, fontSize: _s(15, 24))),
          ),
        ),
        const SizedBox(height: 10),
        _Animated(
          index: 5,
          child: TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              foregroundColor: Colors.black54,
              padding: EdgeInsets.symmetric(vertical: _s(8, 22)),
            ),
            child: Text('Close without logging',
                style: TextStyle(fontSize: _s(14, 20))),
          ),
        ),
      ],
    );
  }

  Widget _macro(String value, String label, Color color) {
    return Column(
      children: [
        Text(value,
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: color)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(color: Colors.black45, fontSize: 11)),
      ],
    );
  }

  // ---------- bottom navigation ----------

  Widget _buildBottomBar() {
    final last = _page == _pageCount - 1;
    final label =
    _page == 0 ? 'Start cooking' : (_page >= _pageCount - 2 ? 'Finish' : 'Next');
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Colors.black.withOpacity(0.06))),
      ),
      child: Row(
        children: [
          if (_page > 0)
            Expanded(
              flex: 2,
              child: OutlinedButton(
                onPressed: () => _go(_page - 1),
                style: _secondary,
                child: const Text('Back'),
              ),
            ),
          if (_page > 0) const SizedBox(width: 12),
          if (!last)
            Expanded(
              flex: 3,
              child: FilledButton(
                onPressed: () => _go(_page + 1),
                style: _primary,
                child: BlurSwitcher(
                  valueKey: label,
                  blur: 5,
                  slide: 0.5,
                  child: Text(label,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Messy-hands mode right column: Next (big, on top) and Back (below it, as
  /// tall as the timer band). Hidden on the last page, which has its own buttons.
  /// Keeps a small margin from the right edge, not the big system inset.
  static const double _navW = 196;

  /// Width of the button column on the Done page (Finish grows into this).
  double get _expandedNavW => MediaQuery.of(context).size.width * 0.42;

  /// Messy-hands mode right column. On steps: Next (big) and Back. On the Done
  /// page the SAME two buttons grow wider and change into "Log this meal" and
  /// "Close without logging", so the Finish button transitions into the bigger
  /// button instead of the layout jumping. AI-assisted (Claude).
  Widget _buildNavColumn() {
    final last = _page == _pageCount - 1;
    final showBack = _page > 0;
    final label = _page == 0
        ? 'Start cooking'
        : (_page >= _pageCount - 2 ? 'Finish' : 'Next');
    const dur = Duration(milliseconds: 380);
    return AnimatedContainer(
      duration: dur,
      curve: Curves.easeOutCubic,
      width: last ? _expandedNavW : _navW,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 24, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: FilledButton(
                onPressed: last
                    ? () => Navigator.pop(context, true)
                    : () => _go(_page + 1),
                style: _bigPrimary,
                // same blur + slide change animation as the old Start/Next button
                child: BlurSwitcher(
                  valueKey: last ? 'log' : label,
                  blur: 5,
                  slide: 0.5,
                  child: last
                      ? const Text('Log this meal',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 26))
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.arrow_forward_rounded, size: 56),
                            const SizedBox(height: 8),
                            Text(label,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 24)),
                          ],
                        ),
                ),
              ),
            ),
            if (showBack) ...[
              const SizedBox(height: 14),
              AnimatedContainer(
                duration: dur,
                curve: Curves.easeOutCubic,
                height: last ? _bandH() * 1.4 : _bandH(),
                child: OutlinedButton(
                  onPressed: last
                      ? () => Navigator.pop(context, false)
                      : () => _go(_page - 1),
                  style: _bigSecondary,
                  child: BlurSwitcher(
                    valueKey: last ? 'close' : 'back',
                    blur: 5,
                    slide: 0.5,
                    child: last
                        ? const Text('Close without logging',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 20))
                        : const Icon(Icons.arrow_back_rounded, size: 48),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error ?? 'Something went wrong',
                style: const TextStyle(fontSize: 15),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Staggered blur + fade + slide-up entrance (see widgets/blur_motion.dart).
class _Animated extends StatelessWidget {
  final int index;
  final Widget child;
  const _Animated({super.key, required this.index, required this.child});

  @override
  Widget build(BuildContext context) {
    return BlurFadeSlide(
      delay: Duration(milliseconds: 70 * index.clamp(0, 10)),
      child: child,
    );
  }
}