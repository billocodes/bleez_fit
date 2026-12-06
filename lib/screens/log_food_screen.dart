import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import '../models/models.dart';
import '../native/bleez_native.dart';
import '../services/db_service.dart';
import '../services/gemini_service.dart';
import '../theme.dart';
import '../widgets/blur_motion.dart';

class LogFoodScreen extends StatefulWidget {
  const LogFoodScreen({super.key});

  @override
  State<LogFoodScreen> createState() => _LogFoodScreenState();
}

class _LogFoodScreenState extends State<LogFoodScreen> {
  final _textController = TextEditingController();
  final _gemini = GeminiService();
  final _picker = ImagePicker();

  File? _pickedImage;
  bool _loading = false;
  String? _error;

  GeminiParseResult? _result;
  String _source = 'gemini_text'; // engine_text | gemini_text | gemini_image

  // When non-null the input bar is asking "Use AI to calculate this?".
  String? _aiReason;
  MealAnalysis? _pendingMeal; // the C++ answer to fall back on if the AI fails
  final _descCtrl = TextEditingController();
  final _calCtrl = TextEditingController();
  final _proteinCtrl = TextEditingController();
  final _carbsCtrl = TextEditingController();
  final _fatCtrl = TextEditingController();

  // ---- fake progress plumbing ----
  double _fakeProgress = 0.0;
  Timer? _progressTicker;
  Timer? _messageTicker;
  int _messageIndex = 0;
  final List<String> _photoMessages = const [
    'Looking closely at your plate…',
    'Spotting ingredients…',
    'Estimating portion sizes…',
    'Cross-checking with nutrition data…',
    'Balancing the macros…',
    'Almost there…',
  ];
  final List<String> _textMessages = const [
    'Reading your description…',
    'Matching it to known foods…',
    'Estimating portion sizes…',
    'Calculating macros…',
    'Almost there…',
  ];

  @override
  void dispose() {
    _progressTicker?.cancel();
    _messageTicker?.cancel();
    _textController.dispose();
    _descCtrl.dispose();
    _calCtrl.dispose();
    _proteinCtrl.dispose();
    _carbsCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    HapticFeedback.selectionClick();
    final xfile = await _picker.pickImage(source: source, imageQuality: 80);
    if (xfile == null) return;
    setState(() {
      _pickedImage = File(xfile.path);
      _error = null;
    });
  }

  void _startFakeProgress() {
    _fakeProgress = 0;
    _messageIndex = 0;
    final messages = _pickedImage != null ? _photoMessages : _textMessages;

    // Progress creeps quickly at first, then slows — classic "fake loader"
    // curve — and parks at 92% until the real response lands.
    _progressTicker?.cancel();
    _progressTicker = Timer.periodic(const Duration(milliseconds: 90), (t) {
      if (!mounted) return;
      setState(() {
        final remaining = 0.92 - _fakeProgress;
        if (remaining > 0.004) {
          _fakeProgress += remaining * 0.045 + 0.0025;
        }
      });
    });

    _messageTicker?.cancel();
    _messageTicker = Timer.periodic(const Duration(milliseconds: 1700), (t) {
      if (!mounted) return;
      setState(() {
        _messageIndex = (_messageIndex + 1) % messages.length;
      });
    });
  }

  Future<void> _finishFakeProgress() async {
    _progressTicker?.cancel();
    _messageTicker?.cancel();
    // Snap the last little bit shut so it feels earned, not abrupt.
    const steps = 8;
    for (var i = 0; i < steps; i++) {
      if (!mounted) return;
      await Future.delayed(const Duration(milliseconds: 22));
      setState(() {
        _fakeProgress += (1.0 - _fakeProgress) * 0.6;
      });
    }
    if (mounted) setState(() => _fakeProgress = 1.0);
  }

  /// Credit line shown only when an AI model produced the estimate
  /// (null for on-device and manual entries).
  String? get _aiCredit {
    switch (_source) {
      case 'gemini_text':
        return 'Estimated by AI: OpenAI gpt-oss-120b, via Groq';
      case 'gemini_image':
        return 'Photo read by AI: Qwen vision model, via Groq';
      default:
        return null;
    }
  }

  /// Fills the result stage from a finished estimate.
  void _showResult(GeminiParseResult res, String source) {
    HapticFeedback.lightImpact();
    setState(() {
      _source = source;
      _result = res;
      _descCtrl.text = res.description;
      _calCtrl.text = res.calories.toStringAsFixed(0);
      _proteinCtrl.text = res.proteinG.toStringAsFixed(1);
      _carbsCtrl.text = res.carbsG.toStringAsFixed(1);
      _fatCtrl.text = res.fatG.toStringAsFixed(1);
    });
  }

  /// Turns the C++ answer into the same result object the AI path produces.
  GeminiParseResult _fromMeal(MealAnalysis m, {bool partial = false}) {
    final notes = <String>[];
    notes.add('Calculated on your phone.');
    for (final w in m.warnings) {
      if (w.code == 'UNKNOWN_FOOD' && !partial) continue; // shown below
      notes.add(w.text);
    }
    if (partial && m.unknown.isNotEmpty) {
      notes.add('Totals cover only the foods that were recognised. '
          'Add the rest by hand.');
    }
    return GeminiParseResult(
      description: m.description,
      calories: m.kcal,
      proteinG: m.proteinG,
      carbsG: m.carbsG,
      fatG: m.fatG,
      note: notes.join(' '),
    );
  }

  Future<void> _analyze() async {
    final text = _textController.text.trim();
    if (text.isEmpty && _pickedImage == null) {
      HapticFeedback.heavyImpact();
      setState(() => _error = 'Describe the food or attach a photo first.');
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _error = null;
      _result = null;
      _aiReason = null;
    });

    // ---- 1) C++ first (text only; it cannot read photos) ----
    MealAnalysis? meal;
    if (text.isNotEmpty && _pickedImage == null) {
      try {
        meal = BleezNative.instance.analyzeMeal(text);
      } catch (_) {
        meal = null; // library missing: treated like "not a good answer"
      }
      if (meal != null && meal.isGood) {
        _showResult(_fromMeal(meal), 'engine_text');
        return;
      }
    }

    // ---- 2) not a good answer -> ask in the input bar (nothing is sent yet) ----
    final String reason;
    if (_pickedImage != null) {
      reason = 'Photos can only be read by AI.';
    } else if (meal == null) {
      reason = "Quick estimate isn't available right now.";
    } else if (meal.status == 'PARTIAL') {
      reason = "Not sure about: ${meal.unknown.join(', ')}.";
    } else if (meal.status == 'UNKNOWN') {
      reason = "I don't recognise this food yet.";
    } else {
      reason = "I'm not sure about this one.";
    }
    setState(() {
      _pendingMeal = meal;
      _aiReason = reason;
    });
  }

  /// X on the permission card: nothing is sent, the user keeps editing.
  void _declineAi() {
    HapticFeedback.selectionClick();
    setState(() {
      _aiReason = null;
      _pendingMeal = null;
    });
  }

  /// "Yes" on the permission card: now (and only now) the AI is called.
  Future<void> _runAi() async {
    final text = _textController.text.trim();
    final meal = _pendingMeal;
    final withPhoto = _pickedImage != null;
    HapticFeedback.mediumImpact();
    setState(() {
      _aiReason = null;
      _pendingMeal = null;
      _loading = true;
    });
    _startFakeProgress();
    try {
      final GeminiParseResult res;
      if (_pickedImage != null) {
        res = await _gemini.parseImage(
          await _pickedImage!.readAsBytes(),
          extraText: text,
        );
      } else {
        res = await _gemini.parseText(text);
      }
      await _finishFakeProgress();
      _showResult(res, withPhoto ? 'gemini_image' : 'gemini_text');
    } catch (e) {
      _progressTicker?.cancel();
      _messageTicker?.cancel();
      HapticFeedback.heavyImpact();
      // The AI failed: still offer the partial on-device numbers if any.
      if (meal != null && meal.hasNumbers && mounted) {
        _showResult(_fromMeal(meal, partial: true), 'engine_text');
      } else {
        setState(() => _error = e is GeminiException
            ? e.message
            : 'Something went wrong. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    HapticFeedback.mediumImpact();
    final log = FoodLog(
      timestamp: DateTime.now(),
      description:
      _descCtrl.text.trim().isEmpty ? 'Food' : _descCtrl.text.trim(),
      calories: double.tryParse(_calCtrl.text) ?? 0,
      proteinG: double.tryParse(_proteinCtrl.text) ?? 0,
      carbsG: double.tryParse(_carbsCtrl.text) ?? 0,
      fatG: double.tryParse(_fatCtrl.text) ?? 0,
      source: _source,
    );
    await DbService.instance.insertFood(log);
    if (mounted) Navigator.of(context).pop();
  }

  void _openManualEntry() {
    HapticFeedback.selectionClick();
    setState(() {
      _source = 'manual';
      _result = GeminiParseResult(
          description: '', calories: 0, proteinG: 0, carbsG: 0, fatG: 0);
      _descCtrl.text = _textController.text;
      _calCtrl.text = '';
      _proteinCtrl.text = '';
      _carbsCtrl.text = '';
      _fatCtrl.text = '';
    });
  }

  void _showImageSourceSheet() {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ImageSourceSheet(
        onCamera: () {
          Navigator.pop(ctx);
          _pickImage(ImageSource.camera);
        },
        onGallery: () {
          Navigator.pop(ctx);
          _pickImage(ImageSource.gallery);
        },
      ),
    );
  }

  void _useIdea(String text) {
    HapticFeedback.selectionClick();
    _textController.text = text;
    _textController.selection = TextSelection.collapsed(offset: text.length);
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final messages = _pickedImage != null ? _photoMessages : _textMessages;
    final stage = _loading ? 'loading' : (_result == null ? 'input' : 'result');

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: const Text('Log food',
            style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3)),
      ),
      body: SafeArea(
        top: false,
        // Every stage is a FULL-SCREEN layout; they blur-swap into each other.
        child: BlurSwitcher(
          valueKey: stage,
          duration: const Duration(milliseconds: 480),
          blur: 8,
          slide: 0.04,
          alignment: Alignment.topCenter,
          child: _loading
              ? _LoadingStage(
            progress: _fakeProgress,
            message: messages[_messageIndex],
            image: _pickedImage,
          )
              : (_result == null
              ? _InputStage(
            controller: _textController,
            pickedImage: _pickedImage,
            error: _error,
            onPickImage: _showImageSourceSheet,
            onClearImage: () {
              HapticFeedback.selectionClick();
              setState(() => _pickedImage = null);
            },
            onAnalyze: _analyze,
            aiReason: _aiReason,
            onAiYes: _runAi,
            onAiNo: _declineAi,
            onManual: _openManualEntry,
            onIdea: _useIdea,
          )
              : _ResultStage(
            note: _result!.note,
            aiCredit: _aiCredit,
            descCtrl: _descCtrl,
            calCtrl: _calCtrl,
            proteinCtrl: _proteinCtrl,
            carbsCtrl: _carbsCtrl,
            fatCtrl: _fatCtrl,
            onSave: _save,
            onDiscard: () {
              HapticFeedback.selectionClick();
              setState(() => _result = null);
            },
          )),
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

/// Shared card shell (same look as the home screen cards).
class _Card extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final bool gradient;
  const _Card({
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.gradient = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: gradient ? null : AppColors.card,
        gradient: gradient
            ? LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.good.withOpacity(0.22),
            AppColors.protein.withOpacity(0.10),
          ],
        )
            : null,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: gradient
              ? Colors.white.withOpacity(0.08)
              : Colors.black.withOpacity(0.06),
        ),
      ),
      child: child,
    );
  }
}

/// A button that gently scales down on press for a tactile feel.
class _PressableScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  const _PressableScale({required this.child, this.onTap});

  @override
  State<_PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<_PressableScale> {
  double _scale = 1;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _scale = 0.96),
      onTapUp: widget.onTap == null ? null : (_) => setState(() => _scale = 1),
      onTapCancel: widget.onTap == null ? null : () => setState(() => _scale = 1),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Big green pill button used for the main actions.
class _PrimaryButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _PrimaryButton(
      {required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return _PressableScale(
      onTap: onTap,
      child: Container(
        height: 54,
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.good,
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.black87, size: 19),
            const SizedBox(width: 8),
            Text(label,
                style: const TextStyle(
                    color: Colors.black87,
                    fontWeight: FontWeight.w700,
                    fontSize: 15.5)),
          ],
        ),
      ),
    );
  }
}

/// ---------------------------------------------------------------------
/// STAGE 1 — big headline, quick picks, chat-style composer pinned bottom
/// ---------------------------------------------------------------------
class _InputStage extends StatelessWidget {
  final TextEditingController controller;
  final File? pickedImage;
  final String? error;
  final VoidCallback onPickImage;
  final VoidCallback onClearImage;
  final VoidCallback onAnalyze;
  final String? aiReason; // non-null = ask "Use AI to calculate this?"
  final VoidCallback onAiYes;
  final VoidCallback onAiNo;
  final VoidCallback onManual;
  final void Function(String) onIdea;

  const _InputStage({
    required this.controller,
    required this.pickedImage,
    required this.error,
    required this.onPickImage,
    required this.onClearImage,
    required this.onAnalyze,
    required this.aiReason,
    required this.onAiYes,
    required this.onAiNo,
    required this.onManual,
    required this.onIdea,
  });

  static const _ideas = [
    'Chicken and rice',
    'Protein shake',
    'Oatmeal with banana',
    '2 eggs on toast',
    'Greek yogurt with honey',
    'Pasta with meat sauce',
  ];

  @override
  Widget build(BuildContext context) {
    final asking = aiReason != null;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              _Animated(
                index: 0,
                child: Container(
                  height: 168,
                  padding: const EdgeInsets.fromLTRB(22, 0, 12, 0),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFFFAEBFF), Color(0xFFE5EEFF)]),
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'What did\nyou eat?',
                          style: TextStyle(
                            fontSize: 36,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                          ),
                        ),
                      ),
                      Icon(Icons.ramen_dining_rounded,
                          size: 84, color: Colors.black.withOpacity(0.10)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const _Animated(
                index: 1,
                child: Text('Quick picks',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
              ),
              const SizedBox(height: 10),
              _Animated(
                index: 2,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final idea in _ideas)
                      _PressableScale(
                        onTap: () => onIdea(idea),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.card,
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(
                                color: Colors.black.withOpacity(0.08)),
                          ),
                          child: Text(idea,
                              style: const TextStyle(
                                  fontSize: 13.5, fontWeight: FontWeight.w600)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _Animated(
                index: 3,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: onManual,
                    icon: const Icon(Icons.edit_rounded,
                        size: 16, color: Colors.black54),
                    label: const Text('Enter nutrition manually',
                        style: TextStyle(color: Colors.black54, fontSize: 13)),
                  ),
                ),
              ),
            ],
          ),
        ),
        // ---- composer pinned to the bottom, moves up with the keyboard ----
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: _Animated(
            index: 4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSize(
                  duration: const Duration(milliseconds: 300),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.bottomCenter,
                  child: BlurSwitcher(
                    valueKey: error ?? '',
                    alignment: Alignment.centerLeft,
                    blur: 5,
                    slide: 0.4,
                    child: error == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                      padding: const EdgeInsets.only(bottom: 10, left: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              color: Colors.redAccent, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(error!,
                                style: const TextStyle(
                                    color: Colors.redAccent, fontSize: 12.5)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                _AskableComposer(
                  asking: asking,
                  reason: aiReason,
                  controller: controller,
                  pickedImage: pickedImage,
                  onPickImage: onPickImage,
                  onClearImage: onClearImage,
                  onAnalyze: onAnalyze,
                  onAiYes: onAiYes,
                  onAiNo: onAiNo,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The input panel. When [asking] is true the SAME panel expands: a header
/// grows in on top, the panel turns blue and the green arrow widens into
/// "Yes". One AnimationController drives everything, so the pieces are
/// staggered but always in sync, and it can be interrupted mid-way.
class _AskableComposer extends StatefulWidget {
  final bool asking;
  final String? reason;
  final TextEditingController controller;
  final File? pickedImage;
  final VoidCallback onPickImage;
  final VoidCallback onClearImage;
  final VoidCallback onAnalyze;
  final VoidCallback onAiYes;
  final VoidCallback onAiNo;

  const _AskableComposer({
    required this.asking,
    required this.reason,
    required this.controller,
    required this.pickedImage,
    required this.onPickImage,
    required this.onClearImage,
    required this.onAnalyze,
    required this.onAiYes,
    required this.onAiNo,
  });

  @override
  State<_AskableComposer> createState() => _AskableComposerState();
}

class _AskableComposerState extends State<_AskableComposer>
    with SingleTickerProviderStateMixin {
  static const _blue = Color(0xFFD6E2FB);
  static const _blueLight = Color(0xFFEAF0FD);

  // Material "emphasized" easing: fast start, long soft landing.
  static const _emphasizedOut = Cubic(0.05, 0.7, 0.1, 1.0);
  static const _emphasizedIn = Cubic(0.3, 0.0, 0.8, 0.15);

  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
    reverseDuration: const Duration(milliseconds: 340),
    value: widget.asking ? 1 : 0,
  );

  // Shape of the panel (height, colour, radius).
  late final Animation<double> _shape = CurvedAnimation(
    parent: _c,
    curve: _emphasizedOut,
    reverseCurve: _emphasizedIn.flipped,
  );

  String _reason = '';

  @override
  void initState() {
    super.initState();
    _reason = widget.reason ?? '';
  }

  @override
  void didUpdateWidget(covariant _AskableComposer old) {
    super.didUpdateWidget(old);
    if (widget.reason != null) _reason = widget.reason!;
    if (widget.asking != old.asking) {
      widget.asking ? _c.forward() : _c.reverse();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _stage(double v, double from, double to, Curve curve) =>
      Interval(from, to, curve: curve).transform(v);

  Widget _header(double opacity) {
    final hasPhoto = widget.pickedImage != null;
    final hasText = widget.controller.text.trim().isNotEmpty;
    final sends = hasPhoto && hasText
        ? 'Your photo and text are sent to the AI service, once.'
        : hasPhoto
            ? 'Your photo is sent to the AI service, once.'
            : 'Your text is sent to the AI service, once.';
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(0, (1 - opacity) * 10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 4, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Use AI to calculate this?',
                        style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3)),
                    const SizedBox(height: 4),
                    Text(_reason,
                        style: const TextStyle(
                            fontSize: 14.5, color: Colors.black87)),
                    const SizedBox(height: 4),
                    Text(sends,
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.black54)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _PressableScale(
                onTap: widget.onAiNo,
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.07),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close_rounded,
                      size: 22, color: Colors.black87),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final asking = widget.asking;
    final pickedImage = widget.pickedImage;

    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final v = _c.value;
        final t = _shape.value.clamp(0.0, 1.0);
        final growing = _c.status == AnimationStatus.forward ||
            _c.status == AnimationStatus.completed;

        // staggered pieces, all read from the same controller
        final headerOp = _stage(v, 0.28, 0.9, Curves.easeOut);
        final arrowOp = 1 - _stage(v, 0.0, 0.35, Curves.easeIn);
        final yesOp = _stage(v, 0.5, 1.0, Curves.easeOut);
        // the button springs out a little when growing, glides back when shrinking
        final btnT = growing
            ? _stage(v, 0.05, 0.8, Curves.easeOutBack)
            : _stage(v, 0.1, 0.9, Curves.easeInOutCubic);
        final btnWidth = 46 + (92 - 46) * btnT;

        return Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Color.lerp(AppColors.card, _blue, t),
            borderRadius: BorderRadius.circular(30 + 4 * t),
            border: Border.all(
                color: Color.lerp(
                    Colors.black.withOpacity(0.08), Colors.transparent, t)!),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ---- header: height grows with the panel ----
              if (v > 0.001)
                ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: t,
                    child: IgnorePointer(
                      ignoring: !asking,
                      child: _header(headerOp),
                    ),
                  ),
                ),
              // ---- photo preview (unchanged) ----
              AnimatedSize(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                alignment: Alignment.bottomCenter,
                child: BlurSwitcher(
                  valueKey: pickedImage?.path ?? 'none',
                  alignment: Alignment.centerLeft,
                  blur: 6,
                  slide: 0.2,
                  child: pickedImage == null
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(18),
                                  child: Image.file(pickedImage,
                                      width: 88, height: 88, fit: BoxFit.cover),
                                ),
                                if (!asking)
                                  Positioned(
                                    right: 4,
                                    top: 4,
                                    child: _PressableScale(
                                      onTap: widget.onClearImage,
                                      child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withOpacity(0.55),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.close_rounded,
                                            color: Colors.white, size: 14),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
              // ---- input row ----
              Container(
                padding: EdgeInsets.all(4 * t),
                decoration: BoxDecoration(
                  color: Color.lerp(_blueLight.withOpacity(0), _blueLight, t),
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    _PressableScale(
                      onTap: asking ? () {} : widget.onPickImage,
                      child: Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.06),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.add_a_photo_rounded,
                            size: 20, color: Colors.black87),
                      ),
                    ),
                    Expanded(
                      child: TextField(
                        controller: widget.controller,
                        // NOT readOnly: that would close the keyboard. Typing
                        // while the question is open simply cancels it.
                        onChanged: (_) {
                          if (widget.asking) widget.onAiNo();
                        },
                        minLines: 1,
                        maxLines: 4,
                        cursorColor: AppColors.good,
                        textCapitalization: TextCapitalization.sentences,
                        style: const TextStyle(fontSize: 15.5),
                        decoration: const InputDecoration(
                          hintText: 'Describe your meal…',
                          hintStyle: TextStyle(color: Colors.black38),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 14, vertical: 13),
                        ),
                      ),
                    ),
                    // green circle with arrow  ->  "Yes" pill
                    _PressableScale(
                      onTap: asking ? widget.onAiYes : widget.onAnalyze,
                      child: Container(
                        width: btnWidth,
                        height: 46,
                        decoration: BoxDecoration(
                          color: AppColors.good,
                          borderRadius: BorderRadius.circular(23),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Opacity(
                              opacity: arrowOp,
                              child: const Icon(Icons.arrow_upward_rounded,
                                  size: 22, color: Colors.black87),
                            ),
                            Opacity(
                              opacity: yesOp,
                              child: const Text('Yes',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.black87)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bottom sheet for choosing camera / gallery.
class _ImageSourceSheet extends StatelessWidget {
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  const _ImageSourceSheet({required this.onCamera, required this.onGallery});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: _Card(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.15),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _Animated(
                    index: 0,
                    child: _SheetOption(
                      icon: Icons.camera_alt_rounded,
                      label: 'Camera',
                      color: AppColors.good,
                      onTap: onCamera,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Animated(
                    index: 1,
                    child: _SheetOption(
                      icon: Icons.photo_library_rounded,
                      label: 'Gallery',
                      color: AppColors.protein,
                      onTap: onGallery,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _SheetOption(
      {required this.icon,
        required this.label,
        required this.color,
        required this.onTap});

  @override
  Widget build(BuildContext context) {
    return _PressableScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18),
        decoration: BoxDecoration(
          color: color.withOpacity(0.14),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: color.withOpacity(0.35)),
        ),
        child: Column(
          children: [
            Icon(icon, color: Colors.black87, size: 26),
            const SizedBox(height: 8),
            Text(label,
                style: const TextStyle(
                    color: Colors.black87,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5)),
          ],
        ),
      ),
    );
  }
}

/// ---------------------------------------------------------------------
/// STAGE 2 — centered ring with your photo (or an icon) inside
/// ---------------------------------------------------------------------
class _LoadingStage extends StatelessWidget {
  final double progress;
  final String message;
  final File? image;
  const _LoadingStage({
    required this.progress,
    required this.message,
    required this.image,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 210,
              height: 210,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 210,
                    height: 210,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 10,
                      strokeCap: StrokeCap.round,
                      backgroundColor: Colors.black.withOpacity(0.08),
                      valueColor: const AlwaysStoppedAnimation(AppColors.good),
                    ),
                  ),
                  ClipOval(
                    child: Container(
                      width: 170,
                      height: 170,
                      color: AppColors.good.withOpacity(0.14),
                      child: image != null
                          ? Image.file(image!, fit: BoxFit.cover)
                          : const Icon(Icons.psychology_alt_rounded,
                          size: 64, color: Colors.black54),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            AnimatedNumberText(
              value: (progress * 100).clamp(0, 100).round(),
              suffix: '%',
              style: const TextStyle(
                  fontSize: 54, fontWeight: FontWeight.w800, letterSpacing: -2),
            ),
            const SizedBox(height: 10),
            BlurSwitcher(
              valueKey: message,
              duration: const Duration(milliseconds: 420),
              blur: 6,
              slide: 0.5,
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.black54, fontSize: 15, height: 1.3),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ---------------------------------------------------------------------
/// STAGE 3 — huge calorie number, proportional macro bar, edit grid,
/// sticky bottom action bar
/// ---------------------------------------------------------------------
class _ResultStage extends StatelessWidget {
  final String? note;
  final String? aiCredit;
  final TextEditingController descCtrl;
  final TextEditingController calCtrl;
  final TextEditingController proteinCtrl;
  final TextEditingController carbsCtrl;
  final TextEditingController fatCtrl;
  final VoidCallback onSave;
  final VoidCallback onDiscard;

  const _ResultStage({
    required this.note,
    required this.aiCredit,
    required this.descCtrl,
    required this.calCtrl,
    required this.proteinCtrl,
    required this.carbsCtrl,
    required this.fatCtrl,
    required this.onSave,
    required this.onDiscard,
  });

  Widget _pair(String l1, TextEditingController c1, Color a1, String l2,
      TextEditingController c2, Color a2) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _FieldLabel(l1),
              _FieldBox(controller: c1, numeric: true, accent: a1),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _FieldLabel(l2),
              _FieldBox(controller: c2, numeric: true, accent: a2),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              // ---- hero: giant live calorie number + macro bar ----
              _Animated(
                index: 0,
                child: AnimatedBuilder(
                  animation: Listenable.merge(
                      [calCtrl, proteinCtrl, carbsCtrl, fatCtrl]),
                  builder: (context, _) {
                    final cal = double.tryParse(calCtrl.text) ?? 0;
                    final p = double.tryParse(proteinCtrl.text) ?? 0;
                    final c = double.tryParse(carbsCtrl.text) ?? 0;
                    final f = double.tryParse(fatCtrl.text) ?? 0;
                    return _Card(
                      gradient: true,
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
                      child: Column(
                        children: [
                          const Text('Estimated',
                              style: TextStyle(
                                  color: Colors.black54, fontSize: 13)),
                          const SizedBox(height: 2),
                          AnimatedNumberText(
                            value: cal.round(),
                            style: const TextStyle(
                                fontSize: 76,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -3),
                          ),
                          const Text('kcal',
                              style: TextStyle(
                                  color: Colors.black54,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 20),
                          _MacroBar(protein: p, carbs: c, fat: f),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              _macroStat('Protein', p, AppColors.protein),
                              _macroStat('Carbs', c, AppColors.carbs),
                              _macroStat('Fat', f, AppColors.fat),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              if (note != null) ...[
                const SizedBox(height: 12),
                _Animated(
                  index: 1,
                  child: Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.orange.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.orange.withOpacity(0.4)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline_rounded,
                            color: Colors.orange, size: 16),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(note!,
                              style: const TextStyle(
                                  color: Colors.black87, fontSize: 12.5)),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (aiCredit != null) ...[
                const SizedBox(height: 12),
                _Animated(
                  index: 1,
                  child: Row(
                    children: [
                      const Icon(Icons.auto_awesome_rounded,
                          color: Colors.black45, size: 14),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(aiCredit!,
                            style: const TextStyle(
                                color: Colors.black54, fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 22),
              _Animated(
                index: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Fine-tune',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15.5)),
                    const SizedBox(height: 12),
                    const _FieldLabel('Description'),
                    _FieldBox(controller: descCtrl),
                    const SizedBox(height: 14),
                    _pair('Calories', calCtrl, AppColors.good, 'Protein g',
                        proteinCtrl, AppColors.protein),
                    const SizedBox(height: 14),
                    _pair('Carbs g', carbsCtrl, AppColors.carbs, 'Fat g',
                        fatCtrl, AppColors.fat),
                  ],
                ),
              ),
            ],
          ),
        ),
        // ---- sticky bottom action bar ----
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            border: Border(
                top: BorderSide(color: Colors.black.withOpacity(0.06))),
          ),
          child: _Animated(
            index: 3,
            child: Row(
              children: [
                _PressableScale(
                  onTap: onDiscard,
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border:
                      Border.all(color: Colors.black.withOpacity(0.15)),
                    ),
                    child: const Icon(Icons.refresh_rounded,
                        color: Colors.black87),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _PrimaryButton(
                    icon: Icons.check_circle_rounded,
                    label: 'Save to today',
                    onTap: onSave,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _macroStat(String label, double grams, Color color) {
    return Expanded(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(label,
                  style: const TextStyle(color: Colors.black54, fontSize: 12)),
            ],
          ),
          const SizedBox(height: 4),
          AnimatedNumberText(
            value: grams.round(),
            suffix: ' g',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// One horizontal bar split in 3 colored segments; segment widths animate
/// to match the share of protein / carbs / fat grams.
class _MacroBar extends StatelessWidget {
  final double protein;
  final double carbs;
  final double fat;
  const _MacroBar(
      {required this.protein, required this.carbs, required this.fat});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final total = protein + carbs + fat;
        final usable = box.maxWidth - 8; // two 4px gaps
        double w(double v) => total <= 0 ? 0 : usable * v / total;

        Widget seg(double width, Color color) => AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          width: width,
          height: 12,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
          ),
        );

        return Stack(
          children: [
            Container(
              height: 12,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.08),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            Row(
              children: [
                seg(w(protein), AppColors.protein),
                const SizedBox(width: 4),
                seg(w(carbs), AppColors.carbs),
                const SizedBox(width: 4),
                seg(w(fat), AppColors.fat),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 2),
      child: Text(text,
          style: const TextStyle(
              color: Colors.black54, fontSize: 12.5, fontWeight: FontWeight.w600)),
    );
  }
}

class _FieldBox extends StatelessWidget {
  final TextEditingController controller;
  final bool numeric;
  final Color accent;
  const _FieldBox(
      {required this.controller,
        this.numeric = false,
        this.accent = AppColors.good});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: numeric
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      cursorColor: accent,
      decoration: InputDecoration(
        filled: true,
        fillColor: Colors.black.withOpacity(0.04),
        contentPadding:
        const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: accent, width: 1.6),
        ),
      ),
    );
  }
}