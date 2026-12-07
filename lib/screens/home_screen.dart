import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/db_service.dart';
import '../services/prefs_service.dart';
import '../theme.dart';
import '../widgets/blur_animations.dart';
import '../widgets/macro_progress.dart';
import '../widgets/nudge_banner.dart';
import '../widgets/snack_check.dart';
import '../widgets/supplement_ui.dart';
import '../widgets/app_tour.dart';
import 'stats_screen.dart';
import 'supplements_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  DailyGoals? _goals;
  List<FoodLog> _foods = [];
  bool _demoSnack = false; // DEMO: long-press the nudge banner to force Snack Detective
  List<WaterLog> _waters = [];
  List<Supplement> _supplementDefs = [];
  List<SupplementLog> _supplements = [];
  String _userName = '';
  List<WeightLog> _weights = [];
  bool _loading = true;

  // Sections stagger in only on the very first load; later reloads
  // (pull to refresh, adding food) show new items without a delay.
  bool _loadedOnce = false;
  bool _stagger = true;

  late final ScrollController _scrollController = ScrollController();
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final goals = await PrefsService.instance.getGoals();
    final today = DateTime.now();
    final foods = await DbService.instance.foodForDay(today);
    final waters = await DbService.instance.waterForDay(today);
    final supplementDefs = await DbService.instance.allSupplements();
    final supplements = await DbService.instance.supplementsForDay(today);
    final userName = await PrefsService.instance.getUserName();
    final weights = await DbService.instance.allWeights();
    if (!mounted) return;
    final isFirst = !_loadedOnce;
    setState(() {
      _goals = goals;
      _foods = foods;
      _waters = waters;
      _supplementDefs = supplementDefs;
      _supplements = supplements;
      _userName = userName;
      _weights = weights;
      _loading = false;
      _stagger = isFirst;
      _loadedOnce = true;
    });
  }

  double get _calories => _foods.fold(0, (s, f) => s + f.calories);
  double get _protein => _foods.fold(0, (s, f) => s + f.proteinG);
  double get _carbs => _foods.fold(0, (s, f) => s + f.carbsG);
  double get _fat => _foods.fold(0, (s, f) => s + f.fatG);
  int get _water => _waters.fold(0, (s, w) => s + w.amountMl);

  /// Blur + fade + slide entrance, staggered by [index] on first load only.
  Widget _anim(int index, Widget child, {Key? key}) {
    final step = index > 10 ? 10 : index;
    return BlurFadeIn(
      key: key,
      delay: _stagger ? Duration(milliseconds: step * 70) : Duration.zero,
      child: child,
    );
  }

  Future<void> _toggleSupplement(Supplement sup) async {
    final taken = _supplements.any((l) => l.type == sup.id);
    if (taken) {
      // Tap again to undo an accidental check.
      await DbService.instance.deleteSupplementLogsForDay(sup.id, DateTime.now());
    } else {
      await DbService.instance.insertSupplementLog(
        SupplementLog(timestamp: DateTime.now(), type: sup.id),
      );
    }
    _load();
  }

  Future<void> _openSupplementManager() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const SupplementsScreen()));
    _load();
  }

  String get _greeting {
    final h = DateTime.now().hour;
    final hello = h < 5
        ? 'Still up?'
        : h < 12
        ? 'Good morning'
        : h < 17
        ? 'Good afternoon'
        : h < 21
        ? 'Good evening'
        : 'Winding down';
    // Name is optional (set in Settings).
    return _userName.isEmpty ? hello : '$hello,\n$_userName';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading || _goals == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final goals = _goals!;
    final latestWeight =
    _weights.isEmpty ? goals.startWeightKg : _weights.last.kg;
    final daysLeft = goals.targetDate.difference(DateTime.now()).inDays;
    // Works for gaining and for losing: distance left in the goal's direction.
    final gaining = goals.targetWeightKg >= goals.startWeightKg;
    final toGain = (gaining
        ? goals.targetWeightKg - latestWeight
        : latestWeight - goals.targetWeightKg)
        .clamp(0, 999);
    final totalGain = (goals.targetWeightKg - goals.startWeightKg);
    final weightProgress = totalGain.abs() < 0.001
        ? 1.0
        : (((latestWeight - goals.startWeightKg) / totalGain).clamp(0.0, 1.0))
        .toDouble();

    return Scaffold(
      body: Stack(
        children: [
          SafeArea(child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 140),
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                _anim(0, _buildHeader()),
                const SizedBox(height: 20),
                _anim(
                  1,
                  Center(
                    child: TourTarget(
                      id: TourIds.ring,
                      child: CalorieRing(consumed: _calories, goal: goals.calories),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                _anim(2, TourTarget(id: TourIds.macros, child: _buildMacroCard(goals))),
                const SizedBox(height: 20),
                _anim(
                  3,
                  GestureDetector(
                    onLongPress: () {
                      // turn off, then on again, so it can be re-triggered after answering
                      setState(() => _demoSnack = false);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() => _demoSnack = true);
                      });
                    },
                    child: NudgeBanner(
                      caloriesRemaining:
                      (goals.calories - _calories).clamp(0, double.infinity),
                      proteinRemaining:
                      (goals.proteinG - _protein).clamp(0, double.infinity),
                      calorieGoal: goals.calories,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                // Snack Detective: asks about extra food between meals
                // (feedback from Iroda Xasanova; AI-assisted).
                SnackCheck(
                  force: _demoSnack,
                  lastLogged: _foods.isEmpty
                      ? null
                      : _foods
                          .map((f) => f.timestamp)
                          .reduce((a, b) => a.isAfter(b) ? a : b),
                  onLogged: _load,
                ),
                _anim(
                  4,
                  _buildWeightCard(
                      goals, latestWeight, daysLeft, toGain, weightProgress),
                ),
                const SizedBox(height: 22),
                _anim(5, TourTarget(id: TourIds.supplements, child: _buildSupplementsHeader())),
                const SizedBox(height: 10),
                ..._buildSupplementRows(),
                const SizedBox(height: 22),
                _anim(9, _sectionTitle("Today's food log")),
                const SizedBox(height: 10),
                if (_foods.isEmpty)
                  _anim(10, _buildEmptyFoodState())
                else
                  ..._foods.asMap().entries.map(
                        (e) => _anim(
                      10 + e.key,
                      _FoodTile(
                        food: e.value,
                        onDelete: () async {
                          await DbService.instance.deleteFood(e.value.id);
                          _load();
                        },
                      ),
                      // Stable key: only newly added entries animate in.
                      key: ValueKey('food_${e.value.id}'),
                    ),
                  ),
              ],
            ),
          ), bottom: false,),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _greeting,
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
                decoration: BoxDecoration(
                    gradient: LinearGradient(
                        colors: [Color(0xFFFAEBFF), Color(0xFFE5EEFF)]
                    ),
                    borderRadius: BorderRadius.circular(20)
                ),
                height: 100,
                width: MediaQuery.of(context).size.width-120,
                padding: const EdgeInsets.only(left: 20),
              ),
              const SizedBox(height: 4),
              GestureDetector(
                  child: Container(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          DateFormat('MMM').format(DateTime.now()),
                          style: const TextStyle(color: Colors.black54, fontSize: 13),
                        ),

                        Text(
                          DateFormat('d').format(DateTime.now()),
                          style: const TextStyle(color: Colors.black54, fontSize: 28, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    decoration: BoxDecoration(
                        color: Color(0xFFE5EEFF),
                        borderRadius: BorderRadius.circular(20)
                    ),
                    height: 100,
                    width: 80,
                  ),
                  onTap: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => const StatsScreen(),
                    ).then((_) => _load()); // picks up newly logged weight
                  }
              )
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildWeightCard(DailyGoals goals, double latestWeight, int daysLeft,
      num toGain, double progress) {
    return Container(
      padding: const EdgeInsets.all(16),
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
          SizedBox(
            width: 54,
            height: 54,
            child: Stack(
              alignment: Alignment.center,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: progress),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => CircularProgressIndicator(
                    value: value,
                    strokeWidth: 5,
                    backgroundColor: Colors.black.withOpacity(0.12),
                    valueColor:
                    const AlwaysStoppedAnimation(AppColors.good),
                  ),
                ),
                BlurTextSwitcher(
                  text: '${(progress * 100).round()}%',
                  animateInitial: false,
                  maxBlur: 6,
                  stagger: const Duration(milliseconds: 40),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BlurTextSwitcher(
                  text:
                  '${latestWeight.toStringAsFixed(1)} kg → ${goals.targetWeightKg.toStringAsFixed(1)} kg',
                  animateInitial: false,
                  maxBlur: 8,
                  stagger: const Duration(milliseconds: 45),
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                BlurTextSwitcher(
                  text:
                  daysLeft < 0
                      ? '${toGain.toStringAsFixed(1)} kg to go · target date passed'
                      : '${toGain.toStringAsFixed(1)} kg to go · $daysLeft days left',
                  animateInitial: false,
                  maxBlur: 6,
                  stagger: const Duration(milliseconds: 30),
                  style: const TextStyle(color: Colors.black54, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMacroCard(DailyGoals goals) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Column(
        children: [
          MacroBar(
              label: 'Protein',
              value: _protein,
              goal: goals.proteinG,
              color: AppColors.protein),
          const SizedBox(height: 16),
          MacroBar(
              label: 'Carbs',
              value: _carbs,
              goal: goals.carbsG,
              color: AppColors.carbs),
          const SizedBox(height: 16),
          MacroBar(
              label: 'Fat', value: _fat, goal: goals.fatG, color: AppColors.fat),
          const SizedBox(height: 16),
          MacroBar(
            label: 'Water',
            value: _water.toDouble(),
            goal: goals.waterMl.toDouble(),
            color: AppColors.water,
            unit: 'ml',
          ),
        ],
      ),
    );
  }

  Widget _buildSupplementsHeader() {
    return Row(
      children: [
        Expanded(child: _sectionTitle('Supplements today')),
        IconButton(
          tooltip: 'Edit supplements',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.tune_rounded, size: 20, color: Colors.black54),
          onPressed: _openSupplementManager,
        ),
      ],
    );
  }

  List<Widget> _buildSupplementRows() {
    if (_supplementDefs.isEmpty) {
      return [
        _anim(
          6,
          _SupplementEmptyCard(
            text: 'Track the supplements you take',
            onTap: _openSupplementManager,
          ),
        ),
      ];
    }
    final today = DateTime.now();
    final due = _supplementDefs.where((s) => s.isDueOn(today)).toList();
    if (due.isEmpty) {
      return [
        _anim(
          6,
          _SupplementEmptyCard(
            text: 'Nothing scheduled today',
            onTap: _openSupplementManager,
          ),
        ),
      ];
    }
    return [
      for (int i = 0; i < due.length; i++)
        _anim(
          6 + i,
          _SupplementRow(
            label: due[i].label,
            icon: supplementIcon(due[i].iconKey),
            done: _supplements.any((l) => l.type == due[i].id),
            onTap: () => _toggleSupplement(due[i]),
          ),
          key: ValueKey('supp_${due[i].id}'),
        ),
    ];
  }

  Widget _sectionTitle(String text) => Text(
    text,
    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5),
  );

  Widget _buildEmptyFoodState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: Colors.white.withOpacity(0.06), style: BorderStyle.solid),
      ),
      child: const Column(
        children: [
          Icon(Icons.restaurant_rounded, color: Colors.black38, size: 30),
          SizedBox(height: 8),
          Text('Nothing logged yet',
              style: TextStyle(color: Colors.black38, fontSize: 13.5)),
        ],
      ),
    );
  }
}

class _SupplementRow extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool done;
  final VoidCallback onTap;

  const _SupplementRow({
    required this.label,
    required this.icon,
    required this.done,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: done
                  ? AppColors.good.withOpacity(0.10)
                  : AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: done
                    ? AppColors.good.withOpacity(0.4)
                    : Colors.black.withOpacity(0.06),
              ),
            ),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done
                        ? AppColors.good
                        : Colors.white.withOpacity(0.08),
                  ),
                  child: Icon(
                    done ? Icons.check_rounded : icon,
                    size: 18,
                    color: done ? Colors.black87 : Colors.black87,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      decoration: done ? TextDecoration.lineThrough : null,
                      color: done ? Colors.black54 : Colors.black,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SupplementEmptyCard extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  const _SupplementEmptyCard({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              const Icon(Icons.add_circle_outline_rounded, color: Colors.black45),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text,
                    style: const TextStyle(color: Colors.black54, fontSize: 14)),
              ),
              const Text('Edit',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}

class _FoodTile extends StatelessWidget {
  final FoodLog food;
  final VoidCallback onDelete;
  const _FoodTile({required this.food, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Dismissible(
        key: ValueKey(food.id),
        direction: DismissDirection.endToStart,
        background: Container(
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: Colors.redAccent.withOpacity(0.85),
            borderRadius: BorderRadius.circular(18),
          ),
          child: const Icon(Icons.delete_rounded, color: Colors.white),
        ),
        onDismissed: (_) => onDelete(),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withOpacity(0.06)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.protein.withOpacity(0.16),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.restaurant_rounded,
                    size: 18, color: AppColors.protein),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(food.description,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 14.5)),
                    const SizedBox(height: 2),
                    BlurTextSwitcher(
                      text:
                      '${DateFormat.Hm().format(food.timestamp)} · P${food.proteinG.toStringAsFixed(0)} C${food.carbsG.toStringAsFixed(0)} F${food.fatG.toStringAsFixed(0)}',
                      animateInitial: false,
                      maxBlur: 6,
                      stagger: const Duration(milliseconds: 25),
                      style: const TextStyle(
                          color: Colors.black38, fontSize: 12),
                    ),
                  ],
                ),
              ),
              BlurTextSwitcher(
                text: '${food.calories.toStringAsFixed(0)} kcal',
                animateInitial: false,
                maxBlur: 6,
                stagger: const Duration(milliseconds: 50),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}