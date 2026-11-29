import 'dart:math' as math;

import '../ble/r11m_protocol.dart';
import 'baselines.dart';

class SleepScoreResult {
  const SleepScoreResult({
    required this.score,
    required this.label,
    required this.efficiencyPct,
    required this.deepPct,
    required this.remPct,
  });

  final int score;
  final String label;
  final int efficiencyPct;
  final int deepPct;
  final int remPct;
}

class StressIndexResult {
  const StressIndexResult({
    required this.score,
    required this.label,
    required this.summary,
  });

  final int score;
  final String label;
  final String summary;
}

class DailyVibeSummary {
  const DailyVibeSummary({
    required this.headline,
    required this.subtitle,
    required this.comparison,
    required this.tone,
  });

  final String headline;
  final String subtitle;
  final String comparison;
  /// 'optimal', 'active', 'calm', 'strain', or 'rest'
  final String tone;
}

DailyVibeSummary computeDailyVibe({
  required int todaySteps,
  required List<int> previousDailySteps,
  required SleepScoreResult? latestSleepScore,
  required int? latestSleepMinutes,
  required List<int> previousSleepMinutes,
  required StressIndexResult? stress,
  required BaselineEvaluation evaluation,
}) {
  final avgSteps = previousDailySteps.isEmpty
      ? null
      : previousDailySteps.reduce((a, b) => a + b) / previousDailySteps.length;
  final avgSleepMin = previousSleepMinutes.isEmpty
      ? null
      : previousSleepMinutes.reduce((a, b) => a + b) /
          previousSleepMinutes.length;

  final parts = <String>[];
  if (avgSteps != null && avgSteps > 0) {
    final diffPct = (((todaySteps - avgSteps) / avgSteps) * 100).round();
    final sign = diffPct >= 0 ? '+' : '';
    parts.add('Steps $sign$diffPct% vs ${avgSteps.round()} avg');
  } else {
    parts.add('$todaySteps steps today');
  }

  if (latestSleepMinutes != null && avgSleepMin != null && avgSleepMin > 0) {
    final diffMin = (latestSleepMinutes - avgSleepMin).round();
    final sign = diffMin >= 0 ? '+' : '';
    parts.add('Sleep $sign${diffMin}m vs avg');
  } else if (latestSleepScore != null) {
    parts.add('Sleep ${latestSleepScore.score}/100');
  }

  final comparison = parts.join(' • ');

  final isElevatedStress = (stress?.score ?? 0) >= 60 ||
      evaluation.status == BaselineStatus.illnessWatch ||
      evaluation.status == BaselineStatus.strain;
  if (isElevatedStress) {
    return DailyVibeSummary(
      headline: 'STRESSY DAY',
      subtitle: stress?.summary ?? 'Body signals show elevated strain.',
      comparison: comparison,
      tone: 'strain',
    );
  }

  final highSteps = (avgSteps != null && avgSteps > 500 && todaySteps >= avgSteps * 1.25) ||
      todaySteps >= 8500;
  if (highSteps) {
    return DailyVibeSummary(
      headline: 'BUSY TODAY',
      subtitle: 'Moving well above your usual daily pace.',
      comparison: comparison,
      tone: 'active',
    );
  }

  final couchPotato = (avgSteps != null && avgSteps > 800 && todaySteps < avgSteps * 0.35) ||
      todaySteps < 1500;
  if (couchPotato && (latestSleepScore == null || latestSleepScore.score < 85)) {
    return DailyVibeSummary(
      headline: 'COUCH POTATO',
      subtitle: 'Light movement so far — easy low-output day.',
      comparison: comparison,
      tone: 'calm',
    );
  }

  if (latestSleepScore != null && latestSleepScore.score >= 80) {
    return DailyVibeSummary(
      headline: 'WELL RESTED',
      subtitle: 'Solid sleep recovery with balanced vitals.',
      comparison: comparison,
      tone: 'optimal',
    );
  }

  if (latestSleepScore != null && latestSleepScore.score < 60) {
    return DailyVibeSummary(
      headline: 'LOW BATTERY',
      subtitle: 'Short or fragmented sleep — pace yourself.',
      comparison: comparison,
      tone: 'rest',
    );
  }

  return DailyVibeSummary(
    headline: 'STEADY PACE',
    subtitle: 'Activity and vitals tracking near baseline.',
    comparison: comparison,
    tone: 'optimal',
  );
}

/// Computes a 0..100 Sleep Quality Score from duration vs goal, sleep
/// architecture (Deep + REM %), continuity (low awake %), and overnight HR.
SleepScoreResult computeSleepScore(
  NightAnalysis night, {
  double sleepGoalHours = 7.5,
}) {
  final s = night.session;
  final totalS = math.max(1, s.endS > s.startS ? s.endS - s.startS : s.totalDurationS);
  final awakeS = s.stages
      .where((st) => st.kind == SleepStageCode.awake)
      .fold<int>(0, (sum, st) => sum + st.durationS);
  final asleepS = math.max(0, totalS - awakeS);
  final efficiency = (asleepS / totalS).clamp(0.0, 1.0);

  final goalS = math.max(3600.0, sleepGoalHours * 3600.0);
  final durationRatio = (asleepS / goalS).clamp(0.0, 1.15);
  final durationPts = (math.min(1.0, durationRatio) * 40.0);

  final stageTotal = math.max(1, s.deepS + s.remS + s.lightS);
  final deepFrac = s.deepS / stageTotal;
  final remFrac = s.remS / stageTotal;

  // Target ~20% deep, ~22% REM.
  final deepPts = (math.min(1.0, deepFrac / 0.20) * 20.0);
  final remPts = (math.min(1.0, remFrac / 0.22) * 20.0);
  final effPts = (efficiency * 20.0);

  // Small bonus/penalty from overnight HR recovery z-score if baseline exists.
  var hrAdjust = 0.0;
  final z = night.zScore;
  if (z != null && z > 1.0) {
    hrAdjust = -math.min(10.0, (z - 1.0) * 5.0);
  }

  final raw = (durationPts + deepPts + remPts + effPts + hrAdjust).round().clamp(1, 100);
  final label = raw >= 85
      ? 'Optimal'
      : raw >= 70
          ? 'Good'
          : raw >= 55
              ? 'Fair'
              : 'Poor';

  return SleepScoreResult(
    score: raw,
    label: label,
    efficiencyPct: (efficiency * 100).round(),
    deepPct: (deepFrac * 100).round(),
    remPct: (remFrac * 100).round(),
  );
}

/// Estimates a 0..100 physiological Stress / Strain Index from calibrated HR
/// relative to resting baseline, blood pressure, SpO2, and overnight strain.
StressIndexResult? computeStressIndex({
  required int? latestHr,
  required int? latestSbp,
  required int? latestDbp,
  required int? latestSpo2,
  required BaselineEvaluation evaluation,
}) {
  final rhr =
      evaluation.latestNight?.baselineEwma ??
      evaluation.latestNight?.nocturnalHr?.restingHr;
  if (latestHr == null && latestSbp == null && rhr == null) return null;

  var score = 22.0; // calm baseline anchor
  final factors = <String>[];

  if (latestHr != null && rhr != null && rhr > 0) {
    final hrLift = (latestHr - rhr) / math.max(10.0, rhr * 0.45);
    final hrPts = (hrLift.clamp(-0.3, 1.5)) * 32.0;
    score += hrPts;
    if (hrLift > 0.45) factors.add('elevated HR');
  } else if (latestHr != null) {
    final hrPts = ((latestHr - 65) / 40.0).clamp(-0.2, 1.2) * 25.0;
    score += hrPts;
  }

  if (latestSbp != null && latestDbp != null) {
    final bpLoad = ((latestSbp - 118) / 30.0) + ((latestDbp - 76) / 20.0);
    score += bpLoad.clamp(-0.3, 1.2) * 16.0;
    if (latestSbp >= 132 || latestDbp >= 85) factors.add('elevated BP');
  }

  if (latestSpo2 != null && latestSpo2 > 0 && latestSpo2 < 96) {
    score += (96 - latestSpo2) * 5.0;
    factors.add('low SpO2');
  }

  final z = evaluation.latestNight?.zScore;
  if (z != null && z > 0.5) {
    score += math.min(20.0, z * 9.0);
    if (z >= 1.5) factors.add('overnight strain');
  }

  final finalScore = score.round().clamp(5, 100);
  final label = finalScore <= 30
      ? 'Calm'
      : finalScore <= 55
          ? 'Balanced'
          : finalScore <= 75
              ? 'Elevated'
              : 'High';

  final summary = factors.isEmpty
      ? 'HR & vitals near resting baseline'
      : 'Driven by ${factors.join(', ')}';

  return StressIndexResult(
    score: finalScore,
    label: label,
    summary: summary,
  );
}

/// Computes trimmed percentile (e.g. 0.10 = 10% min, 0.90 = 10% max) on sorted values.
double percentileSorted(List<num> sorted, double q) {
  if (sorted.isEmpty) return 0;
  if (sorted.length == 1) return sorted.first.toDouble();
  final pos = q.clamp(0.0, 1.0) * (sorted.length - 1);
  final lo = pos.floor();
  final hi = pos.ceil();
  if (lo == hi) return sorted[lo].toDouble();
  final frac = pos - lo;
  return sorted[lo] * (1 - frac) + sorted[hi] * frac;
}
