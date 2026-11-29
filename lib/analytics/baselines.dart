import 'dart:math' as math;

import '../ble/r11m_protocol.dart';
import '../data/local_db.dart';

/// Standard context tags supported by the app.
const List<String> kAvailableDailyTags = [
  'Alcohol',
  'Hard Workout',
  'Late Meal',
  'Travel',
  'Sick',
  'Battery Out',
];

/// Tags that exclude a night from updating the healthy personal baseline.
const Set<String> kBaselineExcludedTags = {
  'Alcohol',
  'Hard Workout',
  'Late Meal',
  'Travel',
  'Sick',
  'Battery Out',
};

enum BaselineStatus {
  learning,
  optimal,
  strain,
  illnessWatch,
}

String dayKeyFromLocalDate(DateTime dt) {
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '${dt.year}-$m-$d';
}

/// Formats the wake-up date key (`YYYY-MM-DD`) for a sleep session.
String wakeDayKeyForSession(R11mSleepSession session) {
  final wakeDt = ringSecondsToLocalDateTime(session.endS);
  return dayKeyFromLocalDate(wakeDt);
}

class NocturnalHrSummary {
  const NocturnalHrSummary({
    required this.restingHr,
    required this.nadirTimestampS,
    required this.nadirFraction,
    required this.sampleCount,
  });

  /// Lowest 30–60 minute rolling average HR during sleep.
  final double restingHr;

  /// Timestamp (`ringSeconds`) of the hammock-curve nadir midpoint.
  final int nadirTimestampS;

  /// Position in `[0.0, 1.0]` within the sleep window (`0`=bedtime, `1`=wake).
  final double nadirFraction;

  final int sampleCount;
}

class NightAnalysis {
  const NightAnalysis({
    required this.session,
    required this.dayKey,
    required this.tags,
    required this.excludedFromBaseline,
    required this.nocturnalHr,
    required this.awakeCount,
    required this.medianSpo2,
    required this.baselineEwma,
    required this.baselineMad,
    required this.zScore,
    required this.untaggedBaselineNights,
    required this.status,
  });

  final R11mSleepSession session;
  final String dayKey;
  final Set<String> tags;
  final bool excludedFromBaseline;
  final NocturnalHrSummary? nocturnalHr;
  final int awakeCount;
  final double? medianSpo2;

  /// 28-day EWMA resting HR prior to/at this night (`null` if no HR data yet).
  final double? baselineEwma;

  /// 28-day MAD resting HR (`null` if fewer than 2 untagged baseline nights).
  final double? baselineMad;

  /// Modified z-score: `(x - ewma) / (1.4826 * mad)`.
  final double? zScore;

  /// Number of untagged baseline nights accumulated up to this night.
  final int untaggedBaselineNights;

  final BaselineStatus status;

  double? get bandLow =>
      (baselineEwma != null && baselineMad != null)
          ? baselineEwma! - baselineMad!
          : null;

  double? get bandHigh =>
      (baselineEwma != null && baselineMad != null)
          ? baselineEwma! + baselineMad!
          : null;
}

class BaselineEvaluation {
  const BaselineEvaluation({
    required this.nights,
    required this.latestNight,
    required this.status,
    required this.headline,
    required this.detail,
    required this.untaggedNightsCount,
  });

  final List<NightAnalysis> nights;
  final NightAnalysis? latestNight;
  final BaselineStatus status;
  final String headline;
  final String detail;
  final int untaggedNightsCount;
}

/// Analytics engine for nocturnal resting HR, hammock nadir, 28-day EWMA + MAD
/// baselines, 14-night cold start, tag exclusions, and early illness watch.
abstract final class BaselineAnalytics {
  static const int coldStartRequiredNights = 14;
  static const int baselineWindowDays = 28;
  static const double _ewmaAlpha = 2.0 / (baselineWindowDays + 1);
  static const double _madScaleFactor = 1.4826;
  static const double _madFloor = 0.75;

  /// Computes nocturnal resting HR (lowest rolling 30–60 min average) and
  /// hammock-curve nadir timing for a single sleep session.
  static NocturnalHrSummary? computeNocturnalHr({
    required R11mSleepSession session,
    required List<R11mHrRecord> hrSamples,
    int windowSeconds = 45 * 60,
    int hrOffsetBpm = 0,
  }) {
    final valid = hrSamples
        .where(
          (s) =>
              s.timestampS >= session.startS &&
              s.timestampS <= session.endS &&
              s.bpm >= 30 &&
              s.bpm <= 210,
        )
        .map(
          (s) => R11mHrRecord(
            timestampS: s.timestampS,
            type: s.type,
            bpm: (s.bpm + hrOffsetBpm).clamp(30, 220),
          ),
        )
        .toList()
      ..sort((a, b) => a.timestampS.compareTo(b.timestampS));

    if (valid.isEmpty) return null;

    if (valid.length == 1) {
      final only = valid.first;
      final dur = math.max(1, session.endS - session.startS);
      return NocturnalHrSummary(
        restingHr: only.bpm.toDouble(),
        nadirTimestampS: only.timestampS,
        nadirFraction: ((only.timestampS - session.startS) / dur).clamp(0.0, 1.0),
        sampleCount: 1,
      );
    }

    var bestAvg = double.infinity;
    var bestMidTs = valid.first.timestampS;

    // Require >=2 samples per rolling window when multiple samples exist.
    for (var i = 0; i < valid.length; i++) {
      final winStart = valid[i].timestampS;
      final winEnd = winStart + windowSeconds;
      var sum = 0;
      var count = 0;
      var lastTs = winStart;
      for (var j = i; j < valid.length; j++) {
        if (valid[j].timestampS > winEnd) break;
        sum += valid[j].bpm;
        count++;
        lastTs = valid[j].timestampS;
      }

      if (count < 2 && i < valid.length - 1) {
        // If samples are spaced wider than windowSeconds, pair adjacent samples.
        sum = valid[i].bpm + valid[i + 1].bpm;
        count = 2;
        lastTs = valid[i + 1].timestampS;
      }

      if (count >= 2) {
        final avg = sum / count;
        if (avg < bestAvg) {
          bestAvg = avg;
          bestMidTs = (winStart + lastTs) ~/ 2;
        }
      }
    }

    if (!bestAvg.isFinite) return null;

    final sessionDur = math.max(1, session.endS - session.startS);
    final fraction = ((bestMidTs - session.startS) / sessionDur).clamp(0.0, 1.0);
    return NocturnalHrSummary(
      restingHr: bestAvg,
      nadirTimestampS: bestMidTs,
      nadirFraction: fraction,
      sampleCount: valid.length,
    );
  }

  static double median(List<double> values) {
    if (values.isEmpty) return 0.0;
    final sorted = List<double>.from(values)..sort();
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid];
    return (sorted[mid - 1] + sorted[mid]) / 2.0;
  }

  /// Evaluates chronological sleep sessions against personal 28-day EWMA + MAD
  /// baselines and illness watch rules.
  static BaselineEvaluation evaluate({
    required List<R11mSleepSession> sessions,
    required List<R11mHrRecord> hrSamples,
    required List<Spo2Sample> spo2Samples,
    required Map<String, Set<String>> tagsByDay,
    int hrOffsetBpm = 0,
    int spo2OffsetPct = 0,
    double strainZThreshold = 1.5,
  }) {
    if (sessions.isEmpty) {
      return const BaselineEvaluation(
        nights: [],
        latestNight: null,
        status: BaselineStatus.learning,
        headline: 'Learning baseline (Day 0/14)',
        detail: 'Sync your R11M ring after sleeping to start your baseline.',
        untaggedNightsCount: 0,
      );
    }

    final sortedSessions = List<R11mSleepSession>.from(sessions)
      ..sort((a, b) => a.startS.compareTo(b.startS));

    final healthyRestingHrs = <double>[];
    final healthyAwakeCounts = <double>[];
    final healthySpo2Medians = <double>[];
    double? ewma;

    final evaluated = <NightAnalysis>[];
    var consecutiveElevated = 0;

    for (final session in sortedSessions) {
      final dayKey = wakeDayKeyForSession(session);
      final tags = tagsByDay[dayKey] ?? const <String>{};
      final excluded = tags.any(kBaselineExcludedTags.contains);

      final nocturnalHr = computeNocturnalHr(
        session: session,
        hrSamples: hrSamples,
        hrOffsetBpm: hrOffsetBpm,
      );

      final awakeCount = session.stages
          .where((s) => s.stageType == SleepStageCode.awake.code)
          .length;

      final nightSpo2 = spo2Samples
          .where(
            (sp) =>
                sp.timestampS >= session.startS &&
                sp.timestampS <= session.endS &&
                sp.spo2 > 50 &&
                sp.spo2 <= 100,
          )
          .map((sp) => (sp.spo2 + spo2OffsetPct).clamp(60, 100).toDouble())
          .toList();
      final medianSpo2 = nightSpo2.isEmpty ? null : median(nightSpo2);

      // Compute baseline metrics from prior healthy (untagged) nights.
      final priorWindow = healthyRestingHrs.length > baselineWindowDays
          ? healthyRestingHrs.sublist(
              healthyRestingHrs.length - baselineWindowDays,
            )
          : healthyRestingHrs;

      double? mad;
      double? zScore;
      final currentEwma = ewma;
      if (currentEwma != null && priorWindow.length >= 2) {
        final absDevs =
            priorWindow.map((x) => (x - currentEwma).abs()).toList();
        mad = median(absDevs);
        final effectiveMad = math.max(mad, _madFloor);
        if (nocturnalHr != null) {
          zScore = (nocturnalHr.restingHr - currentEwma) /
              (_madScaleFactor * effectiveMad);
        }
      }

      final untaggedCountIfCounted =
          healthyRestingHrs.length + (!excluded && nocturnalHr != null ? 1 : 0);

      BaselineStatus nightStatus;
      if (untaggedCountIfCounted < coldStartRequiredNights ||
          zScore == null ||
          currentEwma == null) {
        nightStatus = BaselineStatus.learning;
        consecutiveElevated = 0;
      } else {
        if (zScore > strainZThreshold) {
          consecutiveElevated++;
        } else {
          consecutiveElevated = 0;
        }

        final baselineAwake = healthyAwakeCounts.isEmpty
            ? 1.0
            : median(
                healthyAwakeCounts.length > baselineWindowDays
                    ? healthyAwakeCounts.sublist(
                        healthyAwakeCounts.length - baselineWindowDays,
                      )
                    : healthyAwakeCounts,
              );
        final elevatedAwake = awakeCount >= math.max(3, baselineAwake.round() + 2);

        final baselineSpo2 = healthySpo2Medians.isEmpty
            ? null
            : median(
                healthySpo2Medians.length > baselineWindowDays
                    ? healthySpo2Medians.sublist(
                        healthySpo2Medians.length - baselineWindowDays,
                      )
                    : healthySpo2Medians,
              );
        final spo2Drop = medianSpo2 != null &&
            ((baselineSpo2 != null && medianSpo2 <= baselineSpo2 - 1.5) ||
                medianSpo2 < 95.0);

        final twoConsecutiveHigh = consecutiveElevated >= 2;
        final singleSpikeWithSigns =
            zScore > (strainZThreshold + 1.0) && (elevatedAwake || spo2Drop);

        if (twoConsecutiveHigh || singleSpikeWithSigns) {
          nightStatus = BaselineStatus.illnessWatch;
        } else if (zScore > strainZThreshold) {
          nightStatus = BaselineStatus.strain;
        } else {
          nightStatus = BaselineStatus.optimal;
        }
      }

      evaluated.add(
        NightAnalysis(
          session: session,
          dayKey: dayKey,
          tags: tags,
          excludedFromBaseline: excluded,
          nocturnalHr: nocturnalHr,
          awakeCount: awakeCount,
          medianSpo2: medianSpo2,
          baselineEwma: currentEwma,
          baselineMad: mad,
          zScore: zScore,
          untaggedBaselineNights: untaggedCountIfCounted,
          status: nightStatus,
        ),
      );

      // Update healthy baseline AFTER scoring this night (unless excluded by tag).
      if (!excluded && nocturnalHr != null) {
        healthyRestingHrs.add(nocturnalHr.restingHr);
        healthyAwakeCounts.add(awakeCount.toDouble());
        if (medianSpo2 != null) {
          healthySpo2Medians.add(medianSpo2);
        }
        ewma = ewma == null
            ? nocturnalHr.restingHr
            : (_ewmaAlpha * nocturnalHr.restingHr) + ((1.0 - _ewmaAlpha) * ewma);
      }
    }

    final latest = evaluated.last;
    final untaggedTotal = healthyRestingHrs.length;

    if (untaggedTotal < coldStartRequiredNights) {
      return BaselineEvaluation(
        nights: evaluated,
        latestNight: latest,
        status: BaselineStatus.learning,
        headline: 'Learning baseline (Day $untaggedTotal/$coldStartRequiredNights)',
        detail: untaggedTotal == 0
            ? 'Need 14 untagged nights with overnight HR to calibrate.'
            : '${coldStartRequiredNights - untaggedTotal} more untagged nights '
                'needed before strain & illness watch activates.',
        untaggedNightsCount: untaggedTotal,
      );
    }

    final zText = latest.zScore != null
        ? 'z=${latest.zScore! >= 0 ? '+' : ''}${latest.zScore!.toStringAsFixed(2)}'
        : '';
    final hrText = latest.nocturnalHr != null
        ? '${latest.nocturnalHr!.restingHr.toStringAsFixed(1)} bpm '
            '(baseline ${latest.baselineEwma?.toStringAsFixed(1) ?? '--'} bpm)'
        : 'No overnight HR';

    switch (latest.status) {
      case BaselineStatus.illnessWatch:
        return BaselineEvaluation(
          nights: evaluated,
          latestNight: latest,
          status: BaselineStatus.illnessWatch,
          headline: 'Elevated Strain / Early Illness Watch',
          detail: '$hrText • $zText — Prioritize rest and recovery today.',
          untaggedNightsCount: untaggedTotal,
        );
      case BaselineStatus.strain:
        return BaselineEvaluation(
          nights: evaluated,
          latestNight: latest,
          status: BaselineStatus.strain,
          headline: 'Mild Overnight Strain',
          detail: '$hrText • $zText — Overnight HR is above your baseline.',
          untaggedNightsCount: untaggedTotal,
        );
      case BaselineStatus.optimal:
      case BaselineStatus.learning:
        return BaselineEvaluation(
          nights: evaluated,
          latestNight: latest,
          status: BaselineStatus.optimal,
          headline: 'Baseline Steady — Optimal Recovery',
          detail: '$hrText • $zText',
          untaggedNightsCount: untaggedTotal,
        );
    }
  }

  /// Detects days/nights where the ring ran out of battery (<= 5% or low-battery
  /// critical state while not charging, or <= 12% right before a truncated night).
  static Set<String> detectBatteryOutDays({
    required List<BatterySample> batterySamples,
    required List<R11mSleepSession> sessions,
    required List<R11mHrRecord> hrSamples,
  }) {
    final outDays = <String>{};
    if (batterySamples.isEmpty) return outDays;

    final sortedBat = List<BatterySample>.from(batterySamples)
      ..sort((a, b) => a.timestampS.compareTo(b.timestampS));

    for (final b in sortedBat) {
      final isCharging = b.batteryState == 2 || b.batteryState == 3;
      if (isCharging) continue;
      if (b.batteryPct <= 5 || b.batteryState == 1) {
        final dt = ringSecondsToLocalDateTime(b.timestampS);
        outDays.add(dayKeyFromLocalDate(dt));
        if (dt.hour >= 20) {
          outDays.add(dayKeyFromLocalDate(dt.add(const Duration(days: 1))));
        }
      }
    }

    for (final s in sessions) {
      final wakeKey = wakeDayKeyForSession(s);
      if (outDays.contains(wakeKey)) continue;
      BatterySample? lastBefore;
      for (final b in sortedBat) {
        if (b.timestampS <= s.endS) {
          lastBefore = b;
        } else {
          break;
        }
      }
      if (lastBefore == null) continue;
      final isCharging =
          lastBefore.batteryState == 2 || lastBefore.batteryState == 3;
      if (!isCharging &&
          lastBefore.batteryPct <= 12 &&
          (s.endS - s.startS) < 3 * 3600) {
        outDays.add(wakeKey);
      }
    }

    return outDays;
  }
}
