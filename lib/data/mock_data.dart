import 'dart:math' as math;

import '../analytics/baselines.dart';
import '../ble/r11m_protocol.dart';
import '../data/local_db.dart';

class MockHealthDataset {
  const MockHealthDataset({
    required this.sleepSessions,
    required this.hrSamples,
    required this.spo2Samples,
    required this.sportIntervals,
    required this.tagsByDay,
    required this.batterySamples,
  });

  final List<R11mSleepSession> sleepSessions;
  final List<R11mHrRecord> hrSamples;
  final List<Spo2Sample> spo2Samples;
  final List<R11mSportRecord> sportIntervals;
  final Map<String, Set<String>> tagsByDay;
  final List<BatterySample> batterySamples;
}

/// Generates 30 realistic days of sleep hypnograms, 15-min overnight HR curves,
/// SpO2, daily activity, and context tags so charts & illness watch can be
/// previewed before accumulating 14 real nights on the ring.
MockHealthDataset generateMockDataset({DateTime? anchorDate}) {
  final today = anchorDate ?? DateTime.now();
  final endDay = DateTime(today.year, today.month, today.day);
  const totalDays = 30;
  final startDay = endDay.subtract(const Duration(days: totalDays - 1));

  final rng = math.Random(163); // Seeded with R11M deviceId for repeatability.
  final sleepSessions = <R11mSleepSession>[];
  final hrSamples = <R11mHrRecord>[];
  final spo2Samples = <Spo2Sample>[];
  final sportIntervals = <R11mSportRecord>[];
  final tagsByDay = <String, Set<String>>{};

  for (var i = 0; i < totalDays; i++) {
    final wakeDate = startDay.add(Duration(days: i));
    final bedDate = wakeDate.subtract(const Duration(days: 1));
    final bedHour = 22 + (i % 2);
    final bedMin = (i * 11) % 45;
    final bedDt = DateTime(
      bedDate.year,
      bedDate.month,
      bedDate.day,
      bedHour,
      bedMin,
    );

    final totalMinutes = 425 + (rng.nextInt(50) - 15); // ~6h50m to 7h40m
    final startS = localDateTimeToRingSeconds(bedDt);
    final endS = startS + totalMinutes * 60;
    final wakeKey = dayKeyFromLocalDate(wakeDate);

    // Apply realistic context tags on a few days and elevate last 2 nights to
    // demonstrate the 2-night Illness Watch verdict in demo mode.
    double nadirTarget = 53.5 + (rng.nextDouble() * 2.4 - 1.2);
    var awakeCount = 1 + (i % 2);
    var spo2Base = 98;

    if (i == 12) {
      tagsByDay[wakeKey] = {'Hard Workout'};
      nadirTarget += 4.2;
    } else if (i == 20) {
      tagsByDay[wakeKey] = {'Alcohol', 'Late Meal'};
      nadirTarget += 5.5;
      awakeCount = 3;
    } else if (i == totalDays - 2) {
      nadirTarget = 59.8; // Elevated night 1
      awakeCount = 2;
      spo2Base = 97;
    } else if (i == totalDays - 1) {
      nadirTarget = 61.4; // Elevated night 2 -> triggers Illness Watch
      awakeCount = 3;
      spo2Base = 96;
    }

    // Build realistic sleep cycle stages (4-5 ~90m cycles).
    final stages = <R11mSleepStage>[];
    var cursor = startS;
    var remTotal = 0;
    var deepTotal = 0;
    var lightTotal = 0;

    final cycles = 4 + (totalMinutes > 450 ? 1 : 0);
    final remainingTotal = totalMinutes * 60;
    for (var c = 0; c < cycles && cursor < endS; c++) {
      final cycleTarget = (remainingTotal / cycles).round();
      final deepShare = c < 2 ? 0.30 : 0.12;
      final remShare = c < 2 ? 0.16 : 0.30;

      final light1Dur = math.min(
        endS - cursor,
        (cycleTarget * 0.28).round(),
      );
      if (light1Dur > 60) {
        stages.add(
          R11mSleepStage(
            stageType: SleepStageCode.light.code,
            startS: cursor,
            durationS: light1Dur,
          ),
        );
        lightTotal += light1Dur;
        cursor += light1Dur;
      }

      final deepDur = math.min(
        endS - cursor,
        (cycleTarget * deepShare).round(),
      );
      if (deepDur > 60) {
        stages.add(
          R11mSleepStage(
            stageType: SleepStageCode.deep.code,
            startS: cursor,
            durationS: deepDur,
          ),
        );
        deepTotal += deepDur;
        cursor += deepDur;
      }

      if (c > 0 && awakeCount > 0 && cursor + 300 < endS) {
        const awakeDur = 240;
        stages.add(
          R11mSleepStage(
            stageType: SleepStageCode.awake.code,
            startS: cursor,
            durationS: awakeDur,
          ),
        );
        cursor += awakeDur;
        awakeCount--;
      }

      final light2Dur = math.min(
        endS - cursor,
        (cycleTarget * 0.24).round(),
      );
      if (light2Dur > 60) {
        stages.add(
          R11mSleepStage(
            stageType: SleepStageCode.light.code,
            startS: cursor,
            durationS: light2Dur,
          ),
        );
        lightTotal += light2Dur;
        cursor += light2Dur;
      }

      final remDur = math.min(
        endS - cursor,
        (cycleTarget * remShare).round(),
      );
      if (remDur > 60) {
        stages.add(
          R11mSleepStage(
            stageType: SleepStageCode.rem.code,
            startS: cursor,
            durationS: remDur,
          ),
        );
        remTotal += remDur;
        cursor += remDur;
      }
    }

    if (cursor < endS) {
      final tail = endS - cursor;
      stages.add(
        R11mSleepStage(
          stageType: SleepStageCode.light.code,
          startS: cursor,
          durationS: tail,
        ),
      );
      lightTotal += tail;
    }

    sleepSessions.add(
      R11mSleepSession(
        startS: startS,
        endS: endS,
        remS: remTotal,
        deepS: deepTotal,
        lightS: lightTotal,
        stages: stages,
      ),
    );

    // 15-min overnight HR samples forming a hammock curve (nadir ~40% in).
    final nadirPos = (i == 20 || i >= totalDays - 2) ? 0.65 : 0.38;
    for (var ts = startS; ts <= endS; ts += 15 * 60) {
      final frac = (ts - startS) / math.max(1, endS - startS);
      final dist = frac - nadirPos;
      final curve = 10.5 * dist * dist * 4.0;
      final jitter = rng.nextInt(3) - 1;
      final bpm = (nadirTarget + curve + jitter).round().clamp(40, 120);
      hrSamples.add(R11mHrRecord(timestampS: ts, type: 1, bpm: bpm));

      if ((ts - startS) % (60 * 60) == 0) {
        spo2Samples.add(
          Spo2Sample(
            timestampS: ts,
            spo2: (spo2Base + (rng.nextInt(2))).clamp(92, 100),
            sbp: 114 + rng.nextInt(8) + (i >= totalDays - 2 ? 6 : 0),
            dbp: 72 + rng.nextInt(6) + (i >= totalDays - 2 ? 4 : 0),
          ),
        );
      }
    }

    // Daytime 24h heart rate & vitals (08:00 to 21:30) for Heart graphs.
    final dayStartS = localDateTimeToRingSeconds(
      DateTime(wakeDate.year, wakeDate.month, wakeDate.day, 8, 0),
    );
    final dayEndS = localDateTimeToRingSeconds(
      DateTime(wakeDate.year, wakeDate.month, wakeDate.day, 21, 30),
    );
    for (var ts = dayStartS; ts <= dayEndS; ts += 30 * 60) {
      final hour = ringSecondsToLocalDateTime(ts).hour;
      var dayBpm = 68 + rng.nextInt(12);
      if (hour >= 17 && hour <= 18) {
        dayBpm += (i == 12) ? 58 : 26; // Afternoon walk / workout peak
      } else if (hour >= 12 && hour <= 14) {
        dayBpm += 10;
      }
      hrSamples.add(
        R11mHrRecord(
          timestampS: ts,
          type: 0,
          bpm: dayBpm.clamp(45, 165),
        ),
      );
      if (hour == 9 || hour == 15 || hour == 20) {
        spo2Samples.add(
          Spo2Sample(
            timestampS: ts,
            spo2: (spo2Base + rng.nextInt(2)).clamp(94, 100),
            sbp: 116 + rng.nextInt(9),
            dbp: 74 + rng.nextInt(7),
          ),
        );
      }
    }

    // Daytime sport activity intervals for the wake day.
    final morningS = localDateTimeToRingSeconds(
      DateTime(wakeDate.year, wakeDate.month, wakeDate.day, 8, 30),
    );
    final dailySteps = 6200 + rng.nextInt(4800) - (i >= totalDays - 2 ? 2200 : 0);
    for (var b = 0; b < 4; b++) {
      final bStart = morningS + b * 3 * 3600;
      final bSteps = (dailySteps / 4).round() + (b == 1 ? 350 : 0);
      sportIntervals.add(
        R11mSportRecord(
          startS: bStart,
          endS: bStart + 1800,
          steps: bSteps,
          distanceM: (bSteps * 0.74).round(),
          calories: (bSteps * 0.041).round(),
        ),
      );
    }
  }

  final batterySamples = <BatterySample>[];
  var mockPct = 92;
  final batStart = DateTime(today.year, today.month, today.day, 0, 0)
      .subtract(const Duration(days: 6));
  for (var h = 0; h <= 6 * 24; h += 6) {
    final dt = batStart.add(Duration(hours: h));
    var state = 0; // normal
    if (h == 72) {
      mockPct = 100;
      state = 3; // full after mid-week charge
    } else if (h == 66) {
      mockPct = 34;
      state = 2; // charging
    } else {
      mockPct = (mockPct - 4).clamp(15, 100);
      if (mockPct <= 20) state = 1;
    }
    batterySamples.add(
      BatterySample(
        timestampS: localDateTimeToRingSeconds(dt),
        batteryPct: mockPct,
        batteryState: state,
        deviceId: 'DEMO_R11M',
        source: 'sync',
      ),
    );
  }

  return MockHealthDataset(
    sleepSessions: sleepSessions,
    hrSamples: hrSamples,
    spo2Samples: spo2Samples,
    sportIntervals: sportIntervals,
    tagsByDay: tagsByDay,
    batterySamples: batterySamples,
  );
}
