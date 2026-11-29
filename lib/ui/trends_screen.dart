import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../analytics/baselines.dart';
import '../ble/r11m_protocol.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'widgets/verdict_card.dart';

class TrendsScreen extends StatelessWidget {
  const TrendsScreen({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final allNights = state.evaluation.nights;
    final verdict = VerdictCard(eval: state.evaluation, demoMode: state.demoMode);
    if (allNights.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          verdict,
          const SizedBox(height: 20),
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No 28-day trends yet.\nSync your R11M ring or enable Demo mode in Settings.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
            ),
          ),
        ],
      );
    }

    final windowNights = allNights.length > 28
        ? allNights.sublist(allNights.length - 28)
        : allNights;

    final stepsByDay = <String, int>{};
    for (final sp in state.sportIntervals) {
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(sp.startS));
      stepsByDay[k] = (stepsByDay[k] ?? 0) + sp.steps;
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        verdict,
        const SizedBox(height: 12),
        _RestingHrBaselineCard(nights: windowNights),
        const SizedBox(height: 12),
        _SleepDurationTrendCard(nights: windowNights),
        const SizedBox(height: 12),
        _StepsAndSpo2Card(nights: windowNights, stepsByDay: stepsByDay),
      ],
    );
  }
}

class _RestingHrBaselineCard extends StatelessWidget {
  const _RestingHrBaselineCard({required this.nights});

  final List<NightAnalysis> nights;

  @override
  Widget build(BuildContext context) {
    final upperSpots = <FlSpot>[];
    final lowerSpots = <FlSpot>[];
    final ewmaSpots = <FlSpot>[];
    final hrSpots = <FlSpot>[];
    final spotColors = <int, Color>{};

    var minY = 999.0;
    var maxY = 0.0;

    for (var i = 0; i < nights.length; i++) {
      final n = nights[i];
      final x = i.toDouble();
      if (n.bandHigh != null && n.bandLow != null) {
        upperSpots.add(FlSpot(x, n.bandHigh!));
        lowerSpots.add(FlSpot(x, n.bandLow!));
        minY = math.min(minY, n.bandLow!);
        maxY = math.max(maxY, n.bandHigh!);
      }
      if (n.baselineEwma != null) {
        ewmaSpots.add(FlSpot(x, n.baselineEwma!));
        minY = math.min(minY, n.baselineEwma!);
        maxY = math.max(maxY, n.baselineEwma!);
      }
      if (n.nocturnalHr != null) {
        final y = n.nocturnalHr!.restingHr;
        hrSpots.add(FlSpot(x, y));
        minY = math.min(minY, y);
        maxY = math.max(maxY, y);
        spotColors[hrSpots.length - 1] = switch (n.status) {
          BaselineStatus.illnessWatch => AppColors.coral,
          BaselineStatus.strain => AppColors.amber,
          BaselineStatus.learning =>
            n.excludedFromBaseline ? AppColors.amber : AppColors.deepBlue,
          BaselineStatus.optimal =>
            n.excludedFromBaseline ? AppColors.amber : AppColors.teal,
        };
      }
    }

    if (hrSpots.isEmpty) {
      return const HairlineCard(
        child: Text(
          'No nocturnal HR samples available for 28-day trend.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
        ),
      );
    }

    final yLow = (minY - 4).floorToDouble();
    final yHigh = (maxY + 4).ceilToDouble();

    final hasBand = upperSpots.length >= 2 && lowerSpots.length >= 2;

    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '28-Day Nocturnal Resting HR',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Shaded band: personal EWMA ± 1 MAD (tagged days excluded)',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 210,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: math.max(1, nights.length - 1).toDouble(),
                minY: yLow,
                maxY: yHigh,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => const FlLine(
                    color: AppColors.hairline,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 34,
                      getTitlesWidget: (val, _) => Text(
                        '${val.toInt()}',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 22,
                      interval: math.max(1, (nights.length / 4).floorToDouble()),
                      getTitlesWidget: (val, _) {
                        final idx = val.round();
                        if (idx < 0 || idx >= nights.length) {
                          return const SizedBox.shrink();
                        }
                        final key = nights[idx].dayKey;
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            key.substring(5),
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => AppColors.cardElevated,
                    getTooltipItems: (touched) {
                      return touched.map((spot) {
                        if (spot.barIndex != (hasBand ? 3 : 1)) return null;
                        final idx = spot.x.round().clamp(0, nights.length - 1);
                        final n = nights[idx];
                        final tagNote = n.tags.isNotEmpty
                            ? '\n${n.tags.join(', ')}'
                            : '';
                        return LineTooltipItem(
                          '${n.dayKey}\n${spot.y.toStringAsFixed(1)} bpm$tagNote',
                          const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        );
                      }).toList();
                    },
                  ),
                ),
                betweenBarsData: hasBand
                    ? [
                        BetweenBarsData(
                          fromIndex: 0,
                          toIndex: 1,
                          color: AppColors.teal.withValues(alpha: 0.14),
                        ),
                      ]
                    : const [],
                lineBarsData: [
                  if (hasBand) ...[
                    LineChartBarData(
                      spots: upperSpots,
                      isCurved: true,
                      color: Colors.transparent,
                      barWidth: 0,
                      dotData: const FlDotData(show: false),
                    ),
                    LineChartBarData(
                      spots: lowerSpots,
                      isCurved: true,
                      color: Colors.transparent,
                      barWidth: 0,
                      dotData: const FlDotData(show: false),
                    ),
                  ],
                  LineChartBarData(
                    spots: ewmaSpots,
                    isCurved: true,
                    color: AppColors.teal.withValues(alpha: 0.55),
                    barWidth: 1.5,
                    dashArray: [5, 4],
                    dotData: const FlDotData(show: false),
                  ),
                  LineChartBarData(
                    spots: hrSpots,
                    isCurved: false,
                    color: AppColors.textPrimary.withValues(alpha: 0.85),
                    barWidth: 2,
                    dotData: FlDotData(
                      show: true,
                      getDotPainter: (spot, _, _, index) => FlDotCirclePainter(
                        radius: 3.4,
                        color: spotColors[index] ?? AppColors.teal,
                        strokeWidth: 1,
                        strokeColor: AppColors.canvas,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SleepDurationTrendCard extends StatelessWidget {
  const _SleepDurationTrendCard({required this.nights});

  final List<NightAnalysis> nights;

  @override
  Widget build(BuildContext context) {
    final groups = <BarChartGroupData>[];
    var maxHours = 8.0;

    for (var i = 0; i < nights.length; i++) {
      final s = nights[i].session;
      final deepH = s.deepS / 3600.0;
      final remH = s.remS / 3600.0;
      final lightH = s.lightS / 3600.0;
      final sumH = deepH + remH + lightH;
      final totalH = sumH > 0
          ? sumH
          : math.max(0.0, (s.endS - s.startS) / 3600.0);
      maxHours = math.max(maxHours, totalH + 1.0);

      groups.add(
        BarChartGroupData(
          x: i,
          barRods: [
            BarChartRodData(
              toY: totalH,
              width: nights.length > 20 ? 7 : 11,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
              rodStackItems: sumH > 0
                  ? [
                      BarChartRodStackItem(0, deepH, AppColors.deepBlue),
                      BarChartRodStackItem(
                        deepH,
                        deepH + remH,
                        AppColors.teal,
                      ),
                      BarChartRodStackItem(
                        deepH + remH,
                        sumH,
                        AppColors.lightSlate,
                      ),
                    ]
                  : [
                      BarChartRodStackItem(0, totalH, AppColors.lightSlate),
                    ],
            ),
          ],
        ),
      );
    }

    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '28-Day Sleep Architecture',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          const Text(
            'Stacked hours: Deep (blue), REM (teal), Light (slate)',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 175,
            child: BarChart(
              BarChartData(
                maxY: maxHours.ceilToDouble(),
                minY: 0,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => const FlLine(
                    color: AppColors.hairline,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => AppColors.cardElevated,
                    getTooltipItem: (group, _, rod, _) {
                      final n = nights[group.x.clamp(0, nights.length - 1)];
                      return BarTooltipItem(
                        '${n.dayKey}\n${rod.toY.toStringAsFixed(1)}h',
                        const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    },
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: 2,
                      getTitlesWidget: (v, _) => Text(
                        '${v.toInt()}h',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 22,
                      getTitlesWidget: (v, _) {
                        final idx = v.round();
                        if (idx < 0 || idx >= nights.length) {
                          return const SizedBox.shrink();
                        }
                        if (idx != 0 &&
                            idx != nights.length - 1 &&
                            idx % 7 != 0) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            nights[idx].dayKey.substring(5),
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: groups,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepsAndSpo2Card extends StatelessWidget {
  const _StepsAndSpo2Card({
    required this.nights,
    required this.stepsByDay,
  });

  final List<NightAnalysis> nights;
  final Map<String, int> stepsByDay;

  @override
  Widget build(BuildContext context) {
    final spo2Values = nights
        .where((n) => n.medianSpo2 != null)
        .map((n) => n.medianSpo2!)
        .toList();
    final avgSpo2 = spo2Values.isEmpty
        ? null
        : spo2Values.reduce((a, b) => a + b) / spo2Values.length;

    final stepBars = <BarChartGroupData>[];
    var maxSteps = 10000.0;
    for (var i = 0; i < nights.length; i++) {
      final st = (stepsByDay[nights[i].dayKey] ?? 0).toDouble();
      maxSteps = math.max(maxSteps, st * 1.15);
      stepBars.add(
        BarChartGroupData(
          x: i,
          barRods: [
            BarChartRodData(
              toY: st,
              width: nights.length > 20 ? 7 : 11,
              color: AppColors.amber.withValues(alpha: 0.8),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            ),
          ],
        ),
      );
    }

    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '28-Day Daily Steps',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                avgSpo2 != null
                    ? '28d SpO2 avg ${avgSpo2.toStringAsFixed(1)}%'
                    : 'No SpO2 history yet',
                style: const TextStyle(
                  color: AppColors.teal,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 130,
            child: BarChart(
              BarChartData(
                minY: 0,
                maxY: maxSteps,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => const FlLine(
                    color: AppColors.hairline,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  bottomTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 36,
                      interval: 5000,
                      getTitlesWidget: (v, _) => Text(
                        '${(v / 1000).toStringAsFixed(0)}k',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ),
                ),
                barGroups: stepBars,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
