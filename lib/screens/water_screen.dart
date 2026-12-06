import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/db_service.dart';
import '../services/prefs_service.dart';
import '../theme.dart';
import '../widgets/blur_animations.dart';

class WaterScreen extends StatefulWidget {
  const WaterScreen({super.key});

  @override
  State<WaterScreen> createState() => _WaterScreenState();
}

class _WaterScreenState extends State<WaterScreen> with TickerProviderStateMixin {
  List<WaterLog> _today = [];
  int _goalMl = 3200;

  // Continuous wave motion.
  late final AnimationController _waveCtrl;
  // Smoothly animates the fill level whenever the total changes.
  late final AnimationController _levelCtrl;
  late Animation<double> _levelAnim;
  double _pct = 0.0;

  // Entries stagger in only on the very first load.
  bool _loadedOnce = false;
  bool _stagger = true;

  final List<_Bubble> _bubbles = List.generate(
    14,
        (i) => _Bubble(
      dx: math.Random(i * 91).nextDouble(),
      size: 3 + math.Random(i * 37).nextDouble() * 6,
      speed: 0.4 + math.Random(i * 53).nextDouble() * 0.8,
      phase: math.Random(i * 17).nextDouble(),
    ),
  );

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
    _levelCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    _levelAnim = CurvedAnimation(parent: _levelCtrl, curve: Curves.easeOutCubic);
    _load();
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    _levelCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final goals = await PrefsService.instance.getGoals();
    final today = await DbService.instance.waterForDay(DateTime.now());
    final total = today.fold(0, (s, w) => s + w.amountMl);
    final newPct = (goals.waterMl == 0 ? 0.0 : total / goals.waterMl).clamp(0.0, 1.0);

    _levelAnim = Tween<double>(begin: _pct, end: newPct)
        .chain(CurveTween(curve: Curves.easeOutCubic))
        .animate(_levelCtrl);
    _levelCtrl.forward(from: 0);

    if (!mounted) return;
    final isFirst = !_loadedOnce;
    setState(() {
      _goalMl = goals.waterMl;
      _today = today;
      _pct = newPct;
      _stagger = isFirst;
      _loadedOnce = true;
    });
  }

  Future<void> _add(int ml) async {
    HapticFeedback.lightImpact();
    await DbService.instance.insertWater(WaterLog(timestamp: DateTime.now(), amountMl: ml));
    _load();
  }

  Future<void> _addCustom() async {
    final controller = TextEditingController();
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF12203A),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text('Add water', style: TextStyle(color: Colors.white)),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              suffixText: 'ml',
              suffixStyle: const TextStyle(color: Colors.white54),
              hintText: 'e.g. 300',
              hintStyle: const TextStyle(color: Colors.white24),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Colors.white24),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.water),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.water),
              onPressed: () {
                final v = int.tryParse(controller.text.trim());
                Navigator.pop(ctx, v);
              },
              child: const Text('Add'),
            ),
          ],
        );
      },
    );
    if (result != null && result > 0) {
      await _add(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _today.fold(0, (s, w) => s + w.amountMl);
    final remaining = (_goalMl - total).clamp(0, _goalMl);

    return Scaffold(
      extendBodyBehindAppBar: true,
      backgroundColor: const Color(0xFF0B1626),
      appBar: AppBar(
        title: const Text('Water'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: Colors.white,
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([_waveCtrl, _levelAnim]),
            builder: (context, _) {
              return CustomPaint(
                painter: _WaterBackgroundPainter(
                  phase: _waveCtrl.value,
                  level: _levelAnim.value,
                  bubbles: _bubbles,
                ),
                size: Size.infinite,
              );
            },
          ),
          // Foreground content.
          SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                BlurFadeIn(
                  child: _GlassCard(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        children: [
                          BlurTextSwitcher(
                            text: '$total ml',
                            stagger: const Duration(milliseconds: 70),
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: -0.5,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          BlurTextSwitcher(
                            text: 'of $_goalMl ml goal',
                            maxBlur: 6,
                            stagger: const Duration(milliseconds: 30),
                            style: const TextStyle(color: Colors.white54, fontSize: 13),
                          ),
                          const SizedBox(height: 14),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(begin: 0, end: _pct),
                              duration: const Duration(milliseconds: 700),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) => LinearProgressIndicator(
                                value: value,
                                minHeight: 14,
                                backgroundColor: Colors.white.withOpacity(0.08),
                                valueColor: const AlwaysStoppedAnimation(AppColors.water),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            width: double.infinity,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: BlurTextSwitcher(
                                byWords: true,
                                maxBlur: 6,
                                slide: 0.5,
                                stagger: const Duration(milliseconds: 60),
                                style: TextStyle(
                                  color: _pct >= 1 ? AppColors.good : Colors.white54,
                                  fontSize: 12,
                                ),
                                text: _pct >= 1
                                    ? 'Hydration goal hit — good, that helps with creatine uptake. 💧'
                                    : '$remaining ml to go — creatine pulls water into your muscles, so keep sipping.',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                const BlurFadeIn(
                  delay: Duration(milliseconds: 100),
                  child: Text(
                    'Quick add',
                    style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 10),
                BlurFadeIn(
                  delay: const Duration(milliseconds: 160),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      ...[250, 500, 750, 1000].map((ml) => _QuickAddChip(
                        label: '+$ml ml',
                        onTap: () => _add(ml),
                      )),
                      _QuickAddChip(
                        label: 'Custom',
                        icon: Icons.edit_outlined,
                        onTap: _addCustom,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const BlurFadeIn(
                  delay: Duration(milliseconds: 220),
                  child: Text(
                    "Today's entries",
                    style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 10),
                if (_today.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('No water logged yet.', style: TextStyle(color: Colors.white38)),
                  )
                else
                  _GlassCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: List.generate(_today.length, (i) {
                        final w = _today[i];
                        return BlurFadeIn(
                          key: ValueKey('${w.timestamp.microsecondsSinceEpoch}_${w.amountMl}'),
                          delay: _stagger ? Duration(milliseconds: 280 + i * 60) : Duration.zero,
                          maxBlur: 8,
                          child: Column(
                            children: [
                              ListTile(
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0x2242A5F5),
                                  child: Icon(Icons.water_drop, color: AppColors.water, size: 20),
                                ),
                                title: Text('${w.amountMl} ml', style: const TextStyle(color: Colors.white)),
                                subtitle: Text(
                                  DateFormat.Hm().format(w.timestamp),
                                  style: const TextStyle(color: Colors.white54),
                                ),
                              ),
                              if (i != _today.length - 1)
                                const Divider(height: 1, color: Colors.white12, indent: 16, endIndent: 16),
                            ],
                          ),
                        );
                      }),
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

/// A frosted glass container used for all cards on this screen.
class _GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _GlassCard({required this.child, this.padding = const EdgeInsets.all(0)});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.06),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A tactile quick-add chip with a press animation.
class _QuickAddChip extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;

  const _QuickAddChip({required this.label, required this.onTap, this.icon});

  @override
  State<_QuickAddChip> createState() => _QuickAddChipState();
}

class _QuickAddChipState extends State<_QuickAddChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.08),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: AppColors.water.withOpacity(0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(widget.icon, size: 16, color: AppColors.water),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bubble {
  final double dx; // horizontal position, 0..1
  final double size;
  final double speed;
  final double phase;
  _Bubble({required this.dx, required this.size, required this.speed, required this.phase});
}

/// Paints a full-screen dark sky-to-void gradient plus a rising, wavy
/// water fill whose height tracks [level] (0..1), with two offset sine
/// waves for a sense of depth and a handful of drifting bubbles.
class _WaterBackgroundPainter extends CustomPainter {
  final double phase; // 0..1 looping
  final double level; // 0..1 fill amount
  final List<_Bubble> bubbles;

  _WaterBackgroundPainter({required this.phase, required this.level, required this.bubbles});

  @override
  void paint(Canvas canvas, Size size) {
    // Base backdrop.
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF0B1626), Color(0xFF0E1E36)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bgPaint);

    final baseHeight = size.height * (1 - level);

    _drawWave(
      canvas,
      size,
      baseY: baseHeight + 6,
      amplitude: 10,
      wavelength: size.width / 1.1,
      phaseShift: phase * 2 * math.pi,
      colors: const [Color(0xFF1E5FBF), Color(0xFF1544A0)],
      opacity: 0.55,
    );
    _drawWave(
      canvas,
      size,
      baseY: baseHeight,
      amplitude: 14,
      wavelength: size.width / 0.8,
      phaseShift: phase * 2 * math.pi + math.pi / 2,
      colors: const [Color(0xFF2E86F5), Color(0xFF1B62D6)],
      opacity: 0.85,
    );
  }

  void _drawWave(
      Canvas canvas,
      Size size, {
        required double baseY,
        required double amplitude,
        required double wavelength,
        required double phaseShift,
        required List<Color> colors,
        required double opacity,
      }) {
    final path = Path()..moveTo(0, size.height);
    path.lineTo(0, baseY);
    for (double x = 0; x <= size.width; x += 4) {
      final y = baseY + amplitude * math.sin((x / wavelength * 2 * math.pi) + phaseShift);
      path.lineTo(x, y);
    }
    path.lineTo(size.width, size.height);
    path.close();

    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: colors,
      ).createShader(Rect.fromLTWH(0, baseY, size.width, size.height - baseY))
      ..color = Colors.white.withOpacity(opacity);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _WaterBackgroundPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.level != level;
}