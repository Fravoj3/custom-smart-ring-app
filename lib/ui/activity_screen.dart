import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../analytics/baselines.dart';
import '../ble/r11m_protocol.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'widgets/desktop_status_bar.dart';
import 'widgets/dot_widgets.dart';

enum ActivityRange { day, week, month }

Future<void> openActivityDetail(BuildContext context, AppState state) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ListenableBuilder(
        listenable: state,
        builder: (ctx, _) => LayoutBuilder(
          builder: (ctx, constraints) {
            final desktop = constraints.maxWidth >= 768;
            if (!desktop) {
              return Scaffold(
                appBar: AppBar(title: const Text('Activity & Pace')),
                body: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: ActivityScreen(state: state),
                  ),
                ),
              );
            }
            return Scaffold(
              body: SafeArea(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1440),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                          child: DesktopStatusBar(
                            title: 'Activity & Pace',
                            state: state,
                            showBack: true,
                          ),
                        ),
                        Expanded(child: ActivityScreen(state: state)),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key, required this.state});

  final AppState state;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  ActivityRange _range = ActivityRange.day;
  int _offset = 0; // 0 = current day/week/month, >0 = earlier periods

  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const _weekdayNames = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  Color _colorForSpeed(double? speedKmh) {
    if (speedKmh == null || speedKmh <= 0) return AppColors.textMuted;
    if (speedKmh < 3.2) return AppColors.deepBlue;
    if (speedKmh < 4.5) return AppColors.teal;
    if (speedKmh < 5.8) return AppColors.amber;
    return AppColors.coral;
  }

  String _zoneLabel(double? speedKmh) {
    if (speedKmh == null || speedKmh <= 0) return 'Light';
    if (speedKmh < 3.2) return 'Stroll';
    if (speedKmh < 4.5) return 'Walk';
    if (speedKmh < 5.8) return 'Brisk';
    return 'Fast';
  }

  String _fmtShortDate(DateTime dt) =>
      '${_monthNames[dt.month - 1]} ${dt.day}';

  String _fmtTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  DateTime _anchorDate() {
    final intervals = widget.state.sportIntervals;
    if (intervals.isEmpty) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, now.day);
    }
    final latestDt = ringSecondsToLocalDateTime(intervals.last.startS);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final latestDay = DateTime(latestDt.year, latestDt.month, latestDt.day);
    return latestDay.isAfter(today) ? latestDay : today;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final anchor = _anchorDate();

    final DateTime periodStart;
    final DateTime periodEndInclusive;
    final String periodTitle;
    final int goalSteps;

    switch (_range) {
      case ActivityRange.day:
        final d = anchor.subtract(Duration(days: _offset));
        periodStart = d;
        periodEndInclusive = d;
        periodTitle =
            _offset == 0 ? 'Today • ${_fmtShortDate(d)}' : '${_weekdayNames[d.weekday - 1]}, ${_fmtShortDate(d)}';
        goalSteps = state.settings.stepGoal;
      case ActivityRange.week:
        final anchorMonday =
            anchor.subtract(Duration(days: anchor.weekday - 1));
        final start = anchorMonday.subtract(Duration(days: _offset * 7));
        final end = start.add(const Duration(days: 6));
        periodStart = start;
        periodEndInclusive = end;
        periodTitle = _offset == 0
            ? 'This Week • ${_fmtShortDate(start)} – ${_fmtShortDate(end)}'
            : '${_fmtShortDate(start)} – ${_fmtShortDate(end)}';
        goalSteps = state.settings.stepGoal * 7;
      case ActivityRange.month:
        final targetMonth = DateTime(anchor.year, anchor.month - _offset, 1);
        final nextMonth = DateTime(targetMonth.year, targetMonth.month + 1, 1);
        final lastDay = nextMonth.subtract(const Duration(days: 1));
        periodStart = targetMonth;
        periodEndInclusive = lastDay;
        periodTitle =
            '${_monthNames[targetMonth.month - 1]} ${targetMonth.year}';
        goalSteps = state.settings.stepGoal * lastDay.day;
    }

    final startKey = dayKeyFromLocalDate(periodStart);
    final endKey = dayKeyFromLocalDate(periodEndInclusive);

    final periodIntervals = <R11mSportRecord>[];
    for (final s in state.sportIntervals) {
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS));
      if (k.compareTo(startKey) >= 0 && k.compareTo(endKey) <= 0) {
        periodIntervals.add(s);
      }
    }
    periodIntervals.sort((a, b) => a.startS.compareTo(b.startS));

    var totalSteps = 0;
    var totalDistanceM = 0.0;
    var totalCalories = 0.0;
    var speedWeightedSum = 0.0;
    var speedStepWeight = 0;
    double? peakSpeed;
    var activeSeconds = 0;

    final zoneSteps = <String, int>{
      'Stroll': 0,
      'Walk': 0,
      'Brisk': 0,
      'Fast': 0,
    };
    final zoneMinutes = <String, int>{
      'Stroll': 0,
      'Walk': 0,
      'Brisk': 0,
      'Fast': 0,
    };

    for (final s in periodIntervals) {
      totalSteps += s.steps;
      totalDistanceM += state.intervalDistanceM(s);
      totalCalories += state.intervalCaloriesKcal(s);
      final spd = state.intervalSpeedKmh(s);
      final durS = (s.endS - s.startS).clamp(0, 86400);
      if (s.steps >= 20 && durS > 0) {
        activeSeconds += durS;
      }
      if (spd != null && spd >= 0.8 && spd <= 18.0 && s.steps >= 20) {
        speedWeightedSum += spd * s.steps;
        speedStepWeight += s.steps;
        if (peakSpeed == null || spd > peakSpeed) {
          peakSpeed = spd;
        }
        final z = _zoneLabel(spd);
        zoneSteps[z] = (zoneSteps[z] ?? 0) + s.steps;
        zoneMinutes[z] = (zoneMinutes[z] ?? 0) + (durS / 60).round();
      }
    }

    if (speedStepWeight == 0) {
      for (final s in periodIntervals) {
        if (s.steps <= 0) continue;
        final spd = state.intervalSpeedKmh(s);
        if (spd != null && spd > 0.05 && spd <= 18.0) {
          speedWeightedSum += spd * s.steps;
          speedStepWeight += s.steps;
          if (peakSpeed == null || spd > peakSpeed) {
            peakSpeed = spd;
          }
        }
      }
    }

    final avgSpeed =
        speedStepWeight > 0 ? speedWeightedSum / speedStepWeight : null;
    final avgCadence = activeSeconds > 0
        ? (totalSteps / (activeSeconds / 60.0)).round()
        : null;

    final extraLive = (_offset == 0) ? state.liveExtraStepsToday : 0;
    if (extraLive > 0) {
      var syncedTodayDist = 0.0;
      var syncedTodayKcal = 0.0;
      final todayKey = dayKeyFromLocalDate(DateTime.now());
      for (final s in periodIntervals) {
        if (dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS)) ==
            todayKey) {
          syncedTodayDist += state.intervalDistanceM(s);
          syncedTodayKcal += state.intervalCaloriesKcal(s);
        }
      }
      totalSteps += extraLive;
      final todayDistDelta = state.todayDistanceM - syncedTodayDist.round();
      if (todayDistDelta > 0) totalDistanceM += todayDistDelta;
      final todayKcalDelta = state.todayCalories - syncedTodayKcal.round();
      if (todayKcalDelta > 0) totalCalories += todayKcalDelta;
    }

    final buckets = _buildBuckets(
      range: _range,
      periodStart: periodStart,
      periodEndInclusive: periodEndInclusive,
      intervals: periodIntervals,
      state: state,
    );

    final rows = _buildSummaryRows(
      range: _range,
      intervals: periodIntervals,
      state: state,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 768;
        final isWideDesktop = constraints.maxWidth >= 1024;

        final heroCard = _HeroStepsAndSpeedCard(
          steps: state.todaySteps,
          goalSteps: state.settings.stepGoal,
          speedKmh: state.liveWalkingSpeedKmh,
          isLive: true,
          colorForSpeed: _colorForSpeed,
        );
        final headerCard = _HeaderControlsCard(
          state: state,
          range: _range,
          periodTitle: periodTitle,
          canNext: _offset > 0,
          onRangeChanged: (next) => setState(() {
            _range = next;
            _offset = 0;
          }),
          onPrev: () => setState(() => _offset++),
          onNext: () => setState(() {
            if (_offset > 0) _offset--;
          }),
        );
        final summaryCard = _CondensedSummaryStrip(
          steps: totalSteps,
          goalSteps: goalSteps,
          distanceM: totalDistanceM.round(),
          calories: totalCalories.round(),
          avgSpeedKmh: avgSpeed,
          peakSpeedKmh: peakSpeed,
          avgCadenceSpm: avgCadence,
          activeMinutes: (activeSeconds / 60).round(),
        );
        final chartCard = _SpeedStepsChartCard(
          range: _range,
          buckets: buckets,
          dailyGoal: state.settings.stepGoal,
          colorForSpeed: _colorForSpeed,
        );
        final breakdownCard = _SpeedZonesAndLogCard(
          range: _range,
          zoneSteps: zoneSteps,
          zoneMinutes: zoneMinutes,
          totalZoneSteps: speedStepWeight,
          rows: rows,
          colorForSpeed: _colorForSpeed,
          fmtTime: _fmtTime,
        );

        if (isDesktop) {
          final leftCol = HairlineCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                headerCard,
                const SizedBox(height: 16),
                const DottedDivider(),
                const SizedBox(height: 16),
                chartCard,
              ],
            ),
          );
          final rightCol = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HairlineCard(
                padding: const EdgeInsets.all(18),
                child: summaryCard,
              ),
              const SizedBox(height: 20),
              HairlineCard(
                padding: const EdgeInsets.all(18),
                child: breakdownCard,
              ),
            ],
          );

          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 32),
            children: [
              heroCard,
              const SizedBox(height: 24),
              if (isWideDesktop)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 8, child: leftCol),
                    const SizedBox(width: 24),
                    Expanded(flex: 4, child: rightCol),
                  ],
                )
              else ...[
                leftCol,
                const SizedBox(height: 24),
                rightCol,
              ],
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            heroCard,
            const SizedBox(height: 12),
            HairlineCard(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  headerCard,
                  const SizedBox(height: 14),
                  const DottedDivider(),
                  const SizedBox(height: 14),
                  summaryCard,
                  const SizedBox(height: 16),
                  const DottedDivider(),
                  const SizedBox(height: 14),
                  chartCard,
                  const SizedBox(height: 16),
                  const DottedDivider(),
                  const SizedBox(height: 14),
                  breakdownCard,
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  List<_ActivityBarBucket> _buildBuckets({
    required ActivityRange range,
    required DateTime periodStart,
    required DateTime periodEndInclusive,
    required List<R11mSportRecord> intervals,
    required AppState state,
  }) {
    if (range == ActivityRange.day) {
      final stepMap = List<int>.filled(24, 0);
      final distMap = List<double>.filled(24, 0);
      final calMap = List<double>.filled(24, 0);
      final spdSum = List<double>.filled(24, 0);
      final spdWeight = List<int>.filled(24, 0);

      for (final s in intervals) {
        final dt = ringSecondsToLocalDateTime(s.startS);
        final h = dt.hour.clamp(0, 23);
        stepMap[h] += s.steps;
        distMap[h] += state.intervalDistanceM(s);
        calMap[h] += state.intervalCaloriesKcal(s);
        final spd = state.intervalSpeedKmh(s);
        if (spd != null && spd >= 0.5 && spd <= 18.0 && s.steps > 0) {
          spdSum[h] += spd * s.steps;
          spdWeight[h] += s.steps;
        }
      }

      if (_offset == 0 && state.liveExtraStepsToday > 0) {
        final extra = state.liveExtraStepsToday;
        final nowH = DateTime.now().hour.clamp(0, 23);
        stepMap[nowH] += extra;
        distMap[nowH] += extra * state.settings.strideCm / 100.0;
        final liveSpd = state.liveWalkingSpeedKmh ?? 4.0;
        spdSum[nowH] += liveSpd * extra;
        spdWeight[nowH] += extra;
      }

      return [
        for (var h = 0; h < 24; h++)
          _ActivityBarBucket(
            index: h,
            shortLabel: h % 6 == 0 ? '${h.toString().padLeft(2, '0')}h' : '',
            tooltipTitle: '${h.toString().padLeft(2, '0')}:00',
            steps: stepMap[h],
            distanceM: distMap[h].round(),
            calories: calMap[h].round(),
            avgSpeedKmh:
                spdWeight[h] > 0 ? spdSum[h] / spdWeight[h] : null,
          ),
      ];
    }

    final totalDays =
        periodEndInclusive.difference(periodStart).inDays + 1;
    final byDay = <String, List<R11mSportRecord>>{};
    for (final s in intervals) {
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS));
      byDay.putIfAbsent(k, () => <R11mSportRecord>[]).add(s);
    }

    final out = <_ActivityBarBucket>[];
    for (var i = 0; i < totalDays; i++) {
      final dt = periodStart.add(Duration(days: i));
      final key = dayKeyFromLocalDate(dt);
      final list = byDay[key] ?? const <R11mSportRecord>[];

      var steps = 0;
      var dist = 0.0;
      var kcal = 0.0;
      var spdSum = 0.0;
      var spdWeight = 0;
      for (final s in list) {
        steps += s.steps;
        dist += state.intervalDistanceM(s);
        kcal += state.intervalCaloriesKcal(s);
        final spd = state.intervalSpeedKmh(s);
        if (spd != null && spd >= 0.5 && spd <= 18.0 && s.steps > 0) {
          spdSum += spd * s.steps;
          spdWeight += s.steps;
        }
      }

      final shortLabel = range == ActivityRange.week
          ? _weekdayNames[dt.weekday - 1]
          : (dt.day == 1 || dt.day % 5 == 0 || dt.day == totalDays)
              ? '${dt.day}'
              : '';

      if (key == dayKeyFromLocalDate(DateTime.now()) &&
          state.liveExtraStepsToday > 0) {
        final extra = state.liveExtraStepsToday;
        steps += extra;
        dist += extra * state.settings.strideCm / 100.0;
        final liveSpd = state.liveWalkingSpeedKmh ?? 4.0;
        spdSum += liveSpd * extra;
        spdWeight += extra;
      }

      out.add(
        _ActivityBarBucket(
          index: i,
          shortLabel: shortLabel,
          tooltipTitle: _fmtShortDate(dt),
          steps: steps,
          distanceM: dist.round(),
          calories: kcal.round(),
          avgSpeedKmh: spdWeight > 0 ? spdSum / spdWeight : null,
        ),
      );
    }
    return out;
  }

  List<_CondensedActivityRow> _buildSummaryRows({
    required ActivityRange range,
    required List<R11mSportRecord> intervals,
    required AppState state,
  }) {
    if (range == ActivityRange.day) {
      return [
        for (final s in intervals.reversed)
          if (s.steps > 0)
            _CondensedActivityRow(
              title:
                  '${_fmtTime(ringSecondsToLocalDateTime(s.startS))} – ${_fmtTime(ringSecondsToLocalDateTime(s.endS > s.startS ? s.endS : s.startS))}',
              steps: s.steps,
              distanceM: state.intervalDistanceM(s).round(),
              calories: state.intervalCaloriesKcal(s).round(),
              speedKmh: state.intervalSpeedKmh(s),
            ),
      ];
    }

    final byDay = <String, List<R11mSportRecord>>{};
    for (final s in intervals) {
      if (s.steps <= 0) continue;
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS));
      byDay.putIfAbsent(k, () => <R11mSportRecord>[]).add(s);
    }
    final keys = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final key in keys)
        (() {
          final list = byDay[key]!;
          var steps = 0;
          var dist = 0.0;
          var kcal = 0.0;
          var spdSum = 0.0;
          var spdWeight = 0;
          for (final s in list) {
            steps += s.steps;
            dist += state.intervalDistanceM(s);
            kcal += state.intervalCaloriesKcal(s);
            final spd = state.intervalSpeedKmh(s);
            if (spd != null && spd >= 0.5 && spd <= 18.0 && s.steps > 0) {
              spdSum += spd * s.steps;
              spdWeight += s.steps;
            }
          }
          return _CondensedActivityRow(
            title: key,
            steps: steps,
            distanceM: dist.round(),
            calories: kcal.round(),
            speedKmh: spdWeight > 0 ? spdSum / spdWeight : null,
          );
        })(),
    ];
  }
}

class _ActivityBarBucket {
  const _ActivityBarBucket({
    required this.index,
    required this.shortLabel,
    required this.tooltipTitle,
    required this.steps,
    required this.distanceM,
    required this.calories,
    required this.avgSpeedKmh,
  });

  final int index;
  final String shortLabel;
  final String tooltipTitle;
  final int steps;
  final int distanceM;
  final int calories;
  final double? avgSpeedKmh;
}

class _FlatSection extends StatelessWidget {
  const _FlatSection({this.padding, required this.child});

  final EdgeInsetsGeometry? padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class _CondensedActivityRow {
  const _CondensedActivityRow({
    required this.title,
    required this.steps,
    required this.distanceM,
    required this.calories,
    required this.speedKmh,
  });

  final String title;
  final int steps;
  final int distanceM;
  final int calories;
  final double? speedKmh;
}

class _HeaderControlsCard extends StatelessWidget {
  const _HeaderControlsCard({
    required this.state,
    required this.range,
    required this.periodTitle,
    required this.canNext,
    required this.onRangeChanged,
    required this.onPrev,
    required this.onNext,
  });

  final AppState state;
  final ActivityRange range;
  final String periodTitle;
  final bool canNext;
  final ValueChanged<ActivityRange> onRangeChanged;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final syncAt = state.lastForegroundStepSyncAt ?? state.lastSyncAt;
    final syncTimeStr = syncAt == null
        ? 'Not synced yet'
        : 'Last synced ${syncAt.hour.toString().padLeft(2, '0')}:'
            '${syncAt.minute.toString().padLeft(2, '0')}:'
            '${syncAt.second.toString().padLeft(2, '0')}';

    return _FlatSection(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SolidPeriodSwitch(
            selected: range,
            onChanged: onRangeChanged,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.chevron_left, size: 22),
                onPressed: onPrev,
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      periodTitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      syncTimeStr,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.chevron_right,
                  size: 22,
                  color: canNext ? AppColors.textPrimary : AppColors.textMuted,
                ),
                onPressed: canNext ? onNext : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SolidPeriodSwitch extends StatelessWidget {
  const _SolidPeriodSwitch({
    required this.selected,
    required this.onChanged,
  });

  final ActivityRange selected;
  final ValueChanged<ActivityRange> onChanged;

  @override
  Widget build(BuildContext context) {
    const options = [
      (ActivityRange.day, 'Day'),
      (ActivityRange.week, 'Week'),
      (ActivityRange.month, 'Month'),
    ];
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          for (final (value, label) in options)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: selected == value
                        ? AppColors.cardElevated
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    border: selected == value
                        ? Border.all(color: AppColors.hairlineStrong)
                        : null,
                  ),
                  child: Center(
                    child: Text(
                      label,
                      style: TextStyle(
                        color: selected == value
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        fontSize: 13,
                        fontWeight: selected == value
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroStepsAndSpeedCard extends StatelessWidget {
  const _HeroStepsAndSpeedCard({
    required this.steps,
    required this.goalSteps,
    required this.speedKmh,
    required this.isLive,
    required this.colorForSpeed,
  });

  final int steps;
  final int goalSteps;
  final double? speedKmh;
  final bool isLive;
  final Color Function(double? speedKmh) colorForSpeed;

  @override
  Widget build(BuildContext context) {
    final spdColor = speedKmh != null ? colorForSpeed(speedKmh) : AppColors.textMuted;
    final progress = goalSteps > 0 ? (steps / goalSteps).clamp(0.0, 1.0) : 0.0;
    final scale = AppScale.desktopFactor(context);

    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: speedKmh != null ? AppColors.teal : AppColors.textMuted,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                'TODAY LIVE',
                style: AppText.monoLabel(color: AppColors.textSecondary),
              ),
              const Spacer(),
              Text(
                '${(progress * 100).round()}% OF $goalSteps',
                style: AppText.monoLabel(
                  color: AppColors.teal,
                  size: 10,
                  spacing: 0.7,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'STEPS TODAY',
                      style: AppText.monoLabel(
                        color: AppColors.textMuted,
                        size: 9,
                        spacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$steps',
                      style: AppText.heroNumber(size: 42 * scale),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'CURRENT SPEED',
                    style: AppText.monoLabel(
                      color: spdColor,
                      size: 9,
                      spacing: 0.9,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    speedKmh != null
                        ? '${speedKmh!.toStringAsFixed(1)} km/h'
                        : '-- km/h',
                    style: AppText.heroNumber(
                      color: spdColor,
                      size: 24 * scale,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          DottedProgressBar(
            progress: progress,
            dotCount: 28,
            activeColor: AppColors.nothingRed,
          ),
        ],
      ),
    );
  }
}

class _CondensedSummaryStrip extends StatelessWidget {
  const _CondensedSummaryStrip({
    required this.steps,
    required this.goalSteps,
    required this.distanceM,
    required this.calories,
    required this.avgSpeedKmh,
    required this.peakSpeedKmh,
    required this.avgCadenceSpm,
    required this.activeMinutes,
  });

  final int steps;
  final int goalSteps;
  final int distanceM;
  final int calories;
  final double? avgSpeedKmh;
  final double? peakSpeedKmh;
  final int? avgCadenceSpm;
  final int activeMinutes;

  @override
  Widget build(BuildContext context) {
    final pct = goalSteps > 0 ? ((steps / goalSteps) * 100).round() : 0;
    final items = [
      (
        label: 'Steps',
        value: '$steps',
        sub: '$pct% of $goalSteps',
        color: AppColors.teal,
      ),
      (
        label: 'Distance',
        value: '${(distanceM / 1000.0).toStringAsFixed(2)} km',
        sub: '$activeMinutes min active',
        color: AppColors.deepBlue,
      ),
      (
        label: 'Calories',
        value: '$calories kcal',
        sub: 'Speed & weight adj.',
        color: AppColors.amber,
      ),
      (
        label: 'Walking Speed',
        value: avgSpeedKmh != null
            ? '${avgSpeedKmh!.toStringAsFixed(1)} km/h'
            : '--',
        sub: peakSpeedKmh != null
            ? 'Peak ${peakSpeedKmh!.toStringAsFixed(1)} • ${avgCadenceSpm ?? '--'} spm'
            : 'No timed walk yet',
        color: AppColors.coral,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 680;
        if (wide) {
          return Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                Expanded(child: _MiniStatCard(item: items[i])),
                if (i < items.length - 1) const SizedBox(width: 10),
              ],
            ],
          );
        }
        return _FlatSection(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(height: 3, color: AppColors.teal),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'STEPS',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.7,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '$pct% of $goalSteps',
                          style: const TextStyle(
                            color: AppColors.teal,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$steps',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        height: 1.05,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Divider(height: 1, color: AppColors.hairline),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(child: _InlineStat(item: items[1])),
                        Expanded(child: _InlineStat(item: items[2])),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: _InlineStat(item: items[3])),
                        Expanded(
                          child: _InlineStat(
                            item: (
                              label: 'Active',
                              value: '$activeMinutes min',
                              sub: '${avgCadenceSpm ?? '--'} spm',
                              color: AppColors.teal,
                            ),
                          ),
                        ),
                      ],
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

class _InlineStat extends StatelessWidget {
  const _InlineStat({required this.item});

  final ({String label, String value, String sub, Color color}) item;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.label.toUpperCase(),
          style: TextStyle(
            color: item.color,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          item.value,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _MiniStatCard extends StatelessWidget {
  const _MiniStatCard({required this.item});

  final ({String label, String value, String sub, Color color}) item;

  @override
  Widget build(BuildContext context) {
    return HairlineCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 3,
            color: item.color,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.label.toUpperCase(),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  item.value,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.sub,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SpeedStepsChartCard extends StatelessWidget {
  const _SpeedStepsChartCard({
    required this.range,
    required this.buckets,
    required this.dailyGoal,
    required this.colorForSpeed,
  });

  final ActivityRange range;
  final List<_ActivityBarBucket> buckets;
  final int dailyGoal;
  final Color Function(double? speedKmh) colorForSpeed;

  @override
  Widget build(BuildContext context) {
    var maxSteps = range == ActivityRange.day
        ? 1200.0
        : math.max(dailyGoal * 1.15, 3000.0);
    for (final b in buckets) {
      maxSteps = math.max(maxSteps, b.steps * 1.15);
    }

    return _FlatSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Activity & Walking Speed',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          const Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _SpeedLegendDot(label: '<3.2 Stroll', color: AppColors.deepBlue),
              _SpeedLegendDot(label: '3.2–4.5 Walk', color: AppColors.teal),
              _SpeedLegendDot(label: '4.5–5.8 Brisk', color: AppColors.amber),
              _SpeedLegendDot(label: '5.8+ Fast', color: AppColors.coral),
            ],
          ),
          const SizedBox(height: 16),
          if (buckets.every((b) => b.steps == 0))
            const DotGridPlaceholder(
              message: 'NO STEP INTERVALS RECORDED',
              height: 150,
            )
          else
            DotBarChart(
              height: 210,
              maxValue: maxSteps,
              goalValue: range == ActivityRange.day ? null : dailyGoal.toDouble(),
              buckets: [
                for (final b in buckets)
                  DotBarBucket(
                    label: b.shortLabel,
                    value: b.steps.toDouble(),
                    color: b.steps > 0
                        ? colorForSpeed(b.avgSpeedKmh)
                        : AppColors.hairlineStrong,
                    tooltip: '${b.tooltipTitle} • ${b.steps} steps'
                        '${b.avgSpeedKmh != null ? ' • ${b.avgSpeedKmh!.toStringAsFixed(1)} km/h' : ''}',
                  ),
              ],
            ),
          if (buckets.any((b) => b.avgSpeedKmh != null && b.steps > 0)) ...[
            const SizedBox(height: 16),
            const Divider(height: 1, color: AppColors.hairline),
            const SizedBox(height: 12),
            Text(
              'SPEED DISTRIBUTION',
              style: AppText.monoLabel(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 10),
            _SpeedDistributionSegmentedBar(buckets: buckets),
          ],
        ],
      ),
    );
  }
}

class _SpeedDistributionSegmentedBar extends StatelessWidget {
  const _SpeedDistributionSegmentedBar({required this.buckets});

  final List<_ActivityBarBucket> buckets;

  @override
  Widget build(BuildContext context) {
    final zoneSteps = <int>[0, 0, 0, 0];
    var total = 0;
    for (final b in buckets) {
      final spd = b.avgSpeedKmh;
      if (spd == null || b.steps <= 0) continue;
      final idx = spd < 3.2
          ? 0
          : spd < 4.5
              ? 1
              : spd < 5.8
                  ? 2
                  : 3;
      zoneSteps[idx] += b.steps;
      total += b.steps;
    }
    if (total <= 0) return const SizedBox.shrink();

    const meta = [
      (label: 'Stroll <3.2', color: AppColors.deepBlue),
      (label: 'Walk 3.2–4.5', color: AppColors.teal),
      (label: 'Brisk 4.5–5.8', color: AppColors.amber),
      (label: 'Fast 5.8+', color: AppColors.coral),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 16,
            child: Row(
              children: [
                for (var i = 0; i < 4; i++)
                  if (zoneSteps[i] > 0)
                    Expanded(
                      flex: zoneSteps[i],
                      child: Container(
                        margin: EdgeInsets.only(
                          right: i < 3 ? 2 : 0,
                        ),
                        color: meta[i].color,
                      ),
                    ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            for (var i = 0; i < 4; i++)
              if (zoneSteps[i] > 0)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: meta[i].color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '${meta[i].label}: ${((zoneSteps[i] / total) * 100).round()}% (${zoneSteps[i]})',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
          ],
        ),
      ],
    );
  }
}

class _SpeedLegendDot extends StatelessWidget {
  const _SpeedLegendDot({required this.label, required this.color});

  final String label;
  final Color color;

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

class _SpeedZonesAndLogCard extends StatelessWidget {
  const _SpeedZonesAndLogCard({
    required this.range,
    required this.zoneSteps,
    required this.zoneMinutes,
    required this.totalZoneSteps,
    required this.rows,
    required this.colorForSpeed,
    required this.fmtTime,
  });

  final ActivityRange range;
  final Map<String, int> zoneSteps;
  final Map<String, int> zoneMinutes;
  final int totalZoneSteps;
  final List<_CondensedActivityRow> rows;
  final Color Function(double? speedKmh) colorForSpeed;
  final String Function(DateTime) fmtTime;

  @override
  Widget build(BuildContext context) {
    const zones = [
      (key: 'Stroll', range: '< 3.2 km/h', color: AppColors.deepBlue),
      (key: 'Walk', range: '3.2–4.5 km/h', color: AppColors.teal),
      (key: 'Brisk', range: '4.5–5.8 km/h', color: AppColors.amber),
      (key: 'Fast', range: '5.8+ km/h', color: AppColors.coral),
    ];

    return _FlatSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pace Breakdown & Sessions',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          if (totalZoneSteps > 0) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                height: 10,
                child: Row(
                  children: [
                    for (final z in zones)
                      if ((zoneSteps[z.key] ?? 0) > 0)
                        Expanded(
                          flex: zoneSteps[z.key]!,
                          child: Container(color: z.color),
                        ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                for (final z in zones)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: z.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          '${z.key} (${z.range}): ${zoneSteps[z.key] ?? 0} st • ${zoneMinutes[z.key] ?? 0}m',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ] else
            const Text(
              'No timed walking bouts recorded in this window yet.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
            ),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Divider(color: AppColors.hairline, height: 1),
            const SizedBox(height: 8),
            for (final r in rows.take(range == ActivityRange.month ? 16 : 12))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: colorForSpeed(r.speedKmh),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: Text(
                        r.title,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        '${r.steps} st',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text(
                        r.speedKmh != null
                            ? '${r.speedKmh!.toStringAsFixed(1)} km/h'
                            : '-- km/h',
                        style: TextStyle(
                          color: colorForSpeed(r.speedKmh),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      '${r.calories} kcal',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}
