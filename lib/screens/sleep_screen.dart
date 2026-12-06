import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../models/models.dart';
import '../services/db_service.dart';
import '../services/prefs_service.dart';
import '../widgets/blur_animations.dart';

// ===========================================================================
// Config
// ===========================================================================

/// Stored in app_kv while the user is in sleeping mode.
const _kPendingBed = 'sleep_pending_bed';

/// The night screen is offered from 20:00 until 05:00.
const _nightStartHour = 20;
const _nightEndHour = 5;

/// Sessions shorter than this are treated as accidental taps.
const _minSessionMinutes = 30;

/// Ring goal and "healthy" threshold (hours).
/// Loaded from Settings in _SleepScreenState._load.
double _goalHours = 8.0;
const _healthyHours = 7.0;

// ===========================================================================
// Palette + helpers
// ===========================================================================

class _P {
  // Night
  static const navyTop = Color(0xFF2B3785);
  static const navyMid = Color(0xFF172056);
  static const navyBottom = Color(0xFF0A0D1F);
  static const moonLight = Color(0xFFFFFFFF);
  static const moonShade = Color(0xFFB4BEF0);

  // Day
  static const dayBg = Color(0xFFF3F5FD);
  static const line = Color(0xFFE3E8F8);
  static const ink = Color(0xFF141A3A);
  static const inkSoft = Color(0xFF6A7194);
  static const accent = Color(0xFF3D4CC0);

  // Quality
  static const green = Color(0xFF3F9142);
  static const yellow = Color(0xFFDDB53A);
  static const red = Color(0xFFB7342A);
  static const empty = Color(0xFFE1E5F3);
}

/// Hours slept -> grid color. Thresholds live here.
Color _colorForHours(double? h) {
  if (h == null) return _P.empty;
  if (h >= 7) return _P.green;
  if (h >= 6) return _P.yellow;
  return _P.red;
}

/// Lighter versions for use on the dark hero card.
Color _ringColorForHours(double h) {
  if (h >= 7) return const Color(0xFF7BE0A0);
  if (h >= 6) return const Color(0xFFF2D26B);
  return const Color(0xFFFF8A7A);
}

/// Hours slept -> the 1..5 quality stored on SleepLog.
int _qualityForHours(double h) {
  if (h >= 8) return 5;
  if (h >= 7) return 4;
  if (h >= 6) return 3;
  if (h >= 5) return 2;
  return 1;
}

String _qualityLabel(int q) {
  switch (q) {
    case 1:
      return 'Poor';
    case 2:
      return 'Rough';
    case 3:
      return 'Okay';
    case 4:
      return 'Good';
    default:
      return 'Excellent';
  }
}

String _fmtDur(Duration d) =>
    '${d.inHours}h ${(d.inMinutes % 60).toString().padLeft(2, '0')}m';
String _fmtHours(double h) => _fmtDur(Duration(minutes: (h * 60).round()));
String _dayKey(DateTime d) => '${d.year}-${d.month}-${d.day}';
String _hm(DateTime d) => DateFormat.Hm().format(d);
double _hoursOf(SleepLog l) => l.duration.inMinutes / 60;

/// Blur + fade + slide entrance with a delay (ms).
Widget _in(int ms, Widget child, {double maxBlur = 12, double slide = 0.25}) =>
    BlurFadeIn(
      delay: Duration(milliseconds: ms),
      maxBlur: maxBlur,
      slide: slide,
      child: child,
    );

enum _SleepView { night, sleeping, day }

// ===========================================================================
// Screen (state + logic)
// ===========================================================================

class SleepScreen extends StatefulWidget {
  const SleepScreen({super.key});

  @override
  State<SleepScreen> createState() => _SleepScreenState();
}

class _SleepScreenState extends State<SleepScreen> with WidgetsBindingObserver {
  List<SleepLog> _logs = []; // oldest -> newest
  DateTime? _pendingBed;
  double _caloriesToday = 0;
  int _waterMlToday = 0;
  String _userName = '';
  bool _loading = true;
  bool _busy = false;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    // Re-evaluates the view (e.g. when 20:00 hits) and refreshes the timer.
    _ticker = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  // ---------- data ----------

  /// Monday of the week 4 weeks ago -> a 5 x 7 grid that ends with this week.
  static DateTime gridStart(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final monday =
    DateTime(today.year, today.month, today.day - (today.weekday - 1));
    return DateTime(monday.year, monday.month, monday.day - 28);
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final db = DbService.instance;

    final logs = await db.sleepSince(gridStart(now));
    logs.sort((a, b) => a.date.compareTo(b.date));

    final pendingRaw = await db.getKv(_kPendingBed);
    final food = await db.foodForDay(now);
    final water = await db.waterForDay(now);
    final goals = await PrefsService.instance.getGoals();
    final name = await PrefsService.instance.getUserName();

    if (!mounted) return;
    _goalHours = goals.sleepHours;
    setState(() {
      _userName = name;
      _logs = logs;
      _pendingBed = pendingRaw == null ? null : DateTime.tryParse(pendingRaw);
      _caloriesToday = food.fold<double>(0, (s, f) => s + f.calories);
      _waterMlToday = water.fold<int>(0, (s, w) => s + w.amountMl);
      _loading = false;
    });
  }

  _SleepView get _view {
    if (_pendingBed != null) return _SleepView.sleeping;

    final now = DateTime.now();
    final isNight = now.hour >= _nightStartHour || now.hour < _nightEndHour;

    DateTime? lastWake;
    for (final l in _logs) {
      if (lastWake == null || l.wakeTime.isAfter(lastWake)) lastWake = l.wakeTime;
    }
    final wokeRecently =
        lastWake != null && now.difference(lastWake) < const Duration(hours: 6);

    return (isNight && !wokeRecently) ? _SleepView.night : _SleepView.day;
  }

  // ---------- actions ----------

  Future<void> _startSleep() async {
    if (_busy) return;
    _busy = true;
    try {
      final now = DateTime.now();
      await DbService.instance.setKv(_kPendingBed, now.toIso8601String());
      HapticFeedback.mediumImpact();
      if (mounted) setState(() => _pendingBed = now);
    } finally {
      _busy = false;
    }
  }

  /// Saves a session. One log per day (keyed by wake date): the longest sleep wins.
  /// Returns false if a longer sleep already exists for that day.
  Future<bool> _saveSleep(DateTime bed, DateTime wake) async {
    final db = DbService.instance;
    final day = DateTime(wake.year, wake.month, wake.day);
    final duration = wake.difference(bed);
    final quality = _qualityForHours(duration.inMinutes / 60);
    final existing = await db.sleepForDate(day);

    if (existing == null) {
      await db.insertSleep(
          SleepLog(date: day, bedTime: bed, wakeTime: wake, quality: quality));
      return true;
    }
    if (duration > existing.duration) {
      await db.updateSleep(SleepLog(
        id: existing.id,
        date: day,
        bedTime: bed,
        wakeTime: wake,
        quality: quality,
      ));
      return true;
    }
    return false;
  }

  Future<void> _wakeUp() async {
    final bed = _pendingBed;
    if (bed == null || _busy) return;
    _busy = true;
    try {
      final now = DateTime.now();
      final duration = now.difference(bed);

      if (duration.inMinutes < _minSessionMinutes) {
        final discard = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('That was quick'),
            content: Text(
              'You have only been in sleeping mode for ${duration.inMinutes} min. '
                  'Discard this session?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Keep sleeping'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Discard'),
              ),
            ],
          ),
        );
        if (discard == true) {
          await DbService.instance.deleteKv(_kPendingBed);
          await _load();
        }
        return;
      }

      await _saveSleep(bed, now);

      await DbService.instance.deleteKv(_kPendingBed);
      HapticFeedback.mediumImpact();
      await _load(); // view flips to the day screen -> cross-fade
    } finally {
      _busy = false;
    }
  }

  /// Manually add a night after the fact. [forDay] pre-fills the wake date.
  Future<void> _addSleep([DateTime? forDay]) async {
    final now = DateTime.now();
    final target =
    forDay == null ? now : DateTime(forDay.year, forDay.month, forDay.day, 7);
    final initialWake = target.isAfter(now) ? now : target;

    final result = await showModalBottomSheet<List<DateTime>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SleepEntrySheet(
        initialWake: initialWake,
        firstDate: gridStart(now),
      ),
    );
    if (result == null) return;

    final saved = await _saveSleep(result[0], result[1]);
    await _load();
    if (!mounted) return;
    if (!saved) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('A longer sleep is already logged for that day.')),
      );
    }
  }

  Future<void> _cancelSession() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel sleeping mode?'),
        content: const Text('Nothing will be saved for this session.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep sleeping'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel session'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await DbService.instance.deleteKv(_kPendingBed);
      await _load();
    }
  }

  Future<void> _deleteLog(SleepLog s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this night?'),
        content: Text('Remove the sleep log for ${DateFormat.MMMd().format(s.date)}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await DbService.instance.deleteSleep(s.id);
      await _load();
    }
  }

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: _P.dayBg,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final view = _view;
    final dark = view != _SleepView.day;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: dark ? _P.navyBottom : _P.dayBg,
        body: AnimatedSwitcher(
          duration: const Duration(milliseconds: 900),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) =>
              FadeTransition(opacity: animation, child: child),
          layoutBuilder: (current, previous) => Stack(
            fit: StackFit.expand,
            children: [...previous, if (current != null) current],
          ),
          child: dark
              ? _NightView(
            key: const ValueKey('dark'),
            userName: _userName,
            sleeping: view == _SleepView.sleeping,
            pendingBed: _pendingBed,
            caloriesToday: _caloriesToday,
            waterMlToday: _waterMlToday,
            onStart: _startSleep,
            onWake: _wakeUp,
            onCancel: _cancelSession,
          )
              : _DayView(
            key: const ValueKey('day'),
            logs: _logs,
            onDelete: _deleteLog,
            onStart: _startSleep, // sleep mode any time
            onAdd: _addSleep, // add a night later
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// SCREEN 1: night / sleeping
// ===========================================================================

class _Star {
  _Star(this.dx, this.dy, this.r, this.phase, this.freq);
  final double dx, dy, r, phase;
  final int freq;
}

class _NightView extends StatefulWidget {
  const _NightView({
    super.key,
    required this.userName,
    required this.sleeping,
    required this.pendingBed,
    required this.caloriesToday,
    required this.waterMlToday,
    required this.onStart,
    required this.onWake,
    required this.onCancel,
  });

  final String userName;
  final bool sleeping;
  final DateTime? pendingBed;
  final double caloriesToday;
  final int waterMlToday;
  final VoidCallback onStart;
  final VoidCallback onWake;
  final VoidCallback onCancel;

  @override
  State<_NightView> createState() => _NightViewState();
}

class _NightViewState extends State<_NightView> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
  AnimationController(vsync: this, duration: const Duration(seconds: 8));

  late final List<_Star> _stars = () {
    final rnd = math.Random(11);
    return List.generate(
      70,
          (_) => _Star(
        rnd.nextDouble(),
        math.pow(rnd.nextDouble(), 1.3).toDouble() * 0.85,
        0.6 + rnd.nextDouble() * 1.3,
        rnd.nextDouble(),
        1 + rnd.nextInt(3),
      ),
    );
  }();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _c.stop();
      _c.value = 0.25;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  TextStyle get _body => TextStyle(
    color: Colors.white.withOpacity(0.72),
    fontSize: 17,
    height: 1.45,
  );

  @override
  Widget build(BuildContext context) {
    final sleeping = widget.sleeping;

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_P.navyTop, _P.navyMid, _P.navyBottom],
          stops: [0.0, 0.5, 1.0],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, __) => CustomPaint(painter: _StarsPainter(_stars, _c.value)),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 20, 28, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _in(
                    0,
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'Sleep',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 38,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1,
                          ),
                        ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            DateFormat('EEE, MMM d').format(DateTime.now()),
                            style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: _in(
                      120,
                      LayoutBuilder(
                        builder: (context, box) {
                          final side = math.min(math.min(box.maxWidth, box.maxHeight), 300.0);
                          return Center(child: _scene(side < 140 ? 140 : side));
                        },
                      ),
                      maxBlur: 16,
                      slide: 0.1,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 500),
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.bottomLeft,
                      children: [...previous, if (current != null) current],
                    ),
                    child: sleeping ? _sleepingText() : _nightText(),
                  ),
                  const SizedBox(height: 22),
                  _in(
                    420,
                    _PillButton(
                      icon: sleeping ? Icons.wb_sunny_rounded : Icons.bedtime_rounded,
                      label: sleeping ? 'I just woke up' : 'Start Sleeping Mode',
                      onPressed: sleeping ? widget.onWake : widget.onStart,
                    ),
                  ),
                  SizedBox(
                    height: 44,
                    child: Center(
                      child: sleeping
                          ? TextButton(
                        onPressed: widget.onCancel,
                        child: Text(
                          'Started by mistake?',
                          style: TextStyle(color: Colors.white.withOpacity(0.55)),
                        ),
                      )
                          : null,
                    ),
                  ),
                  SizedBox(height: 70,)
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- moon + floating Zs ----

  Widget _scene(double side) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final breathe = 1 + 0.025 * math.sin(2 * math.pi * t);

        Widget z(int i) {
          final p = (t + i / 3) % 1.0;
          final opacity = math.sin(math.pi * p).clamp(0.0, 1.0).toDouble();
          final x = side * (0.56 + 0.07 * i + 0.05 * p);
          final y = side * (0.34 - 0.06 * i) - p * side * 0.13;
          return Positioned(
            left: x,
            top: y,
            child: Opacity(
              opacity: opacity * 0.9,
              child: Transform.scale(
                scale: 0.7 + 0.5 * p,
                child: Text(
                  'Z',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: side * 0.11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          );
        }

        return SizedBox(
          width: side,
          height: side,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Transform.scale(
                  scale: breathe,
                  child: const CustomPaint(painter: _MoonPainter()),
                ),
              ),
              z(0),
              z(1),
              z(2),
            ],
          ),
        );
      },
    );
  }

  // ---- copy ----

  Widget _chip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.white.withOpacity(0.75)),
          const SizedBox(width: 6),
          BlurTextSwitcher(
            text: label,
            animateInitial: false,
            maxBlur: 6,
            stagger: const Duration(milliseconds: 35),
            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _nightText() {
    final kcal = NumberFormat.decimalPattern().format(widget.caloriesToday.round());
    final litres = NumberFormat('0.0').format(widget.waterMlToday / 1000);
    final hasData = widget.caloriesToday > 0 || widget.waterMlToday > 0;
    final hour = DateTime.now().hour;
    final greeting = hour < _nightEndHour ? 'Up late' : 'Good evening';
    final wakeAt = DateTime.now().add(const Duration(hours: 8));

    return SizedBox(
      key: const ValueKey('night-text'),
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _in(
            200,
            Text(
              widget.userName.isEmpty ? greeting : '$greeting, ${widget.userName}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
          ),
          if (hasData) ...[
            const SizedBox(height: 12),
            _in(
              280,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _chip(Icons.restaurant_rounded, '$kcal kcal'),
                  _chip(Icons.water_drop_rounded, '$litres L water'),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          _in(
            360,
            Text(
              hasData
                  ? 'Nice work today. Rest is where your body builds and recovers, so it is time to wind down.'
                  : 'Time to wind down. Rest is where your body builds and recovers.',
              style: _body,
            ),
          ),
          const SizedBox(height: 8),
          _in(
            440,
            BlurTextSwitcher(
              byWords: true,
              alignment: WrapAlignment.start,
              runSpacing: 0,
              animateInitial: false,
              maxBlur: 6,
              stagger: const Duration(milliseconds: 60),
              text: 'Fall asleep now and 8 hours ends around ${_hm(wakeAt)}.',
              style: _body.copyWith(color: Colors.white.withOpacity(0.5), fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sleepingText() {
    final bed = widget.pendingBed ?? DateTime.now();
    final elapsed = DateTime.now().difference(bed);
    final goalWake = bed.add(const Duration(hours: 8));

    return SizedBox(
      key: const ValueKey('sleeping-text'),
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _in(
            150,
            Text(
              'Sleeping mode is on',
              style: _body.copyWith(color: Colors.white.withOpacity(0.6), fontSize: 15),
            ),
          ),
          const SizedBox(height: 4),
          // The timer: only the digits that changed blur/slide, right to left.
          BlurTextSwitcher(
            text: _fmtDur(elapsed.isNegative ? Duration.zero : elapsed),
            animateInitial: false,
            maxBlur: 12,
            stagger: const Duration(milliseconds: 80),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 54,
              fontWeight: FontWeight.w700,
              letterSpacing: -1.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 6),
          _in(250, Text('Bedtime logged at ${_hm(bed)}.', style: _body)),
          _in(
            330,
            Text(
              '8 hours would end around ${_hm(goalWake)}.',
              style: _body.copyWith(color: Colors.white.withOpacity(0.5), fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }
}

class _PillButton extends StatefulWidget {
  const _PillButton({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  State<_PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<_PillButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          child: Container(
            height: 64,
            width: double.infinity,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(32),
              boxShadow: const [
                BoxShadow(color: Color(0x40AEB9FF), blurRadius: 28, offset: Offset(0, 8)),
              ],
            ),
            child: Center(
              child: BlurSwitcher(
                duration: const Duration(milliseconds: 380),
                maxBlur: 6,
                slide: 0.5,
                child: Row(
                  key: ValueKey(widget.label),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.icon, size: 22, color: _P.navyMid),
                    const SizedBox(width: 10),
                    Text(
                      widget.label,
                      style: const TextStyle(
                        color: _P.ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StarsPainter extends CustomPainter {
  _StarsPainter(this.stars, this.t);
  final List<_Star> stars;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final s in stars) {
      final tw = 0.5 + 0.5 * math.sin(2 * math.pi * (t * s.freq + s.phase));
      paint.color = Colors.white.withOpacity(0.2 + 0.6 * tw);
      canvas.drawCircle(Offset(s.dx * size.width, s.dy * size.height), s.r, paint);
    }
  }

  @override
  bool shouldRepaint(_StarsPainter old) => old.t != t;
}

class _MoonPainter extends CustomPainter {
  const _MoonPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * 0.30;

    // Soft glow
    final glowRect = Rect.fromCircle(center: c, radius: size.width * 0.5);
    canvas.drawCircle(
      c,
      size.width * 0.5,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0x4DAEB9FF), Color(0x00AEB9FF)],
        ).createShader(glowRect),
    );

    // Crescent = full circle minus an offset circle
    final full = Path()..addOval(Rect.fromCircle(center: c, radius: r));
    final cut = Path()
      ..addOval(Rect.fromCircle(center: c + Offset(r * 0.55, -r * 0.35), radius: r * 0.86));
    final crescent = Path.combine(PathOperation.difference, full, cut);

    canvas.drawPath(
      crescent,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_P.moonLight, _P.moonShade],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ===========================================================================
// SCREEN 2: day
// ===========================================================================

class _DayView extends StatefulWidget {
  const _DayView({
    super.key,
    required this.logs,
    required this.onDelete,
    required this.onStart,
    required this.onAdd,
  });

  final List<SleepLog> logs; // oldest -> newest
  final ValueChanged<SleepLog> onDelete;
  final VoidCallback onStart;
  final void Function([DateTime? day]) onAdd;

  @override
  State<_DayView> createState() => _DayViewState();
}

class _DayViewState extends State<_DayView> {
  DateTime? _selected;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final start = _SleepScreenState.gridStart(now);

    // Longest sleep per day.
    final byDay = <String, SleepLog>{};
    for (final l in widget.logs) {
      final k = _dayKey(l.date);
      final cur = byDay[k];
      if (cur == null || l.duration > cur.duration) byDay[k] = l;
    }
    final valid = widget.logs.where((l) => !l.date.isAfter(today)).toList();

    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _in(
              0,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      'Sleep',
                      style: TextStyle(
                        color: _P.ink,
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1,
                      ),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        DateFormat('EEEE, MMM d').format(now),
                        style: const TextStyle(color: _P.inkSoft, fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            _in(
              45,
              Row(
                children: [
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.bedtime_rounded,
                      label: 'Sleep now',
                      filled: true,
                      onTap: widget.onStart,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _ActionButton(
                      icon: Icons.add_rounded,
                      label: 'Add a night',
                      onTap: () => widget.onAdd(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _in(90, _HeroCard(log: byDay[_dayKey(today)])),
            const SizedBox(height: 16),
            _in(
              180,
              _GridCard(
                start: start,
                today: today,
                byDay: byDay,
                selected: _selected,
                onTap: (d) => setState(() {
                  _selected = (_selected != null && _dayKey(_selected!) == _dayKey(d)) ? null : d;
                }),
                onAdd: (d) => widget.onAdd(d),
              ),
            ),
            const SizedBox(height: 16),
            _in(270, _StatsRow(logs: valid, byDay: byDay, today: today)),
            const SizedBox(height: 16),
            _in(360, _AboutCard(logs: valid)),
            const SizedBox(height: 16),
            _in(450, _HistoryCard(logs: valid, onDelete: widget.onDelete)),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final fg = filled ? Colors.white : _P.ink;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            color: filled ? _P.navyMid : Colors.white,
            borderRadius: BorderRadius.circular(25),
            border: filled ? null : Border.all(color: _P.line),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19, color: fg),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.padding = const EdgeInsets.all(20)});

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _P.line),
        boxShadow: const [
          BoxShadow(color: Color(0x0F1B2559), blurRadius: 24, offset: Offset(0, 8)),
        ],
      ),
      child: child,
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.title, {this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            color: _P.ink,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
        ),
        const Spacer(),
        if (trailing != null)
          Text(trailing!, style: const TextStyle(color: _P.inkSoft, fontSize: 13)),
      ],
    );
  }
}

// ---------------- Hero ----------------

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.log});

  final SleepLog? log;

  @override
  Widget build(BuildContext context) {
    final l = log;
    final hours = l == null ? 0.0 : _hoursOf(l);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_P.navyTop, _P.navyMid, _P.navyBottom],
          stops: [0.0, 0.55, 1.0],
        ),
        boxShadow: const [
          BoxShadow(color: Color(0x332B3785), blurRadius: 30, offset: Offset(0, 14)),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 136,
            height: 136,
            child: TweenAnimationBuilder<double>(
              key: ValueKey(l?.duration.inMinutes ?? -1),
              tween: Tween(begin: 0, end: hours),
              duration: const Duration(milliseconds: 1400),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) {
                return CustomPaint(
                  painter: _RingPainter(
                    progress: (v / _goalHours).clamp(0.0, 1.0).toDouble(),
                    color: l == null ? Colors.transparent : _ringColorForHours(hours),
                  ),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l == null ? '--' : _fmtHours(v),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'of ${_goalHours.toStringAsFixed(_goalHours % 1 == 0 ? 0 : 1)}h goal',
                          style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 20),
          Expanded(child: l == null ? _empty() : _filled(l, hours)),
        ],
      ),
    );
  }

  Widget _filled(SleepLog l, double hours) {
    final color = _ringColorForHours(hours);
    final diff = Duration(minutes: ((hours - _goalHours).abs() * 60).round());
    final reached = hours >= _goalHours;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Last night', style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 13)),
        const SizedBox(height: 2),
        BlurTextSwitcher(
          text: _qualityLabel(l.quality),
          animateInitial: false,
          maxBlur: 10,
          stagger: const Duration(milliseconds: 45),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
          ),
        ),
        const SizedBox(height: 6),
        BlurTextSwitcher(
          text: '${_hm(l.bedTime)} to ${_hm(l.wakeTime)}',
          animateInitial: false,
          maxBlur: 6,
          stagger: const Duration(milliseconds: 35),
          style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 15),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withOpacity(0.16),
            borderRadius: BorderRadius.circular(12),
          ),
          child: BlurTextSwitcher(
            text: reached ? 'Goal reached' : '${_fmtDur(diff)} short of goal',
            animateInitial: false,
            maxBlur: 5,
            stagger: const Duration(milliseconds: 30),
            style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _empty() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'No sleep logged today',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Tap Sleep now when you go to bed, or add a night manually. It fills in here when you wake up.',
          style: TextStyle(color: Colors.white.withOpacity(0.65), fontSize: 14, height: 1.4),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 12.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);

    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = Colors.white.withOpacity(0.12),
    );

    if (progress > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress || old.color != color;
}

// ---------------- Quality grid ----------------

class _GridCard extends StatelessWidget {
  const _GridCard({
    required this.start,
    required this.today,
    required this.byDay,
    required this.selected,
    required this.onTap,
    required this.onAdd,
  });

  final DateTime start;
  final DateTime today;
  final Map<String, SleepLog> byDay;
  final DateTime? selected;
  final ValueChanged<DateTime> onTap;
  final ValueChanged<DateTime> onAdd;

  @override
  Widget build(BuildContext context) {
    const weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    Widget cell(int index) {
      final d = DateTime(start.year, start.month, start.day + index);
      final isFuture = d.isAfter(today);
      final log = isFuture ? null : byDay[_dayKey(d)];
      final hours = log == null ? null : _hoursOf(log);
      final isSelected = selected != null && _dayKey(selected!) == _dayKey(d);
      final isToday = d == today;

      Border? border;
      if (isSelected) {
        border = Border.all(color: _P.ink, width: 2.5);
      } else if (isToday) {
        border = Border.all(color: _P.accent, width: 2.5);
      }

      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(3.5),
          child: AspectRatio(
            aspectRatio: 1,
            child: Semantics(
              button: !isFuture,
              label: isFuture
                  ? '${DateFormat.MMMd().format(d)}, upcoming'
                  : hours == null
                  ? '${DateFormat.MMMd().format(d)}, no sleep logged'
                  : '${DateFormat.MMMd().format(d)}, ${_fmtHours(hours)}',
              child: GestureDetector(
                onTap: isFuture ? null : () => onTap(d),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOut,
                  decoration: BoxDecoration(
                    color: _colorForHours(hours),
                    borderRadius: BorderRadius.circular(10),
                    border: border,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return _Card(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: _CardTitle('Quality Grid', trailing: 'Last 5 weeks'),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final w in weekdays)
                Expanded(
                  child: Center(
                    child: Text(
                      w,
                      style: const TextStyle(
                        color: _P.inkSoft,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          for (var r = 0; r < 5; r++)
            Row(children: [for (var c = 0; c < 7; c++) cell(r * 7 + c)]),
          const SizedBox(height: 12),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topLeft,
            child: BlurSwitcher(
              duration: const Duration(milliseconds: 320),
              maxBlur: 6,
              slide: 0.3,
              alignment: Alignment.topLeft,
              child: _detail(),
            ),
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _LegendDot(_P.green, '7h or more'),
              _LegendDot(_P.yellow, '6 to 7h'),
              _LegendDot(_P.red, 'Under 6h'),
              _LegendDot(_P.empty, 'No data'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _detail() {
    final sel = selected;
    if (sel == null) {
      return const Padding(
        key: ValueKey('hint'),
        padding: EdgeInsets.symmetric(horizontal: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text('Tap a day for details', style: TextStyle(color: _P.inkSoft, fontSize: 13)),
        ),
      );
    }

    final log = byDay[_dayKey(sel)];
    final date = DateFormat('EEE, MMM d').format(sel);
    return Container(
      key: ValueKey(_dayKey(sel)),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: _P.dayBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: _colorForHours(log == null ? null : _hoursOf(log)),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: date,
                    style: const TextStyle(fontWeight: FontWeight.w700, color: _P.ink),
                  ),
                  TextSpan(
                    text: log == null
                        ? '   No sleep logged'
                        : '   ${_fmtDur(log.duration)}, ${_hm(log.bedTime)} to ${_hm(log.wakeTime)}',
                    style: const TextStyle(color: _P.inkSoft),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          if (log == null) ...[
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onAdd(sel),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  'Add',
                  style: TextStyle(
                    color: _P.accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot(this.color, this.label);

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(color: _P.inkSoft, fontSize: 12)),
      ],
    );
  }
}

// ---------------- Stats ----------------

class _StatsRow extends StatelessWidget {
  const _StatsRow({required this.logs, required this.byDay, required this.today});

  final List<SleepLog> logs;
  final Map<String, SleepLog> byDay;
  final DateTime today;

  String get _avgSleep {
    if (logs.isEmpty) return '--';
    final m = logs.fold<int>(0, (s, l) => s + l.duration.inMinutes) ~/ logs.length;
    return _fmtDur(Duration(minutes: m));
  }

  String get _avgBed {
    if (logs.isEmpty) return '--';
    var sum = 0.0;
    for (final l in logs) {
      var m = l.bedTime.hour * 60 + l.bedTime.minute;
      if (m < 12 * 60) m += 24 * 60; // after midnight counts as "later", not earlier
      sum += m;
    }
    final avg = (sum / logs.length).round() % (24 * 60);
    return '${(avg ~/ 60).toString().padLeft(2, '0')}:${(avg % 60).toString().padLeft(2, '0')}';
  }

  /// Consecutive days (ending today, or yesterday if today isn't logged yet) with 7h+.
  int get _streak {
    var d = today;
    if (byDay[_dayKey(d)] == null) d = DateTime(d.year, d.month, d.day - 1);
    var n = 0;
    while (true) {
      final l = byDay[_dayKey(d)];
      if (l == null || _hoursOf(l) < _healthyHours) break;
      n++;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final streak = _streak;
    return Row(
      children: [
        Expanded(child: _tile(Icons.bedtime_outlined, 'Avg sleep', _avgSleep)),
        const SizedBox(width: 12),
        Expanded(child: _tile(Icons.schedule_rounded, 'Avg bedtime', _avgBed)),
        const SizedBox(width: 12),
        Expanded(
          child: _tile(
            Icons.local_fire_department_outlined,
            '7h+ streak',
            streak == 1 ? '1 night' : '$streak nights',
          ),
        ),
      ],
    );
  }

  Widget _tile(IconData icon, String label, String value) {
    return _Card(
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: _P.accent),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: BlurTextSwitcher(
              text: value,
              animateInitial: false,
              maxBlur: 6,
              stagger: const Duration(milliseconds: 40),
              style: const TextStyle(
                color: _P.ink,
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: _P.inkSoft, fontSize: 12)),
        ],
      ),
    );
  }
}

// ---------------- About ----------------

class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.logs});

  final List<SleepLog> logs;

  String get _insight {
    if (logs.isEmpty) {
      return 'Log a few nights and this card will tell you how your sleep is trending.';
    }
    final avg = logs.fold<int>(0, (s, l) => s + l.duration.inMinutes) / logs.length / 60;
    if (avg >= _healthyHours) {
      return 'You are averaging ${_fmtHours(avg)} a night, which is in the healthy range. '
          'Keep your bedtime steady to hold it there.';
    }
    final short = Duration(minutes: ((_healthyHours - avg) * 60).round());
    return 'You are averaging ${_fmtHours(avg)}, about ${_fmtDur(short)} short of ${_healthyHours.toStringAsFixed(0)} hours. '
        'Try going to bed 30 minutes earlier this week.';
  }

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardTitle('About Sleep Health'),
          const SizedBox(height: 10),
          Text(
            _insight,
            style: const TextStyle(color: _P.ink, fontSize: 14.5, height: 1.5),
          ),
          const SizedBox(height: 14),
          const _Tip(
            Icons.schedule_rounded,
            'Keep a steady schedule',
            'Similar bed and wake times train your body clock.',
          ),
          const _Tip(
            Icons.fitness_center_rounded,
            'Sleep builds muscle',
            'Recovery and growth hormone peak during deep sleep, key for gaining weight.',
          ),
          const _Tip(
            Icons.coffee_outlined,
            'Cut caffeine after 2 pm',
            'It can linger for hours and cut deep sleep short.',
          ),
          const _Tip(
            Icons.dark_mode_outlined,
            'Dim the lights',
            'Lower light and screens for 30 minutes before bed.',
          ),
        ],
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip(this.icon, this.title, this.body);

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: _P.accent.withOpacity(0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: _P.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: _P.ink, fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(body, style: const TextStyle(color: _P.inkSoft, fontSize: 13, height: 1.4)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------- History ----------------

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.logs, required this.onDelete});

  final List<SleepLog> logs; // oldest -> newest
  final ValueChanged<SleepLog> onDelete;

  @override
  Widget build(BuildContext context) {
    final items = logs.reversed.take(10).toList();

    return _Card(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle('History', trailing: items.isEmpty ? null : 'Last ${items.length} nights'),
          const SizedBox(height: 6),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No nights yet. Start sleeping mode or add a night and your sleep shows up here.',
                style: TextStyle(color: _P.inkSoft, fontSize: 14, height: 1.5),
              ),
            )
          else ...[
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: _P.line),
              // Stable key: only newly added nights animate in.
              BlurFadeIn(
                key: ValueKey('hist_${items[i].id}'),
                delay: Duration(milliseconds: 520 + i * 50),
                maxBlur: 8,
                child: _row(items[i]),
              ),
            ],
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Press and hold a night to delete it',
                style: TextStyle(color: _P.inkSoft, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(SleepLog l) {
    final hours = _hoursOf(l);
    final color = _colorForHours(hours);

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onLongPress: () => onDelete(l),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: color.withOpacity(0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    DateFormat('d').format(l.date),
                    style: const TextStyle(
                      color: _P.ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                  Text(
                    DateFormat('MMM').format(l.date),
                    style: const TextStyle(color: _P.inkSoft, fontSize: 10.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_hm(l.bedTime)} to ${_hm(l.wakeTime)}',
                          style: const TextStyle(color: _P.inkSoft, fontSize: 13),
                        ),
                      ),
                      Text(
                        _fmtDur(l.duration),
                        style: const TextStyle(
                          color: _P.ink,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (hours / 10).clamp(0.0, 1.0).toDouble(),
                      minHeight: 6,
                      backgroundColor: _P.empty,
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Manual entry sheet ----------------

class _SleepEntrySheet extends StatefulWidget {
  const _SleepEntrySheet({required this.initialWake, required this.firstDate});

  final DateTime initialWake;
  final DateTime firstDate;

  @override
  State<_SleepEntrySheet> createState() => _SleepEntrySheetState();
}

class _SleepEntrySheetState extends State<_SleepEntrySheet> {
  late DateTime _wake = widget.initialWake;
  late DateTime _bed = widget.initialWake.subtract(const Duration(hours: 8));

  String? get _error {
    if (!_wake.isAfter(_bed)) return 'Wake up time must be after bedtime.';
    if (_wake.isAfter(DateTime.now())) return 'Wake up time cannot be in the future.';
    final d = _wake.difference(_bed);
    if (d.inMinutes < _minSessionMinutes) {
      return 'Sleep must be at least $_minSessionMinutes minutes.';
    }
    if (d.inHours > 16) return 'That is longer than 16 hours. Check the dates.';
    return null;
  }

  Future<DateTime?> _pick(DateTime initial, {required DateTime first}) async {
    final now = DateTime.now();
    final firstDay = DateTime(first.year, first.month, first.day);
    final lastDay = DateTime(now.year, now.month, now.day);
    var init = DateTime(initial.year, initial.month, initial.day);
    if (init.isBefore(firstDay)) init = firstDay;
    if (init.isAfter(lastDay)) init = lastDay;

    final d = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: firstDay,
      lastDate: lastDay,
    );
    if (d == null || !mounted) return null;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (t == null) return null;
    return DateTime(d.year, d.month, d.day, t.hour, t.minute);
  }

  Widget _row(String label, IconData icon, DateTime value, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _P.dayBg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: _P.accent),
            const SizedBox(width: 12),
            Text(label, style: const TextStyle(color: _P.inkSoft, fontSize: 14)),
            const Spacer(),
            Text(
              DateFormat('EEE, MMM d  HH:mm').format(value),
              style: const TextStyle(
                color: _P.ink,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    final dur = _wake.difference(_bed);

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Add a night',
              style: TextStyle(
                color: _P.ink,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 16),
            _row('Bedtime', Icons.bedtime_rounded, _bed, () async {
              final v = await _pick(
                _bed,
                first: widget.firstDate.subtract(const Duration(days: 1)),
              );
              if (v != null) setState(() => _bed = v);
            }),
            const SizedBox(height: 10),
            _row('Woke up', Icons.wb_sunny_rounded, _wake, () async {
              final v = await _pick(_wake, first: widget.firstDate);
              if (v != null) setState(() => _wake = v);
            }),
            const SizedBox(height: 14),
            Text(
              error ?? 'Total: ${_fmtDur(dur)}',
              style: TextStyle(
                color: error == null ? _P.inkSoft : _P.red,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton(
                onPressed:
                error == null ? () => Navigator.pop(context, [_bed, _wake]) : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _P.navyMid,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27)),
                ),
                child: const Text(
                  'Save',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}