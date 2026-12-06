import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import '../models/models.dart';
import '../services/db_service.dart';
import '../services/prefs_service.dart';
import '../theme.dart';

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  DailyGoals? _goals;
  List<FoodLog> _foods = [];
  List<WaterLog> _waters = [];
  List<SleepLog> _sleeps = [];
  List<WeightLog> _weights = [];
  final _weightCtrl = TextEditingController();

  @override
  void dispose() {
    _weightCtrl.dispose();
    super.dispose();
  }

  static const _days = 7;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final since = DateTime.now().subtract(const Duration(days: _days - 1));
    final sinceDay = DateTime(since.year, since.month, since.day);
    final goals = await PrefsService.instance.getGoals();
    final foods = await DbService.instance.foodSince(sinceDay);
    final waters = await DbService.instance.waterSince(sinceDay);
    final sleeps = await DbService.instance.sleepSince(sinceDay);
    final weights = await DbService.instance.allWeights();
    if (!mounted) return;
    setState(() {
      _goals = goals;
      _foods = foods;
      _waters = waters;
      _sleeps = sleeps;
      _weights = weights;
    });
  }

  Future<void> _logWeight() async {
    final v = double.tryParse(_weightCtrl.text.replaceAll(',', '.'));
    if (v == null || v < 20 || v > 400) return;
    await DbService.instance.insertWeight(WeightLog(date: DateTime.now(), kg: v));
    _weightCtrl.clear();
    _load();
  }

  List<DateTime> get _last7Days => List.generate(_days, (i) {
        final d = DateTime.now().subtract(Duration(days: _days - 1 - i));
        return DateTime(d.year, d.month, d.day);
      });

  double _sumFor(DateTime day, List<FoodLog> items, double Function(FoodLog) sel) {
    return items.where((f) => f.timestamp.year == day.year && f.timestamp.month == day.month && f.timestamp.day == day.day)
        .fold(0.0, (s, f) => s + sel(f));
  }

  int _waterFor(DateTime day) {
    return _waters.where((w) => w.timestamp.year == day.year && w.timestamp.month == day.month && w.timestamp.day == day.day)
        .fold(0, (s, w) => s + w.amountMl);
  }

  double _sleepFor(DateTime day) {
    final matches = _sleeps.where((s) => s.date.year == day.year && s.date.month == day.month && s.date.day == day.day);
    if (matches.isEmpty) return 0;
    return matches.first.duration.inMinutes / 60;
  }

  @override
  Widget build(BuildContext context) {
    if (_goals == null) return const Center(child: CircularProgressIndicator());
    final days = _last7Days;
    final goals = _goals!;

    final avgCal = days.map((d) => _sumFor(d, _foods, (f) => f.calories)).reduce((a, b) => a + b) / _days;
    final avgProtein = days.map((d) => _sumFor(d, _foods, (f) => f.proteinG)).reduce((a, b) => a + b) / _days;
    final avgWater = days.map((d) => _waterFor(d).toDouble()).reduce((a, b) => a + b) / _days;
    final avgSleep = days.map(_sleepFor).reduce((a, b) => a + b) / _days;

    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children:[
          SafeArea(child: SizedBox()),
          const Text('This week', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text('Last 7 days', style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 16),

          _AverageRow(avgCal: avgCal, avgProtein: avgProtein, avgWater: avgWater, avgSleep: avgSleep),
          const SizedBox(height: 20),

          _ChartCard(
            title: 'Calories vs goal',
            color: AppColors.primary,
            days: days,
            values: days.map((d) => _sumFor(d, _foods, (f) => f.calories)).toList(),
            goalLine: goals.calories,
          ),
          const SizedBox(height: 16),
          _ChartCard(
            title: 'Protein (g)',
            color: AppColors.protein,
            days: days,
            values: days.map((d) => _sumFor(d, _foods, (f) => f.proteinG)).toList(),
            goalLine: goals.proteinG,
          ),
          const SizedBox(height: 16),
          _ChartCard(
            title: 'Water (ml)',
            color: AppColors.water,
            days: days,
            values: days.map((d) => _waterFor(d).toDouble()).toList(),
            goalLine: goals.waterMl.toDouble(),
          ),
          const SizedBox(height: 16),
          _ChartCard(
            title: 'Sleep (hours)',
            color: AppColors.sleep,
            days: days,
            values: days.map(_sleepFor).toList(),
            goalLine: goals.sleepHours,
          ),
          const SizedBox(height: 24),

          const Text('Weight', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _weightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Log weight (kg)', border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  _logWeight(); // was referenced but never called
                },
                child: const Text('Save'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_weights.length >= 2)
            SizedBox(
              height: 180,
              child: LineChart(
                LineChartData(
                  gridData: const FlGridData(show: false),
                  titlesData: const FlTitlesData(show: false),
                  borderData: FlBorderData(show: false),
                  lineBarsData: [
                    LineChartBarData(
                      spots: [
                        for (int i = 0; i < _weights.length; i++)
                          FlSpot(i.toDouble(), _weights[i].kg),
                      ],
                      isCurved: true,
                      color: AppColors.good,
                      barWidth: 3,
                      dotData: const FlDotData(show: true),
                    ),
                  ],
                ),
              ),
            )
          else
            const Text('Log at least 2 weigh-ins to see your trend.', style: TextStyle(color: Colors.black38)),
          const SizedBox(height: 40),

          SafeArea(child: SizedBox()),
        ],
      ),
    );
  }
}

class _AverageRow extends StatelessWidget {
  final double avgCal, avgProtein, avgWater, avgSleep;
  const _AverageRow({required this.avgCal, required this.avgProtein, required this.avgWater, required this.avgSleep});

  @override
  Widget build(BuildContext context) {
    Widget stat(String label, String value, Color c) => Expanded(
          child: Column(
            children: [
              Text(value, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 18)),
              Text(label, style: const TextStyle(color: Colors.black54, fontSize: 11), textAlign: TextAlign.center),
            ],
          ),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          children: [
            stat('avg kcal/day', avgCal.toStringAsFixed(0), AppColors.primary),
            stat('avg protein g', avgProtein.toStringAsFixed(0), AppColors.protein),
            stat('avg water ml', avgWater.toStringAsFixed(0), AppColors.water),
            stat('avg sleep h', avgSleep.toStringAsFixed(1), AppColors.sleep),
          ],
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  final String title;
  final Color color;
  final List<DateTime> days;
  final List<double> values;
  final double goalLine;

  const _ChartCard({required this.title, required this.color, required this.days, required this.values, required this.goalLine});

  @override
  Widget build(BuildContext context) {
    final maxVal = [...values, goalLine].reduce((a, b) => a > b ? a : b) * 1.2;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            SizedBox(
              height: 140,
              child: BarChart(
                BarChartData(
                  maxY: maxVal <= 0 ? 1 : maxVal,
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (v, meta) {
                          final i = v.toInt();
                          if (i < 0 || i >= days.length) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(DateFormat('E').format(days[i]).substring(0, 1), style: const TextStyle(fontSize: 11, color: Colors.black54)),
                          );
                        },
                      ),
                    ),
                  ),
                  extraLinesData: ExtraLinesData(horizontalLines: [
                    HorizontalLine(y: goalLine, color: Colors.black38, strokeWidth: 1, dashArray: [6, 4]),
                  ]),
                  barGroups: [
                    for (int i = 0; i < values.length; i++)
                      BarChartGroupData(x: i, barRods: [
                        BarChartRodData(
                          toY: values[i],
                          color: values[i] >= goalLine ? AppColors.good : color,
                          width: 18,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ]),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
