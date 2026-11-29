import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../analytics/baselines.dart';
import '../analytics/wellness_metrics.dart';
import '../ble/r11m_protocol.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

class SleepScreen extends StatefulWidget {
  const SleepScreen({super.key, required this.state});

  final AppState state;

  @override
  State<SleepScreen> createState() => _SleepScreenState();
}

class _SleepScreenState extends State<SleepScreen> {
  int _selectedOffsetFromEnd = 0;
  double? _scrubFraction;

  @override
  Widget build(BuildContext context) {
    final nights = widget.state.evaluation.nights;
    if (nights.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'No sleep sessions yet.\nSync your R11M ring or enable Demo mode in the top bar.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
          ),
        ),
      );
    }

    final idx = (nights.length - 1 - _selectedOffsetFromEnd)
        .clamp(0, nights.length - 1);
    final night = nights[idx];
    final session = night.session;
    final nightHr = widget.state.hrSamples
        .where(
          (h) =>
              h.timestampS >= session.startS &&
              h.timestampS <= session.endS &&
              h.bpm > 25,
        )
        .toList()
      ..sort((a, b) => a.timestampS.compareTo(b.timestampS));

    final canPrev = idx > 0;
    final canNext = idx < nights.length - 1;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        _NightSelectorBar(
          night: night,
          canPrev: canPrev,
          canNext: canNext,
          onPrev: () => setState(() {
            _selectedOffsetFromEnd = (nights.length - 1 - (idx - 1));
            _scrubFraction = null;
          }),
          onNext: () => setState(() {
            _selectedOffsetFromEnd = (nights.length - 1 - (idx + 1));
            _scrubFraction = null;
          }),
        ),
        const SizedBox(height: 12),
        _StageBreakdownCard(
          night: night,
          sleepGoalHours: widget.state.settings.sleepGoalHours,
        ),
        const SizedBox(height: 12),
        _SleepComparisonCard(
          nights: nights,
          selectedIdx: idx,
          sleepGoalHours: widget.state.settings.sleepGoalHours,
          onSelectIdx: (picked) => setState(() {
            _selectedOffsetFromEnd = nights.length - 1 - picked;
            _scrubFraction = null;
          }),
        ),
        const SizedBox(height: 12),
        HairlineCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Hypnogram & Overnight HR',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_scrubFraction != null)
                    Flexible(
                      child: Text(
                        _describeScrubPoint(session, nightHr, _scrubFraction!),
                        style: const TextStyle(
                          color: AppColors.teal,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  else
                    const Text(
                      'Tap or drag to inspect',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  return GestureDetector(
                    onTapDown: (d) => setState(() {
                      _scrubFraction =
                          (d.localPosition.dx / constraints.maxWidth)
                              .clamp(0.0, 1.0);
                    }),
                    onHorizontalDragUpdate: (d) => setState(() {
                      _scrubFraction =
                          (d.localPosition.dx / constraints.maxWidth)
                              .clamp(0.0, 1.0);
                    }),
                    child: SizedBox(
                      height: 240,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _HypnogramWithHrPainter(
                          session: session,
                          hrSamples: nightHr,
                          nocturnalHr: night.nocturnalHr,
                          scrubFraction: _scrubFraction,
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              const Wrap(
                spacing: 14,
                runSpacing: 6,
                children: [
                  _LegendDot(color: AppColors.coral, label: 'Awake'),
                  _LegendDot(color: AppColors.teal, label: 'REM'),
                  _LegendDot(color: AppColors.lightSlate, label: 'Light'),
                  _LegendDot(color: AppColors.deepBlue, label: 'Deep'),
                  _LegendDot(color: AppColors.textPrimary, label: 'HR (bpm)'),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _describeScrubPoint(
    R11mSleepSession session,
    List<R11mHrRecord> hrs,
    double frac,
  ) {
    final dur = math.max(1, session.endS - session.startS);
    final ts = session.startS + (frac * dur).round();
    final dt = ringSecondsToLocalDateTime(ts);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');

    var stageLabel = 'Sleep';
    for (final st in session.stages) {
      if (ts >= st.startS && ts <= st.startS + st.durationS) {
        stageLabel = switch (st.kind) {
          SleepStageCode.deep => 'Deep',
          SleepStageCode.light => 'Light',
          SleepStageCode.rem => 'REM',
          SleepStageCode.awake => 'Awake',
          SleepStageCode.unknown => 'Sleep',
        };
        break;
      }
    }

    int? nearestHr;
    var bestDelta = 1 << 30;
    for (final h in hrs) {
      final d = (h.timestampS - ts).abs();
      if (d < bestDelta) {
        bestDelta = d;
        nearestHr = h.bpm;
      }
    }
    final hrStr = nearestHr != null ? ' • $nearestHr bpm' : '';
    return '$hh:$mm • $stageLabel$hrStr';
  }
}

class _NightSelectorBar extends StatelessWidget {
  const _NightSelectorBar({
    required this.night,
    required this.canPrev,
    required this.canNext,
    required this.onPrev,
    required this.onNext,
  });

  final NightAnalysis night;
  final bool canPrev;
  final bool canNext;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final s = night.session;
    final bedDt = ringSecondsToLocalDateTime(s.startS);
    final wakeDt = ringSecondsToLocalDateTime(s.endS);
    final totalS = s.endS > s.startS ? s.endS - s.startS : s.totalDurationS;
    final h = totalS ~/ 3600;
    final m = (totalS % 3600) ~/ 60;

    String fmtHm(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

    return HairlineCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          IconButton(
            onPressed: canPrev ? onPrev : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  '${night.dayKey} • ${h}h ${m}m',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${fmtHm(bedDt)} → ${fmtHm(wakeDt)}'
                  '${night.tags.isNotEmpty ? ' • ${night.tags.join(', ')}' : ''}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: canNext ? onNext : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

class _StageBreakdownCard extends StatelessWidget {
  const _StageBreakdownCard({
    required this.night,
    required this.sleepGoalHours,
  });

  final NightAnalysis night;
  final double sleepGoalHours;

  String _fmt(int sec) => '${sec ~/ 3600}h ${(sec % 3600) ~/ 60}m';

  @override
  Widget build(BuildContext context) {
    final s = night.session;
    final rhr = night.nocturnalHr;
    final score = computeSleepScore(night, sleepGoalHours: sleepGoalHours);
    final scoreColor = score.score >= 85
        ? AppColors.teal
        : score.score >= 70
            ? AppColors.deepBlue
            : score.score >= 55
                ? AppColors.amber
                : AppColors.coral;
    final nadirStr = rhr != null
        ? () {
            final dt = ringSecondsToLocalDateTime(rhr.nadirTimestampS);
            return '${rhr.restingHr.toStringAsFixed(1)} bpm @ '
                '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
          }()
        : 'No HR';

    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${score.score}',
                style: TextStyle(
                  color: scoreColor,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sleep Score • ${score.label}',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Efficiency ${score.efficiencyPct}% • Deep ${score.deepPct}% • REM ${score.remPct}%',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.hairline),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 12,
            children: [
              _StageStat(label: 'Deep', value: _fmt(s.deepS), color: AppColors.deepBlue),
              _StageStat(label: 'REM', value: _fmt(s.remS), color: AppColors.teal),
              _StageStat(
                label: 'Light',
                value: _fmt(s.lightS),
                color: AppColors.lightSlate,
              ),
              _StageStat(
                label: 'Awake events',
                value: '${night.awakeCount}',
                color: AppColors.coral,
              ),
              _StageStat(
                label: 'Resting HR',
                value: nadirStr,
                color: AppColors.textPrimary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SleepComparisonCard extends StatelessWidget {
  const _SleepComparisonCard({
    required this.nights,
    required this.selectedIdx,
    required this.sleepGoalHours,
    required this.onSelectIdx,
  });

  final List<NightAnalysis> nights;
  final int selectedIdx;
  final double sleepGoalHours;
  final ValueChanged<int> onSelectIdx;

  @override
  Widget build(BuildContext context) {
    final startIdx = math.max(0, nights.length - 14);
    final window = nights.sublist(startIdx);

    final scores = [
      for (final n in window)
        computeSleepScore(n, sleepGoalHours: sleepGoalHours),
    ];

    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Sleep Quality Comparison',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                'Last ${window.length} nights',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 140,
            child: BarChart(
              BarChartData(
                minY: 0,
                maxY: 100,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: 25,
                  getDrawingHorizontalLine: (_) => const FlLine(
                    color: AppColors.hairline,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(
                  touchCallback: (event, resp) {
                    if (event.isInterestedForInteractions &&
                        resp?.spot != null) {
                      final i = resp!.spot!.touchedBarGroupIndex;
                      if (i >= 0 && i < window.length) {
                        onSelectIdx(startIdx + i);
                      }
                    }
                  },
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => AppColors.cardElevated,
                    getTooltipItem: (group, _, rod, _) {
                      final n = window[group.x];
                      final sc = scores[group.x];
                      final durH = ((n.session.endS > n.session.startS
                                  ? n.session.endS - n.session.startS
                                  : n.session.totalDurationS) /
                              3600.0)
                          .toStringAsFixed(1);
                      return BarTooltipItem(
                        '${n.dayKey}\nScore ${sc.score}/100 (${sc.label}) • ${durH}h',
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
                      interval: 50,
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
                      reservedSize: 20,
                      getTitlesWidget: (v, _) {
                        final i = v.round();
                        if (i < 0 || i >= window.length) {
                          return const SizedBox.shrink();
                        }
                        if (window.length > 8 && i.isOdd && i != window.length - 1) {
                          return const SizedBox.shrink();
                        }
                        final parts = window[i].dayKey.split('-');
                        return Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            parts.length == 3 ? '${parts[1]}/${parts[2]}' : '',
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
                barGroups: [
                  for (var i = 0; i < window.length; i++)
                    BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: scores[i].score.toDouble(),
                          width: window.length <= 7 ? 20 : 11,
                          color: (startIdx + i) == selectedIdx
                              ? AppColors.teal
                              : AppColors.deepBlue.withValues(alpha: 0.65),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ],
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

class _StageStat extends StatelessWidget {
  const _StageStat({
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
        Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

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
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}

class _HypnogramWithHrPainter extends CustomPainter {
  _HypnogramWithHrPainter({
    required this.session,
    required this.hrSamples,
    required this.nocturnalHr,
    required this.scrubFraction,
  });

  final R11mSleepSession session;
  final List<R11mHrRecord> hrSamples;
  final NocturnalHrSummary? nocturnalHr;
  final double? scrubFraction;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 44.0;
    const rightPad = 34.0;
    const topPad = 10.0;
    const bottomPad = 24.0;

    final chartWidth = math.max(1.0, size.width - leftPad - rightPad);
    final chartHeight = math.max(1.0, size.height - topPad - bottomPad);
    final totalDur = math.max(1, session.endS - session.startS).toDouble();

    final laneLabels = ['Awake', 'REM', 'Light', 'Deep'];
    final laneHeight = chartHeight / 4.0;

    final guidePaint = Paint()
      ..color = AppColors.hairline
      ..strokeWidth = 1;

    for (var lane = 0; lane < 4; lane++) {
      final yCenter = topPad + lane * laneHeight + laneHeight / 2;
      canvas.drawLine(
        Offset(leftPad, yCenter),
        Offset(leftPad + chartWidth, yCenter),
        guidePaint,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: laneLabels[lane],
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 10,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, yCenter - tp.height / 2));
    }

    // Draw rounded horizontal stage capsules.
    for (final stage in session.stages) {
      final lane = switch (stage.kind) {
        SleepStageCode.awake => 0,
        SleepStageCode.rem => 1,
        SleepStageCode.light => 2,
        SleepStageCode.deep => 3,
        SleepStageCode.unknown => 2,
      };
      final color = switch (stage.kind) {
        SleepStageCode.awake => AppColors.coral,
        SleepStageCode.rem => AppColors.teal,
        SleepStageCode.light => AppColors.lightSlate,
        SleepStageCode.deep => AppColors.deepBlue,
        SleepStageCode.unknown => AppColors.lightSlate,
      };

      final x1 = leftPad +
          (((stage.startS - session.startS) / totalDur).clamp(0.0, 1.0)) *
              chartWidth;
      final x2 = leftPad +
          ((((stage.startS + stage.durationS) - session.startS) / totalDur)
                  .clamp(0.0, 1.0)) *
              chartWidth;

      final barHeight = laneHeight * 0.48;
      final top = topPad + lane * laneHeight + (laneHeight - barHeight) / 2;
      final width = math.max(3.0, x2 - x1);

      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x1, top, width, barHeight),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        rrect,
        Paint()..color = color.withValues(alpha: 0.78),
      );
    }

    // Overlay overnight HR hammock curve.
    if (hrSamples.length >= 2) {
      var minBpm = hrSamples.map((e) => e.bpm).reduce(math.min).toDouble();
      var maxBpm = hrSamples.map((e) => e.bpm).reduce(math.max).toDouble();
      minBpm = math.max(35.0, minBpm - 4);
      maxBpm = math.max(minBpm + 10, maxBpm + 4);

      Offset toPoint(int ts, double bpm) {
        final x = leftPad +
            (((ts - session.startS) / totalDur).clamp(0.0, 1.0)) * chartWidth;
        final normY = (bpm - minBpm) / (maxBpm - minBpm);
        final y = topPad + chartHeight - normY * chartHeight;
        return Offset(x, y);
      }

      final path = Path();
      final first = toPoint(hrSamples.first.timestampS, hrSamples.first.bpm.toDouble());
      path.moveTo(first.dx, first.dy);
      for (var i = 1; i < hrSamples.length; i++) {
        final prev = toPoint(
          hrSamples[i - 1].timestampS,
          hrSamples[i - 1].bpm.toDouble(),
        );
        final curr = toPoint(
          hrSamples[i].timestampS,
          hrSamples[i].bpm.toDouble(),
        );
        final ctrlX = (prev.dx + curr.dx) / 2;
        path.cubicTo(ctrlX, prev.dy, ctrlX, curr.dy, curr.dx, curr.dy);
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = AppColors.textPrimary.withValues(alpha: 0.92)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round,
      );

      // Right-axis HR labels (max & min).
      for (final val in [maxBpm.round(), minBpm.round()]) {
        final y = toPoint(session.endS, val.toDouble()).dy;
        final tp = TextPainter(
          text: TextSpan(
            text: '$val',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(leftPad + chartWidth + 6, y - tp.height / 2));
      }

      // Highlight hammock nadir point.
      if (nocturnalHr != null) {
        final nadirPt = toPoint(
          nocturnalHr!.nadirTimestampS,
          nocturnalHr!.restingHr,
        );
        canvas.drawCircle(
          nadirPt,
          6,
          Paint()..color = AppColors.teal.withValues(alpha: 0.28),
        );
        canvas.drawCircle(nadirPt, 3.5, Paint()..color = AppColors.teal);
      }
    }

    // Bottom time ticks.
    for (var i = 0; i <= 4; i++) {
      final frac = i / 4.0;
      final ts = session.startS + (frac * totalDur).round();
      final dt = ringSecondsToLocalDateTime(ts);
      final label =
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = leftPad + frac * chartWidth - tp.width / 2;
      tp.paint(
        canvas,
        Offset(x.clamp(leftPad, size.width - tp.width), size.height - 16),
      );
    }

    if (scrubFraction != null) {
      final sx = leftPad + scrubFraction! * chartWidth;
      canvas.drawLine(
        Offset(sx, topPad),
        Offset(sx, topPad + chartHeight),
        Paint()
          ..color = AppColors.teal.withValues(alpha: 0.65)
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HypnogramWithHrPainter oldDelegate) =>
      oldDelegate.session != session ||
      oldDelegate.hrSamples != hrSamples ||
      oldDelegate.scrubFraction != scrubFraction;
}
