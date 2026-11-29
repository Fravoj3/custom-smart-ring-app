import '../state/app_state.dart';

String _fmtDur(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  return '${h}h ${m}m';
}

Map<String, dynamic> buildHealthWidgetPayload(AppState state) {
  final calGoal =
      state.settings.caloriesGoal > 0 ? state.settings.caloriesGoal : 450;
  final stepGoal = state.settings.stepGoal > 0 ? state.settings.stepGoal : 9000;
  final sleepGoal =
      state.settings.sleepGoalHours > 0 ? state.settings.sleepGoalHours : 7.5;

  final latestNight = state.evaluation.latestNight;
  final session = latestNight?.session;
  final sleepScore = state.latestSleepScore;
  final sleepDurS = session != null
      ? (session.endS > session.startS
          ? session.endS - session.startS
          : session.totalDurationS)
      : null;

  final rhr = latestNight?.nocturnalHr;
  final hrVal = state.latestHrBpm ?? rhr?.restingHr.round();
  final bp = state.latestBp;
  final spo2 = state.latestSpo2Pct;
  final stress = state.currentStressIndex;
  final spd = state.liveWalkingSpeedKmh ?? state.todayAvgSpeedKmh;
  final km = (state.todayDistanceM / 1000.0).toStringAsFixed(2);

  return <String, dynamic>{
    'updatedAt': DateTime.now().toIso8601String(),
    'moveProgress': (state.todayCalories / calGoal).clamp(0.0, 1.0),
    'stepsProgress': (state.todaySteps / stepGoal).clamp(0.0, 1.0),
    'sleepProgress': (state.latestSleepHours / sleepGoal).clamp(0.0, 1.0),
    'moveText': '${state.todayCalories} kcal',
    'stepsText': '${state.todaySteps}',
    'sleepShortText': '${state.latestSleepHours.toStringAsFixed(1)}h',
    'heartHr': hrVal != null ? '$hrVal bpm' : '-- bpm',
    'heartStress': stress != null ? 'STRESS ${stress.score}' : 'STRESS --',
    'heartVitals':
        'BP ${bp != null ? '${bp.sbp}/${bp.dbp}' : '--/--'}  •  SpO2 ${spo2 != null ? '$spo2%' : '--%'}',
    'heartRhr': rhr != null
        ? 'Resting ${rhr.restingHr.toStringAsFixed(0)} bpm'
        : 'Resting -- bpm',
    'activityVibe': state.dailyVibe.headline,
    'activitySpeed': spd != null
        ? '${state.liveWalkingSpeedKmh != null ? 'Live' : 'Avg'} ${spd.toStringAsFixed(1)} km/h'
        : 'Avg -- km/h',
    'activityDistCal': '$km km  •  ${state.todayCalories} kcal',
    'sleepDuration': sleepDurS != null ? _fmtDur(sleepDurS) : '--h --m',
    'sleepScore': sleepScore != null ? 'SCORE ${sleepScore.score}' : 'SCORE --',
    'sleepStages': session != null
        ? 'Deep ${_fmtDur(session.deepS)}  •  REM ${_fmtDur(session.remS)}'
        : 'Deep --  •  REM --',
    'sleepEff': sleepScore != null
        ? 'Efficiency ${sleepScore.efficiencyPct}%'
        : 'Efficiency --%',
  };
}
