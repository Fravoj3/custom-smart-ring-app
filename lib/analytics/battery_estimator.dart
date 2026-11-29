import 'dart:math' as math;

import '../ble/r11m_protocol.dart';
import '../data/local_db.dart';

class BatteryEstimate {
  const BatteryEstimate({
    this.remaining,
    this.effectivePctPerDay,
    required this.isCharging,
    required this.sampleCount,
  });

  final Duration? remaining;
  final double? effectivePctPerDay;
  final bool isCharging;
  final int sampleCount;

  String get formattedRemaining {
    if (isCharging) return 'Charging';
    final rem = remaining;
    if (rem == null) return 'Learning drain...';
    final hours = rem.inHours;
    if (hours >= 48) {
      final days = hours ~/ 24;
      final remH = hours % 24;
      return remH > 0 ? '~${days}d ${remH}h left' : '~${days}d left';
    }
    if (hours >= 1) {
      final mins = rem.inMinutes % 60;
      return mins > 0 && hours < 12 ? '~${hours}h ${mins}m left' : '~${hours}h left';
    }
    return '~${math.max(1, rem.inMinutes)}m left';
  }
}

/// Non-linear LiPo fuel-gauge estimator for cheap smart rings.
///
/// Ring firmware typically maps battery voltage to percentage linearly, causing
/// a long flat plateau between ~85% and ~25% and rapid drops at the top and
/// bottom knees. This maps reported % to effective remaining energy before
/// fitting an exponentially recency-weighted discharge rate.
BatteryEstimate estimateRemainingBatteryTime(
  List<BatterySample> samples, {
  int? livePct,
  int? liveStateCode,
}) {
  final effectiveSamples = List<BatterySample>.of(samples);
  if (livePct != null &&
      (effectiveSamples.isEmpty ||
          effectiveSamples.last.batteryPct != livePct ||
          effectiveSamples.last.batteryState != (liveStateCode ?? 0))) {
    effectiveSamples.add(
      BatterySample(
        timestampS: localDateTimeToRingSeconds(DateTime.now()),
        batteryPct: livePct,
        batteryState: liveStateCode ?? 0,
        deviceId: 'r11m',
        source: 'live',
      ),
    );
  }

  if (effectiveSamples.isEmpty) {
    return const BatteryEstimate(isCharging: false, sampleCount: 0);
  }

  final latest = effectiveSamples.last;
  final isCharging =
      latest.batteryState == R11mBatteryState.charging.code ||
      latest.batteryState == R11mBatteryState.full.code;
  if (isCharging) {
    return BatteryEstimate(
      isCharging: true,
      sampleCount: effectiveSamples.length,
    );
  }

  // Piecewise non-linear mapping: reported % -> effective energy fraction [0..1].
  double effectiveEnergy(int pct) {
    final p = pct.clamp(0, 100).toDouble();
    if (p <= 25.0) {
      // Bottom knee drops quickly (~14% true energy in bottom 25% reported).
      return (p / 25.0) * 0.14;
    }
    if (p <= 85.0) {
      // Mid-voltage plateau holds ~74% of usable runtime.
      return 0.14 + ((p - 25.0) / 60.0) * 0.74;
    }
    // Top surface charge drops faster (~12% energy from 100% down to 85%).
    return 0.88 + ((p - 85.0) / 15.0) * 0.12;
  }

  // Collect valid discharging intervals across history, weighting recent ones higher.
  final ratesPerHour = <double>[];
  for (var i = 1; i < effectiveSamples.length; i++) {
    final prev = effectiveSamples[i - 1];
    final curr = effectiveSamples[i];
    if (curr.batteryState == R11mBatteryState.charging.code ||
        prev.batteryState == R11mBatteryState.charging.code) {
      continue;
    }
    final dtHours = (curr.timestampS - prev.timestampS) / 3600.0;
    if (dtHours < 0.25) continue;
    // Ignore charge bumps (> +2%).
    if (curr.batteryPct - prev.batteryPct > 2) continue;

    final dEnergy = effectiveEnergy(prev.batteryPct) - effectiveEnergy(curr.batteryPct);
    if (dEnergy <= 0) continue;
    final rate = (dEnergy / dtHours).clamp(0.0005, 0.25);
    ratesPerHour.add(rate);
  }

  if (ratesPerHour.isEmpty) {
    return BatteryEstimate(
      isCharging: false,
      sampleCount: effectiveSamples.length,
    );
  }

  var ewmaRate = ratesPerHour.first;
  for (var i = 1; i < ratesPerHour.length; i++) {
    ewmaRate = ewmaRate * 0.55 + ratesPerHour[i] * 0.45;
  }

  final remEnergy = effectiveEnergy(latest.batteryPct);
  final remHours = (remEnergy / ewmaRate).clamp(0.0, 24.0 * 21.0);
  return BatteryEstimate(
    remaining: Duration(minutes: (remHours * 60).round()),
    effectivePctPerDay: ewmaRate * 100.0 * 24.0,
    isCharging: false,
    sampleCount: effectiveSamples.length,
  );
}
