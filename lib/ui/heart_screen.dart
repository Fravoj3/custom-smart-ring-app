import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../analytics/baselines.dart';
import '../analytics/wellness_metrics.dart';
import '../ble/r11m_protocol.dart';
import '../data/local_db.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'widgets/dot_widgets.dart';

enum _HeartRange {
  day('Day'),
  week('Week'),
  month('Month');

  const _HeartRange(this.label);
  final String label;
}

class HeartScreen extends StatefulWidget {
  const HeartScreen({super.key, required this.state});

  final AppState state;

  @override
  State<HeartScreen> createState() => _HeartScreenState();
}

class _HeartScreenState extends State<HeartScreen> {
  _HeartRange _range = _HeartRange.day;
  int _dayOffsetFromEnd = 0;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final byDay = <String, List<R11mHrRecord>>{};
    for (final hr in state.hrSamples) {
      if (hr.bpm <= 25) continue;
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(hr.timestampS));
      byDay.putIfAbsent(k, () => <R11mHrRecord>[]).add(hr);
    }

    final sortedDays = byDay.keys.toList()..sort();
    final dayIdx = sortedDays.isEmpty
        ? -1
        : (sortedDays.length - 1 - _dayOffsetFromEnd)
            .clamp(0, sortedDays.length - 1);
    final selectedDayKey =
        dayIdx >= 0 ? sortedDays[dayIdx] : state.activeDayKey;
    final dayHrs = List<R11mHrRecord>.of(
      byDay[selectedDayKey] ?? const <R11mHrRecord>[],
    )..sort((a, b) => a.timestampS.compareTo(b.timestampS));

    final periodDaysCount = switch (_range) {
      _HeartRange.day => 1,
      _HeartRange.week => 7,
      _HeartRange.month => 28,
    };
    final nowDate = DateTime.now();
    final todayLocal = DateTime(nowDate.year, nowDate.month, nowDate.day);
    final periodDays = _range == _HeartRange.day
        ? <String>[selectedDayKey]
        : <String>[
            for (var i = periodDaysCount - 1; i >= 0; i--)
              dayKeyFromLocalDate(todayLocal.subtract(Duration(days: i))),
          ];
    final periodHrs = _range == _HeartRange.day
        ? dayHrs
        : [
            for (final dk in periodDays) ...(byDay[dk] ?? const <R11mHrRecord>[]),
          ];

    final vitalsBanner = _CurrentVitalsBanner(state: state);
    final periodBar = _HeartPeriodBar(
      range: _range,
      dayKey: selectedDayKey,
      canPrev: _range == _HeartRange.day && dayIdx > 0,
      canNext: _range == _HeartRange.day &&
          dayIdx >= 0 &&
          dayIdx < sortedDays.length - 1,
      onRangeChanged: (r) => setState(() => _range = r),
      onPrev: () => setState(() {
        _dayOffsetFromEnd = sortedDays.length - 1 - (dayIdx - 1);
      }),
      onNext: () => setState(() {
        _dayOffsetFromEnd = sortedDays.length - 1 - (dayIdx + 1);
      }),
    );

    final hrCard = _range == _HeartRange.day
        ? _DailyHeartRateChartCard(
            dayKey: selectedDayKey,
            samples: dayHrs,
            state: state,
          )
        : _MultiDayHeartComparisonCard(
            days: periodDays,
            byDay: byDay,
            state: state,
          );

    final zonesCard = _HeartZonesCard(samples: periodHrs, state: state);
    final bpSpo2Card = _BpAndSpo2ChartCard(
      range: _range,
      selectedDayKey: selectedDayKey,
      state: state,
    );
    final liveCard = _LiveHeartCard(state: state);

    final unifiedPeriodCard = HairlineCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          periodBar,
          const SizedBox(height: 14),
          const Divider(height: 1, color: AppColors.hairline),
          const SizedBox(height: 14),
          hrCard,
          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.hairline),
          const SizedBox(height: 14),
          zonesCard,
          const SizedBox(height: 16),
          const Divider(height: 1, color: AppColors.hairline),
          const SizedBox(height: 14),
          bpSpo2Card,
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 768;
        final isWideDesktop = constraints.maxWidth >= 1024;
        if (isDesktop) {
          final mainArea = HairlineCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                periodBar,
                const SizedBox(height: 16),
                const DottedDivider(),
                const SizedBox(height: 16),
                hrCard,
                const SizedBox(height: 16),
                const DottedDivider(),
                const SizedBox(height: 16),
                zonesCard,
              ],
            ),
          );
          final rightCol = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              liveCard,
              const SizedBox(height: 20),
              HairlineCard(
                padding: const EdgeInsets.all(18),
                child: bpSpo2Card,
              ),
            ],
          );

          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
            children: [
              vitalsBanner,
              const SizedBox(height: 24),
              if (isWideDesktop)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 8, child: mainArea),
                    const SizedBox(width: 24),
                    Expanded(flex: 4, child: rightCol),
                  ],
                )
              else ...[
                mainArea,
                const SizedBox(height: 24),
                rightCol,
              ],
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            vitalsBanner,
            const SizedBox(height: 12),
            liveCard,
            const SizedBox(height: 12),
            unifiedPeriodCard,
          ],
        );
      },
    );
  }
}

class _CurrentVitalsBanner extends StatelessWidget {
  const _CurrentVitalsBanner({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final hr = state.latestHrBpm;
    final bp = state.latestBp;
    final spo2 = state.latestSpo2Pct;
    final stress = state.currentStressIndex;

    final items = [
      (
        label: 'HEART RATE',
        value: hr != null ? '$hr bpm' : '--',
        color: AppColors.nothingRed,
      ),
      (
        label: 'BLOOD PRESSURE',
        value: bp != null ? '${bp.sbp}/${bp.dbp}' : '--',
        color: AppColors.deepBlue,
      ),
      (
        label: 'SPO2',
        value: spo2 != null ? '$spo2%' : '--',
        color: AppColors.teal,
      ),
      (
        label: 'STRESS INDEX',
        value: stress != null ? '${stress.score} · ${stress.label}' : '--',
        color: stress != null && stress.score > 55
            ? AppColors.amber
            : AppColors.teal,
      ),
    ];

    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 640) {
            return Row(
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  Expanded(
                    child: _TopVitalCell(
                      label: items[i].label,
                      value: items[i].value,
                      color: items[i].color,
                    ),
                  ),
                  if (i < items.length - 1) const SizedBox(width: 12),
                ],
              ],
            );
          }
          return Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _TopVitalCell(
                      label: items[0].label,
                      value: items[0].value,
                      color: items[0].color,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _TopVitalCell(
                      label: items[1].label,
                      value: items[1].value,
                      color: items[1].color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(height: 1, color: AppColors.hairline),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _TopVitalCell(
                      label: items[2].label,
                      value: items[2].value,
                      color: items[2].color,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _TopVitalCell(
                      label: items[3].label,
                      value: items[3].value,
                      color: items[3].color,
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TopVitalCell extends StatelessWidget {
  const _TopVitalCell({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: AppText.monoLabel(
                  color: AppColors.textSecondary,
                  size: 9.5,
                  spacing: 0.9,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: AppText.heroNumber(
              size: 26 * AppScale.desktopFactor(context),
            ),
          ),
        ),
      ],
    );
  }
}

class _FlatSection extends StatelessWidget {
  const _FlatSection({this.padding, required this.child});

  final EdgeInsetsGeometry? padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class _HeartPeriodBar extends StatelessWidget {
  const _HeartPeriodBar({
    required this.range,
    required this.dayKey,
    required this.canPrev,
    required this.canNext,
    required this.onRangeChanged,
    required this.onPrev,
    required this.onNext,
  });

  final _HeartRange range;
  final String dayKey;
  final bool canPrev;
  final bool canNext;
  final ValueChanged<_HeartRange> onRangeChanged;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return _FlatSection(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        children: [
          Container(
            height: 36,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Row(
              children: [
                for (final r in _HeartRange.values)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => onRangeChanged(r),
                      child: Container(
                        decoration: BoxDecoration(
                          color: range == r
                              ? AppColors.cardElevated
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                          border: range == r
                              ? Border.all(color: AppColors.hairlineStrong)
                              : null,
                        ),
                        child: Center(
                          child: Text(
                            r.label,
                            style: TextStyle(
                              color: range == r
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                              fontSize: 13,
                              fontWeight:
                                  range == r ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (range == _HeartRange.day) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: canPrev ? onPrev : null,
                  icon: const Icon(Icons.chevron_left, size: 20),
                ),
                Expanded(
                  child: Text(
                    dayKey,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: canNext ? onNext : null,
                  icon: const Icon(Icons.chevron_right, size: 20),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DailyHeartRateChartCard extends StatelessWidget {
  const _DailyHeartRateChartCard({
    required this.dayKey,
    required this.samples,
    required this.state,
  });

  final String dayKey;
  final List<R11mHrRecord> samples;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final calibrated = samples.map((s) => state.calibrateHr(s.bpm)).toList();
    final minHr = calibrated.isEmpty ? null : calibrated.reduce(math.min);
    final maxHr = calibrated.isEmpty ? null : calibrated.reduce(math.max);
    final avgHr = calibrated.isEmpty
        ? null
        : (calibrated.reduce((a, b) => a + b) / calibrated.length).round();

    final spots = <FlSpot>[];
    for (var i = 0; i < samples.length; i++) {
      final dt = ringSecondsToLocalDateTime(samples[i].timestampS);
      final hourX = dt.hour + dt.minute / 60.0;
      spots.add(FlSpot(hourX, calibrated[i].toDouble()));
    }

    final minY = minHr != null ? math.max(35.0, (minHr - 8).toDouble()) : 40.0;
    final maxY = maxHr != null ? math.min(200.0, (maxHr + 10).toDouble()) : 130.0;

    return _FlatSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.favorite, color: AppColors.coral, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '24h Heart Rate',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                dayKey,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              _StatBadge(
                label: 'Min',
                value: minHr != null ? '$minHr bpm' : '--',
                color: AppColors.deepBlue,
              ),
              _StatBadge(
                label: 'Avg',
                value: avgHr != null ? '$avgHr bpm' : '--',
                color: AppColors.teal,
              ),
              _StatBadge(
                label: 'Peak',
                value: maxHr != null ? '$maxHr bpm' : '--',
                color: AppColors.coral,
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (spots.length < 2)
            const SizedBox(
              height: 170,
              child: Center(
                child: Text(
                  'No heart rate samples recorded for this date.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
              ),
            )
          else
            SizedBox(
              height: 190,
              child: LineChart(
                LineChartData(
                  minX: 0,
                  maxX: 24,
                  minY: minY,
                  maxY: maxY,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: 20,
                    getDrawingHorizontalLine: (_) => const FlLine(
                      color: AppColors.hairline,
                      strokeWidth: 1,
                      dashArray: [2, 4],
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipColor: (_) => AppColors.cardElevated,
                      getTooltipItems: (touchedSpots) => touchedSpots.map((s) {
                        final h = s.x.floor();
                        final m = ((s.x - h) * 60).round() % 60;
                        return LineTooltipItem(
                          '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')} · ${s.y.round()} BPM',
                          AppText.monoLabel(
                            color: AppColors.textPrimary,
                            size: 10,
                            spacing: 0.6,
                          ),
                        );
                      }).toList(),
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
                        reservedSize: 34,
                        interval: 20,
                        getTitlesWidget: (v, _) => Text(
                          '${v.toInt()}',
                          style: AppText.monoLabel(
                            color: AppColors.textMuted,
                            size: 9,
                            spacing: 0.3,
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 22,
                        interval: 6,
                        getTitlesWidget: (v, _) => Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${v.toInt().toString().padLeft(2, '0')}:00',
                            style: AppText.monoLabel(
                              color: AppColors.textMuted,
                              size: 9,
                              spacing: 0.3,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: spots,
                      isCurved: true,
                      barWidth: 2.0,
                      color: AppColors.textPrimary,
                      dotData: FlDotData(
                        show: maxHr != null,
                        checkToShowDot: (spot, _) =>
                            maxHr != null && spot.y.round() == maxHr,
                        getDotPainter: (spot, percent, barData, index) =>
                            FlDotCirclePainter(
                          radius: 4.5,
                          color: AppColors.nothingRed,
                          strokeWidth: 0,
                        ),
                      ),
                      belowBarData: BarAreaData(show: false),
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

class _MultiDayHeartComparisonCard extends StatelessWidget {
  const _MultiDayHeartComparisonCard({
    required this.days,
    required this.byDay,
    required this.state,
  });

  final List<String> days;
  final Map<String, List<R11mHrRecord>> byDay;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final p10Spots = <FlSpot>[];
    final avgSpots = <FlSpot>[];
    final p90Spots = <FlSpot>[];
    var minY = 999.0;
    var maxY = 0.0;

    for (var i = 0; i < days.length; i++) {
      final list = byDay[days[i]] ?? const <R11mHrRecord>[];
      if (list.isEmpty) continue;
      final vals = list.map((e) => state.calibrateHr(e.bpm)).toList()..sort();
      final p10 = percentileSorted(vals, 0.10);
      final p90 = percentileSorted(vals, 0.90);
      final avg = vals.reduce((a, b) => a + b) / vals.length;
      final x = i.toDouble();
      p10Spots.add(FlSpot(x, p10));
      avgSpots.add(FlSpot(x, avg));
      p90Spots.add(FlSpot(x, p90));
      minY = math.min(minY, p10);
      maxY = math.max(maxY, p90);
    }

    final lo = minY < 999 ? math.max(35.0, minY - 6) : 45.0;
    final hi = maxY > 0 ? math.min(180.0, maxY + 8) : 130.0;

    return _FlatSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Daily HR Comparison (Avg / 10% Min / 10% Max)',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          const Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _LegendItem(color: AppColors.teal, label: '10% Min (p10)'),
              _LegendItem(color: AppColors.amber, label: 'Average'),
              _LegendItem(color: AppColors.coral, label: '10% Max (p90)'),
            ],
          ),
          const SizedBox(height: 14),
          if (avgSpots.length < 2)
            const SizedBox(
              height: 160,
              child: Center(
                child: Text(
                  'Sync at least 2 days of HR data to compare.',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
              ),
            )
          else
            SizedBox(
              height: 190,
              child: LineChart(
                LineChartData(
                  minX: 0,
                  maxX: math.max(1, days.length - 1).toDouble(),
                  minY: lo,
                  maxY: hi,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: 20,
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
                        interval: 20,
                        getTitlesWidget: (v, _) => Text(
                          '${v.toInt()}',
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
                        interval: days.length <= 7 ? 1 : 7,
                        getTitlesWidget: (v, _) {
                          final i = v.round();
                          if (i < 0 || i >= days.length) {
                            return const SizedBox.shrink();
                          }
                          final p = days[i].split('-');
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              p.length == 3 ? '${p[1]}/${p[2]}' : days[i],
                              style: const TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 9,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  lineBarsData: [
                    LineChartBarData(
                      spots: p90Spots,
                      isCurved: true,
                      color: AppColors.coral,
                      barWidth: 2.0,
                      dotData: FlDotData(show: days.length <= 7),
                    ),
                    LineChartBarData(
                      spots: avgSpots,
                      isCurved: true,
                      color: AppColors.amber,
                      barWidth: 2.6,
                      dotData: FlDotData(show: days.length <= 7),
                    ),
                    LineChartBarData(
                      spots: p10Spots,
                      isCurved: true,
                      color: AppColors.teal,
                      barWidth: 2.0,
                      dotData: FlDotData(show: days.length <= 7),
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

class _HeartZonesCard extends StatelessWidget {
  const _HeartZonesCard({required this.samples, required this.state});

  final List<R11mHrRecord> samples;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    var rest = 0;
    var light = 0;
    var moderate = 0;
    var vigorous = 0;

    for (final s in samples) {
      final bpm = state.calibrateHr(s.bpm);
      if (bpm < 60) {
        rest++;
      } else if (bpm < 90) {
        light++;
      } else if (bpm < 120) {
        moderate++;
      } else {
        vigorous++;
      }
    }
    final total = math.max(1, rest + light + moderate + vigorous);

    return _FlatSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Heart Rate Zones',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${samples.length} measured readings',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 12,
              child: Row(
                children: [
                  if (rest > 0)
                    Expanded(
                      flex: rest,
                      child: Container(color: AppColors.deepBlue),
                    ),
                  if (light > 0)
                    Expanded(
                      flex: light,
                      child: Container(color: AppColors.teal),
                    ),
                  if (moderate > 0)
                    Expanded(
                      flex: moderate,
                      child: Container(color: AppColors.amber),
                    ),
                  if (vigorous > 0)
                    Expanded(
                      flex: vigorous,
                      child: Container(color: AppColors.coral),
                    ),
                  if (samples.isEmpty)
                    Expanded(
                      child: Container(color: AppColors.cardElevated),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _ZoneRow('Resting (<60)', rest, total, AppColors.deepBlue),
          const SizedBox(height: 6),
          _ZoneRow('Light (60–89)', light, total, AppColors.teal),
          const SizedBox(height: 6),
          _ZoneRow('Moderate (90–119)', moderate, total, AppColors.amber),
          const SizedBox(height: 6),
          _ZoneRow('Vigorous (120+)', vigorous, total, AppColors.coral),
        ],
      ),
    );
  }
}

class _ZoneRow extends StatelessWidget {
  const _ZoneRow(this.label, this.count, this.total, this.color);

  final String label;
  final int count;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final pct = ((count / total) * 100).round();
    return Row(
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ),
        Text(
          '$count ($pct%)',
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _BpAndSpo2ChartCard extends StatelessWidget {
  const _BpAndSpo2ChartCard({
    required this.range,
    required this.selectedDayKey,
    required this.state,
  });

  final _HeartRange range;
  final String selectedDayKey;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final allSamples = List<Spo2Sample>.of(state.spo2Samples)
      ..sort((a, b) => a.timestampS.compareTo(b.timestampS));

    final sbpSpots = <FlSpot>[];
    final dbpSpots = <FlSpot>[];
    final spo2Spots = <FlSpot>[];
    final xLabels = <String>[];

    if (range == _HeartRange.day) {
      final daySamples = allSamples
          .where(
            (s) =>
                dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.timestampS)) ==
                selectedDayKey,
          )
          .toList();
      final list = daySamples.isNotEmpty
          ? daySamples
          : (allSamples.length > 24
              ? allSamples.sublist(allSamples.length - 24)
              : allSamples);
      for (var i = 0; i < list.length; i++) {
        final s = list[i];
        final dt = ringSecondsToLocalDateTime(s.timestampS);
        final x = dt.hour + dt.minute / 60.0;
        if ((s.sbp ?? 0) > 0 && (s.dbp ?? 0) > 0) {
          sbpSpots.add(FlSpot(x, state.calibrateSbp(s.sbp!).toDouble()));
          dbpSpots.add(FlSpot(x, state.calibrateDbp(s.dbp!).toDouble()));
        }
        if (s.spo2 > 0) {
          spo2Spots.add(FlSpot(x, state.calibrateSpo2(s.spo2).toDouble()));
        }
      }
    } else {
      final byDay = <String, List<Spo2Sample>>{};
      for (final s in allSamples) {
        final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.timestampS));
        byDay.putIfAbsent(k, () => <Spo2Sample>[]).add(s);
      }
      final limit = range == _HeartRange.week ? 7 : 28;
      final nowDate = DateTime.now();
      final todayLocal = DateTime(nowDate.year, nowDate.month, nowDate.day);
      final window = <String>[
        for (var i = limit - 1; i >= 0; i--)
          dayKeyFromLocalDate(todayLocal.subtract(Duration(days: i))),
      ];
      for (var i = 0; i < window.length; i++) {
        xLabels.add(window[i]);
        final list = byDay[window[i]] ?? const <Spo2Sample>[];
        final bps = list.where((s) => (s.sbp ?? 0) > 0 && (s.dbp ?? 0) > 0).toList();
        if (bps.isNotEmpty) {
          final avgSbp =
              bps.map((s) => state.calibrateSbp(s.sbp!)).reduce((a, b) => a + b) /
                  bps.length;
          final avgDbp =
              bps.map((s) => state.calibrateDbp(s.dbp!)).reduce((a, b) => a + b) /
                  bps.length;
          sbpSpots.add(FlSpot(i.toDouble(), avgSbp));
          dbpSpots.add(FlSpot(i.toDouble(), avgDbp));
        }
        final o2s = list.where((s) => s.spo2 > 0).toList();
        if (o2s.isNotEmpty) {
          final avgO2 =
              o2s.map((s) => state.calibrateSpo2(s.spo2)).reduce((a, b) => a + b) /
                  o2s.length;
          spo2Spots.add(FlSpot(i.toDouble(), avgO2));
        }
      }
    }

    final latestBp = state.latestBp;
    final latestO2 = state.latestSpo2Pct;

    return _FlatSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Blood Pressure & SpO2 History',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (latestBp != null)
                Text(
                  '${latestBp.sbp}/${latestBp.dbp} mmHg'
                  '${latestO2 != null ? ' • $latestO2%' : ''}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          const Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _LegendItem(color: AppColors.coral, label: 'Systolic BP (SBP)'),
              _LegendItem(color: AppColors.deepBlue, label: 'Diastolic BP (DBP)'),
              _LegendItem(color: AppColors.teal, label: 'Blood Oxygen (SpO2 %)'),
            ],
          ),
          const SizedBox(height: 14),
          if (sbpSpots.isEmpty && spo2Spots.isEmpty)
            const SizedBox(
              height: 120,
              child: Center(
                child: Text(
                  'Sync HistoryAll (05 18) or save a live measurement to populate BP & SpO2.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
              ),
            )
          else ...[
            if (sbpSpots.isNotEmpty)
              SizedBox(
                height: 145,
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: range == _HeartRange.day
                        ? 24
                        : math.max(1, xLabels.length - 1).toDouble(),
                    minY: 50,
                    maxY: 165,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval: 30,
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
                          reservedSize: 34,
                          interval: 30,
                          getTitlesWidget: (v, _) => Text(
                            '${v.toInt()}',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        ),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: sbpSpots,
                        isCurved: true,
                        color: AppColors.coral,
                        barWidth: 2.2,
                        dotData: FlDotData(show: sbpSpots.length <= 12),
                      ),
                      LineChartBarData(
                        spots: dbpSpots,
                        isCurved: true,
                        color: AppColors.deepBlue,
                        barWidth: 2.2,
                        dotData: FlDotData(show: dbpSpots.length <= 12),
                      ),
                    ],
                  ),
                ),
              ),
            if (spo2Spots.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 105,
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: range == _HeartRange.day
                        ? 24
                        : math.max(1, xLabels.length - 1).toDouble(),
                    minY: 88,
                    maxY: 100,
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval: 4,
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
                          interval: 4,
                          getTitlesWidget: (v, _) => Text(
                            '${v.toInt()}%',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 9,
                            ),
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 20,
                          interval: range == _HeartRange.day
                              ? 6
                              : (xLabels.length <= 7 ? 1 : 7),
                          getTitlesWidget: (v, _) {
                            if (range == _HeartRange.day) {
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${v.toInt().toString().padLeft(2, '0')}:00',
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 9,
                                  ),
                                ),
                              );
                            }
                            final i = v.round();
                            if (i < 0 || i >= xLabels.length) {
                              return const SizedBox.shrink();
                            }
                            final p = xLabels[i].split('-');
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                p.length == 3 ? '${p[1]}/${p[2]}' : xLabels[i],
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 9,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: spo2Spots,
                        isCurved: true,
                        color: AppColors.teal,
                        barWidth: 2.2,
                        dotData: FlDotData(show: spo2Spots.length <= 12),
                        belowBarData: BarAreaData(
                          show: true,
                          color: AppColors.teal.withValues(alpha: 0.12),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _LiveHeartCard extends StatelessWidget {
  const _LiveHeartCard({required this.state});

  final AppState state;

  Future<void> _openSensorPopup(
    BuildContext context,
    LiveMeasureType type,
  ) async {
    if (state.activeLiveType != type) {
      await state.toggleLiveMeasurement(type);
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _LiveMeasurementDialog(state: state, type: type),
    );
  }

  @override
  Widget build(BuildContext context) {
    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Live Sensor Check',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            state.isConnected
                ? 'Tap a sensor to open live graph & save measurement.'
                : 'Connect your R11M ring to run live measurements.',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _LiveToggleButton(
                  title: 'HR',
                  subtitle: 'Heart Rate',
                  icon: Icons.favorite,
                  accent: AppColors.nothingRed,
                  active: state.activeLiveType == LiveMeasureType.hr,
                  enabled: state.isConnected,
                  onTap: () => _openSensorPopup(context, LiveMeasureType.hr),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _LiveToggleButton(
                  title: 'SPO2',
                  subtitle: 'Oxygen',
                  icon: Icons.water_drop_outlined,
                  accent: AppColors.teal,
                  active: state.activeLiveType == LiveMeasureType.spo2,
                  enabled: state.isConnected,
                  onTap: () => _openSensorPopup(context, LiveMeasureType.spo2),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _LiveToggleButton(
                  title: 'BP',
                  subtitle: 'Pressure',
                  icon: Icons.monitor_heart_outlined,
                  accent: AppColors.deepBlue,
                  active: state.activeLiveType == LiveMeasureType.bp,
                  enabled: state.isConnected,
                  onTap: () => _openSensorPopup(context, LiveMeasureType.bp),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveMeasurementDialog extends StatelessWidget {
  const _LiveMeasurementDialog({
    required this.state,
    required this.type,
  });

  final AppState state;
  final LiveMeasureType type;

  @override
  Widget build(BuildContext context) {
    final title = switch (type) {
      LiveMeasureType.hr => 'HEART RATE',
      LiveMeasureType.spo2 => 'BLOOD OXYGEN',
      LiveMeasureType.bp => 'BLOOD PRESSURE',
    };

    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final active = state.activeLiveType == type;
        final latest = state.latestLiveReading;
        final spotsPrimary = <FlSpot>[];
        final spotsSecondary = <FlSpot>[];

        int? lastHr;
        int? lastSpo2;
        int? lastSbp;
        int? lastDbp;

        for (final r in state.liveHistory) {
          if (type == LiveMeasureType.hr && r.hr != null && r.hr! > 0) {
            final v = state.calibrateHr(r.hr!);
            lastHr = v;
            spotsPrimary.add(FlSpot(spotsPrimary.length.toDouble(), v.toDouble()));
          } else if (type == LiveMeasureType.spo2 &&
              r.spo2 != null &&
              r.spo2! > 0) {
            final v = state.calibrateSpo2(r.spo2!);
            lastSpo2 = v;
            spotsPrimary.add(FlSpot(spotsPrimary.length.toDouble(), v.toDouble()));
          } else if (type == LiveMeasureType.bp && r.sbp != null && r.sbp! > 0) {
            final sbp = state.calibrateSbp(r.sbp!);
            lastSbp = sbp;
            spotsPrimary.add(FlSpot(spotsPrimary.length.toDouble(), sbp.toDouble()));
            if (r.dbp != null && r.dbp! > 0) {
              final dbp = state.calibrateDbp(r.dbp!);
              lastDbp = dbp;
              spotsSecondary.add(
                FlSpot(spotsSecondary.length.toDouble(), dbp.toDouble()),
              );
            }
          }
        }

        final displayHr = (latest?.hr != null && latest!.hr! > 0)
            ? state.calibrateHr(latest.hr!)
            : lastHr;
        final displaySpo2 = (latest?.spo2 != null && latest!.spo2! > 0)
            ? state.calibrateSpo2(latest.spo2!)
            : lastSpo2;
        final displaySbp = (latest?.sbp != null && latest!.sbp! > 0)
            ? state.calibrateSbp(latest.sbp!)
            : lastSbp;
        final displayDbp = (latest?.dbp != null && latest!.dbp! > 0)
            ? state.calibrateDbp(latest.dbp!)
            : lastDbp;

        final hasValue = switch (type) {
          LiveMeasureType.hr => displayHr != null,
          LiveMeasureType.spo2 => displaySpo2 != null,
          LiveMeasureType.bp => displaySbp != null && displayDbp != null,
        };

        final readout = switch (type) {
          LiveMeasureType.hr => displayHr != null ? '$displayHr bpm' : '--',
          LiveMeasureType.spo2 => displaySpo2 != null ? '$displaySpo2%' : '--',
          LiveMeasureType.bp => (displaySbp != null && displayDbp != null)
              ? '$displaySbp/$displayDbp'
              : '--',
        };

        final statusText = active
            ? (hasValue ? 'LIVE STREAM' : 'MEASURING...')
            : (hasValue ? 'COMPLETE' : 'STOPPED');
        final statusColor = active
            ? AppColors.teal
            : (hasValue ? AppColors.deepBlue : AppColors.textMuted);

        final allVals = [
          for (final s in spotsPrimary) s.y,
          for (final s in spotsSecondary) s.y,
        ];
        final minY = allVals.isEmpty
            ? 40.0
            : math.max(0.0, allVals.reduce(math.min) - 6.0);
        final maxY = allVals.isEmpty
            ? 140.0
            : math.min(220.0, allVals.reduce(math.max) + 6.0);
        final lineColor =
            type == LiveMeasureType.spo2 ? AppColors.teal : AppColors.nothingRed;

        return Dialog(
          backgroundColor: AppColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: AppColors.hairlineStrong),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        title,
                        style: AppText.monoLabel(
                          color: AppColors.textSecondary,
                          size: 11,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        statusText,
                        style: AppText.monoLabel(
                          color: statusColor,
                          size: 10,
                          spacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    readout,
                    style: AppText.heroNumber(size: 38),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    height: 165,
                    padding: const EdgeInsets.fromLTRB(6, 12, 12, 6),
                    decoration: BoxDecoration(
                      color: AppColors.canvas,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: spotsPrimary.length < 2
                        ? Center(
                            child: Text(
                              active
                                  ? 'Waiting for sensor samples...'
                                  : (hasValue
                                      ? 'Single reading captured.'
                                      : 'No samples recorded.'),
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          )
                        : LineChart(
                            LineChartData(
                              minY: minY,
                              maxY: maxY <= minY ? minY + 10 : maxY,
                              gridData: FlGridData(
                                show: true,
                                drawVerticalLine: false,
                                getDrawingHorizontalLine: (_) => const FlLine(
                                  color: AppColors.hairline,
                                  strokeWidth: 1,
                                  dashArray: [4, 4],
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
                                    reservedSize: 32,
                                    getTitlesWidget: (v, _) => Text(
                                      '${v.toInt()}',
                                      style: const TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 10,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              lineBarsData: [
                                LineChartBarData(
                                  spots: spotsPrimary,
                                  isCurved: true,
                                  color: lineColor,
                                  barWidth: 2.6,
                                  dotData: FlDotData(
                                    show: true,
                                    checkToShowDot: (spot, barData) =>
                                        spot.x == barData.spots.last.x,
                                  ),
                                  belowBarData: BarAreaData(
                                    show: true,
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        lineColor.withValues(alpha: 0.25),
                                        lineColor.withValues(alpha: 0.0),
                                      ],
                                    ),
                                  ),
                                ),
                                if (spotsSecondary.isNotEmpty)
                                  LineChartBarData(
                                    spots: spotsSecondary,
                                    isCurved: true,
                                    color: AppColors.deepBlue,
                                    barWidth: 2.2,
                                    dotData: const FlDotData(show: false),
                                  ),
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      OutlinedButton(
                        onPressed: () => state.toggleLiveMeasurement(type),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.textPrimary,
                          side: const BorderSide(color: AppColors.hairlineStrong),
                        ),
                        child: Text(active ? 'Stop' : 'Restart'),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () async {
                          if (active) {
                            await state.toggleLiveMeasurement(type);
                          }
                          if (context.mounted) Navigator.of(context).pop();
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.textSecondary,
                        ),
                        child: const Text("Don't Save"),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          if (hasValue) {
                            await state.saveLiveMeasurement(
                              hr: type == LiveMeasureType.hr ? displayHr : null,
                              spo2: type == LiveMeasureType.spo2
                                  ? displaySpo2
                                  : null,
                              sbp: type == LiveMeasureType.bp ? displaySbp : null,
                              dbp: type == LiveMeasureType.bp ? displayDbp : null,
                            );
                          }
                          if (active) {
                            await state.toggleLiveMeasurement(type);
                          }
                          if (context.mounted) Navigator.of(context).pop();
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.teal,
                          foregroundColor: AppColors.canvas,
                        ),
                        child: const Text('Done'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LiveToggleButton extends StatelessWidget {
  const _LiveToggleButton({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.active,
    required this.enabled,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final bool active;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = enabled ? (active ? accent : AppColors.textPrimary) : AppColors.textMuted;
    return Material(
      color: active
          ? accent.withValues(alpha: 0.16)
          : AppColors.cardElevated,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 82,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active ? accent : AppColors.hairlineStrong,
              width: active ? 1.4 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: enabled ? accent : AppColors.textMuted),
                  const Spacer(),
                  if (active)
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
              const Spacer(),
              Text(
                title,
                style: AppText.monoLabel(
                  color: fg,
                  size: 13,
                  spacing: 1.0,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                active ? 'Live...' : subtitle,
                style: TextStyle(
                  color: active ? accent : AppColors.textSecondary,
                  fontSize: 10,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  const _StatBadge({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.cardElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            '$label: ',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
        ),
      ],
    );
  }
}
