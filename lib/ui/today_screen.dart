import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../analytics/baselines.dart';
import '../analytics/wellness_metrics.dart';
import '../ble/r11m_protocol.dart';
import '../data/local_db.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'activity_screen.dart';
import 'widgets/activity_rings.dart';
import 'widgets/desktop_status_bar.dart';
import 'widgets/dot_widgets.dart';

class TodayScreen extends StatelessWidget {
  const TodayScreen({
    super.key,
    required this.state,
    this.onOpenTrends,
    this.onOpenSleep,
    this.onOpenHeart,
  });

  final AppState state;
  final VoidCallback? onOpenTrends;
  final VoidCallback? onOpenSleep;
  final VoidCallback? onOpenHeart;

  @override
  Widget build(BuildContext context) {
    final eval = state.evaluation;
    final latest = eval.latestNight;
    final dayKey = state.activeDayKey;

    final ringsCard = AppleActivityRingsCard(
      onTap: () => openActivityDetail(context, state),
      rings: [
        ActivityRingSpec(
          label: 'Move',
          valueText: '${state.todayCalories} kcal',
          goalText: '${state.settings.caloriesGoal} kcal',
          progress: state.todayCalories /
              (state.settings.caloriesGoal > 0
                  ? state.settings.caloriesGoal
                  : 450),
          startColor: const Color(0xFFFF3B7F),
          endColor: const Color(0xFFFB7185),
        ),
        ActivityRingSpec(
          label: 'Steps',
          valueText: '${state.todaySteps}',
          goalText: '${state.settings.stepGoal}',
          progress: state.todaySteps /
              (state.settings.stepGoal > 0 ? state.settings.stepGoal : 9000),
          startColor: const Color(0xFF4ADE80),
          endColor: AppColors.teal,
        ),
        ActivityRingSpec(
          label: 'Sleep',
          valueText: '${state.latestSleepHours.toStringAsFixed(1)}h',
          goalText: '${state.settings.sleepGoalHours.toStringAsFixed(1)}h',
          progress: state.latestSleepHours /
              (state.settings.sleepGoalHours > 0
                  ? state.settings.sleepGoalHours
                  : 7.5),
          startColor: const Color(0xFF38BDF8),
          endColor: AppColors.deepBlue,
        ),
      ],
    );

    final sleepSpark = [
      for (final n in state.evaluation.nights.reversed.take(10).toList().reversed)
        (n.session.endS > n.session.startS
                ? n.session.endS - n.session.startS
                : n.session.totalDurationS) /
            3600.0,
    ];
    final hrSamples = state.hrSamples;
    final hrTail = hrSamples.length > 14
        ? hrSamples.sublist(hrSamples.length - 14)
        : hrSamples;
    final hrSpark = [
      for (final h in hrTail)
        if (h.bpm > 25) state.calibrateHr(h.bpm).toDouble(),
    ];
    final stepByDay = <String, int>{};
    for (final s in state.sportIntervals) {
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS));
      stepByDay[k] = (stepByDay[k] ?? 0) + s.steps;
    }
    final stepKeys = stepByDay.keys.toList()..sort();
    final stepTail = stepKeys.length > 10
        ? stepKeys.sublist(stepKeys.length - 10)
        : stepKeys;
    final stepSpark = [
      for (final k in stepTail) stepByDay[k]!.toDouble(),
    ];

    final statusStrip = _CompactStatusStrip(
      eval: eval,
      demoMode: state.demoMode,
      onTap: onOpenTrends,
    );
    final vibeCard = _DailyVibeCard(vibe: state.dailyVibe);
    final ringSyncCard = _RingSyncCard(state: state);
    final metricsRow = _MetricTilesRow(
      latest: latest,
      sleepScore: state.latestSleepScore,
      latestHrBpm: state.latestHrBpm,
      latestBp: state.latestBp,
      latestSpo2Pct: state.latestSpo2Pct,
      stressIndex: state.currentStressIndex,
      steps: state.todaySteps,
      distanceM: state.todayDistanceM,
      calories: state.todayCalories,
      avgSpeedKmh: state.liveWalkingSpeedKmh ?? state.todayAvgSpeedKmh,
      sleepSpark: sleepSpark,
      hrSpark: hrSpark,
      stepSpark: stepSpark,
      onSleepTap: onOpenSleep,
      onHeartTap: onOpenHeart,
      onActivityTap: () => openActivityDetail(context, state),
    );
    final tagsCard = _ContextTagsCard(
      baseDayKey: dayKey,
      tagsByDay: state.tagsByDay,
      onToggle: state.toggleTag,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 768;
        final isWideDesktop = constraints.maxWidth >= 1024;
        if (isDesktop) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
            children: [
              DesktopStatusBar(title: 'Today', state: state),
              if (state.errorMessage != null) ...[
                _BannerNotice(
                  message: state.errorMessage!,
                  color: AppColors.nothingRed,
                  icon: Icons.error_outline,
                ),
                const SizedBox(height: 16),
              ],
              if (eval.status == BaselineStatus.illnessWatch ||
                  eval.status == BaselineStatus.strain) ...[
                statusStrip,
                const SizedBox(height: 16),
              ],
              if (isWideDesktop) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: vibeCard),
                    const SizedBox(width: 24),
                    Expanded(flex: 5, child: tagsCard),
                  ],
                ),
                const SizedBox(height: 24),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: ringsCard),
                    const SizedBox(width: 24),
                    Expanded(flex: 7, child: metricsRow),
                  ],
                ),
              ] else ...[
                vibeCard,
                const SizedBox(height: 20),
                tagsCard,
                const SizedBox(height: 20),
                ringsCard,
                const SizedBox(height: 20),
                metricsRow,
              ],
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            if (state.errorMessage != null) ...[
              _BannerNotice(
                message: state.errorMessage!,
                color: AppColors.nothingRed,
                icon: Icons.error_outline,
              ),
              const SizedBox(height: 10),
            ],
            statusStrip,
            const SizedBox(height: 10),
            vibeCard,
            const SizedBox(height: 10),
            ringSyncCard,
            const SizedBox(height: 12),
            ringsCard,
            const SizedBox(height: 12),
            metricsRow,
            const SizedBox(height: 12),
            tagsCard,
          ],
        );
      },
    );
  }
}

class _BannerNotice extends StatelessWidget {
  const _BannerNotice({
    required this.message,
    required this.color,
    required this.icon,
  });

  final String message;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return HairlineCard(
      color: color.withValues(alpha: 0.12),
      borderColor: color.withValues(alpha: 0.4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: color, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactStatusStrip extends StatelessWidget {
  const _CompactStatusStrip({
    required this.eval,
    required this.demoMode,
    this.onTap,
  });

  final BaselineEvaluation eval;
  final bool demoMode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isAlert = eval.status == BaselineStatus.illnessWatch ||
        eval.status == BaselineStatus.strain;
    final (accent, icon, text) = switch (eval.status) {
      BaselineStatus.illnessWatch => (
          AppColors.coral,
          Icons.health_and_safety_outlined,
          eval.headline,
        ),
      BaselineStatus.strain => (
          AppColors.amber,
          Icons.bolt_outlined,
          eval.headline,
        ),
      BaselineStatus.learning => (
          AppColors.deepBlue,
          Icons.auto_graph_outlined,
          eval.headline,
        ),
      BaselineStatus.optimal => (
          AppColors.teal,
          Icons.verified_outlined,
          'Baseline optimal',
        ),
    };

    return HairlineCard(
      onTap: onTap,
      color: isAlert ? accent.withValues(alpha: 0.12) : AppColors.card,
      borderColor: isAlert ? accent.withValues(alpha: 0.45) : AppColors.hairline,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: accent, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: isAlert ? AppColors.textPrimary : AppColors.textSecondary,
                fontSize: 12,
                fontWeight: isAlert ? FontWeight.w600 : FontWeight.w500,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (demoMode) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.cardElevated,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppColors.hairline),
              ),
              child: const Text(
                'DEMO',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 4),
          ],
          const Icon(
            Icons.chevron_right,
            size: 16,
            color: AppColors.textMuted,
          ),
        ],
      ),
    );
  }

}
class _RingSyncCard extends StatelessWidget {
  const _RingSyncCard({required this.state});

  final AppState state;

  String _fmtShortTime(DateTime? dt) {
    if (dt == null) return '--:--';
    final now = DateTime.now();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '$hh:$mm';
    }
    return '${dt.month}/${dt.day} $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final batteryPct = state.currentBatteryPct;
    final batState = state.currentBatteryState;
    final batEst = state.batteryEstimate;

    final autoTime = state.lastAutoSyncAt;
    final lastSync = state.lastSyncAt;
    final syncLabel = autoTime != null
        ? 'Auto ${_fmtShortTime(autoTime)}'
        : lastSync != null
            ? 'Synced ${_fmtShortTime(lastSync)}'
            : (state.isConnected ? 'Ready' : 'Offline');

    return HairlineCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Tooltip(
                message: state.isConnected
                    ? 'Ring connected (tap to disconnect)'
                    : 'Connect ring',
                child: InkWell(
                  onTap: state.isConnected
                      ? state.disconnectRing
                      : () => showRingPickerDialog(context, state),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: (state.isConnected
                              ? AppColors.teal
                              : AppColors.textMuted)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: state.isConnected
                            ? AppColors.teal.withValues(alpha: 0.5)
                            : AppColors.hairline,
                      ),
                    ),
                    child: Icon(
                      Icons.radio_button_checked,
                      color: state.isConnected
                          ? AppColors.teal
                          : AppColors.textMuted,
                      size: 18,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (batteryPct != null)
                Tooltip(
                  message: 'Battery history & remaining estimate',
                  child: InkWell(
                    onTap: () => showBatteryHistoryDialog(context, state),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cardElevated,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            batState == R11mBatteryState.charging
                                ? Icons.battery_charging_full
                                : Icons.battery_std,
                            size: 14,
                            color: batteryPct > 20
                                ? AppColors.teal
                                : AppColors.coral,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '$batteryPct% · ${batEst.formattedRemaining}',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    syncLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _CircleSyncButton(
                busy: state.isSyncing || state.isAutoConnecting,
                accent: state.isConnected ? AppColors.teal : AppColors.textSecondary,
                tooltip: state.isConnected ? 'Sync ring' : 'Connect & sync ring',
                onTap: () {
                  if (state.isConnected) {
                    state.syncRingNow();
                  } else if (state.settings.savedDeviceId != null) {
                    state.attemptAutoConnect();
                  } else {
                    showRingPickerDialog(context, state);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, color: AppColors.hairline),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _DeviceSyncChip(
                icon: Icons.radio_button_checked,
                nickname: 'Ring',
                online: state.isConnected,
                lastSyncText: _fmtShortTime(state.lastSyncAt),
                busy: state.isSyncing || state.isAutoConnecting,
                onSync: () {
                  if (state.isConnected) {
                    state.syncRingNow();
                  } else if (state.settings.savedDeviceId != null) {
                    state.attemptAutoConnect();
                  } else {
                    showRingPickerDialog(context, state);
                  }
                },
              ),
              if (state.settings.hasPairedPeer)
                _DeviceSyncChip(
                  icon: Icons.devices_other,
                  nickname: state.settings.pairedPeerName ?? 'Peer',
                  online: state.pairedPeerOnline,
                  lastSyncText: _fmtShortTime(state.lastLanSyncAt),
                  busy: state.isLanSyncing,
                  onSync: () => state.syncWithLanPeer(),
                ),
            ],
          ),
        ],
      ),
    );
  }

}
class _CircleSyncButton extends StatelessWidget {
  const _CircleSyncButton({
    required this.busy,
    required this.accent,
    required this.tooltip,
    required this.onTap,
  });

  final bool busy;
  final Color accent;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: accent.withValues(alpha: 0.14),
        shape: CircleBorder(
          side: BorderSide(color: accent.withValues(alpha: 0.45)),
        ),
        child: InkWell(
          onTap: busy ? null : onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 32,
            height: 32,
            child: Center(
              child: busy
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accent,
                      ),
                    )
                  : Icon(Icons.sync, size: 16, color: accent),
            ),
          ),
        ),
      ),
    );
  }
}

class _DeviceSyncChip extends StatelessWidget {
  const _DeviceSyncChip({
    required this.icon,
    required this.nickname,
    required this.online,
    required this.lastSyncText,
    required this.busy,
    required this.onSync,
  });

  final IconData icon;
  final String nickname;
  final bool? online;
  final String lastSyncText;
  final bool busy;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final dotColor = switch (online) {
      true => AppColors.teal,
      false => AppColors.coral,
      null => AppColors.textMuted,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
      decoration: BoxDecoration(
        color: AppColors.cardElevated,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.textSecondary),
          const SizedBox(width: 5),
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            nickname,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            lastSyncText,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 10,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: busy ? null : onSync,
            customBorder: const CircleBorder(),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.card,
                border: Border.all(color: AppColors.hairline),
              ),
              child: Center(
                child: busy
                    ? const SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: AppColors.teal,
                        ),
                      )
                    : const Icon(
                        Icons.sync,
                        size: 12,
                        color: AppColors.textSecondary,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

}
class _DailyVibeCard extends StatelessWidget {
  const _DailyVibeCard({required this.vibe});

  final DailyVibeSummary vibe;

  @override
  Widget build(BuildContext context) {
    final accent = switch (vibe.tone) {
      'strain' => AppColors.nothingRed,
      'active' => AppColors.teal,
      'rest' => AppColors.amber,
      'calm' => AppColors.deepBlue,
      _ => AppColors.teal,
    };

    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                'DAILY STATE',
                style: AppText.monoLabel(color: AppColors.textMuted),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  vibe.comparison,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.monoLabel(
                    color: AppColors.textSecondary,
                    size: 10,
                    spacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            vibe.headline,
            style: AppText.heroNumber(
              size: 26 * AppScale.desktopFactor(context),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            vibe.subtitle,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

}
class _MetricTilesRow extends StatelessWidget {
  const _MetricTilesRow({
    required this.latest,
    required this.sleepScore,
    required this.latestHrBpm,
    required this.latestBp,
    required this.latestSpo2Pct,
    required this.stressIndex,
    required this.steps,
    required this.distanceM,
    required this.calories,
    this.avgSpeedKmh,
    this.sleepSpark = const [],
    this.hrSpark = const [],
    this.stepSpark = const [],
    this.onSleepTap,
    this.onHeartTap,
    this.onActivityTap,
  });

  final NightAnalysis? latest;
  final SleepScoreResult? sleepScore;
  final int? latestHrBpm;
  final ({int sbp, int dbp})? latestBp;
  final int? latestSpo2Pct;
  final StressIndexResult? stressIndex;
  final int steps;
  final int distanceM;
  final int calories;
  final double? avgSpeedKmh;
  final List<double> sleepSpark;
  final List<double> hrSpark;
  final List<double> stepSpark;
  final VoidCallback? onSleepTap;
  final VoidCallback? onHeartTap;
  final VoidCallback? onActivityTap;

  String _fmtDuration(int seconds) {
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    return '${h}h ${m}m';
  }

  @override
  Widget build(BuildContext context) {
    final session = latest?.session;
    final sleepVal = session != null
        ? _fmtDuration(session.endS > session.startS
            ? session.endS - session.startS
            : session.totalDurationS)
        : '--';
    final sleepStats = [
      (
        label: 'DEEP',
        value: session != null ? _fmtDuration(session.deepS) : '--',
      ),
      (
        label: 'REM',
        value: session != null ? _fmtDuration(session.remS) : '--',
      ),
      (
        label: 'EFFICIENCY',
        value: sleepScore != null ? '${sleepScore!.efficiencyPct}%' : '--',
      ),
    ];

    final rhr = latest?.nocturnalHr;
    final heartVal = latestHrBpm != null
        ? '$latestHrBpm bpm'
        : (rhr != null ? '${rhr.restingHr.toStringAsFixed(0)} bpm' : '--');
    final heartStats = [
      (
        label: 'BP MMHG',
        value: latestBp != null ? '${latestBp!.sbp}/${latestBp!.dbp}' : '--',
      ),
      (
        label: 'SPO2',
        value: latestSpo2Pct != null ? '$latestSpo2Pct%' : '--',
      ),
      (
        label: 'RESTING',
        value: rhr != null ? '${rhr.restingHr.toStringAsFixed(0)} bpm' : '--',
      ),
    ];

    final km = (distanceM / 1000.0).toStringAsFixed(2);
    final actVal = '$steps';
    final actStats = [
      (
        label: 'AVG SPEED',
        value: avgSpeedKmh != null
            ? '${avgSpeedKmh!.toStringAsFixed(1)} km/h'
            : '--',
      ),
      (
        label: 'DISTANCE',
        value: '$km km',
      ),
      (
        label: 'CALORIES',
        value: '$calories kcal',
      ),
    ];

    final tiles = [
      _RichMetricCard(
        label: 'SLEEP',
        value: sleepVal,
        badge: sleepScore != null
            ? '${sleepScore!.score}/100 · ${sleepScore!.label.toUpperCase()}'
            : null,
        stats: sleepStats,
        sparkValues: sleepSpark,
        accent: AppColors.textSecondary,
        onTap: onSleepTap,
      ),
      _RichMetricCard(
        label: 'HEART',
        value: heartVal,
        badge: stressIndex != null
            ? 'STRESS ${stressIndex!.score} · ${stressIndex!.label.toUpperCase()}'
            : null,
        stats: heartStats,
        sparkValues: hrSpark,
        highlightPeak: true,
        accent: AppColors.nothingRed,
        onTap: onHeartTap,
      ),
      _RichMetricCard(
        label: 'ACTIVITY',
        value: actVal,
        badge: avgSpeedKmh != null
            ? '${avgSpeedKmh!.toStringAsFixed(1)} KM/H'
            : null,
        stats: actStats,
        sparkValues: stepSpark,
        accent: AppColors.textPrimary,
        onTap: onActivityTap,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 600) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                Expanded(child: tiles[i]),
                if (i < tiles.length - 1) const SizedBox(width: 14),
              ],
            ],
          );
        }
        return Column(
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              tiles[i],
              if (i < tiles.length - 1) const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }
}

class _RichMetricCard extends StatelessWidget {
  const _RichMetricCard({
    required this.label,
    required this.value,
    required this.stats,
    required this.accent,
    this.sparkValues = const [],
    this.highlightPeak = false,
    this.badge,
    this.onTap,
  });

  final String label;
  final String value;
  final String? badge;
  final List<({String label, String value})> stats;
  final List<double> sparkValues;
  final bool highlightPeak;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return HairlineCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: AppText.monoLabel(color: AppColors.textSecondary),
              ),
              const SizedBox(width: 6),
              if (badge != null)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cardElevated,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.hairline),
                      ),
                      child: Text(
                        badge!,
                        style: AppText.monoLabel(
                          color: accent,
                          size: 8.5,
                          spacing: 0.6,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                )
              else
                const Spacer(),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                const Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppText.heroNumber(
                size: 32 * AppScale.desktopFactor(context),
              ),
            ),
          ),
          const SizedBox(height: 10),
          DotSparkline(
            values: sparkValues,
            height: 22,
            highlightPeak: highlightPeak,
          ),
          const SizedBox(height: 10),
          const DottedDivider(),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final st in stats)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        st.label,
                        style: AppText.monoLabel(
                          color: AppColors.textMuted,
                          size: 8.5,
                          spacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        st.value,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

}
class _ContextTagsCard extends StatefulWidget {
  const _ContextTagsCard({
    required this.baseDayKey,
    required this.tagsByDay,
    required this.onToggle,
  });

  final String baseDayKey;
  final Map<String, Set<String>> tagsByDay;
  final Future<void> Function(String dayKey, String tag) onToggle;

  @override
  State<_ContextTagsCard> createState() => _ContextTagsCardState();
}

class _ContextTagsCardState extends State<_ContextTagsCard> {
  int _dayOffset = 0;

  static (String emoji, Color color) _tagMeta(String tag) => switch (tag) {
        'Alcohol' => ('🍷', AppColors.amber),
        'Hard Workout' => ('🏋️', AppColors.teal),
        'Late Meal' => ('🍕', AppColors.amber),
        'Travel' => ('✈️', AppColors.deepBlue),
        'Sick' => ('🤒', AppColors.coral),
        'Battery Out' => ('🔋', AppColors.coral),
        _ => ('🏷️', AppColors.teal),
      };

  String _selectedDayKey() {
    if (_dayOffset == 0) return widget.baseDayKey;
    final parsed = DateTime.tryParse(widget.baseDayKey) ?? DateTime.now();
    return dayKeyFromLocalDate(parsed.subtract(Duration(days: _dayOffset)));
  }

  @override
  Widget build(BuildContext context) {
    final dayKey = _selectedDayKey();
    final activeTags = widget.tagsByDay[dayKey] ?? const <String>{};

    return HairlineCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Context Tags',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Previous day',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: () => setState(() => _dayOffset++),
                icon: const Icon(
                  Icons.chevron_left,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _openCalendarPicker(context, dayKey),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.cardElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.calendar_month,
                        size: 13,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _dayOffset == 0 ? 'Today · $dayKey' : dayKey,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Next day',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                onPressed: _dayOffset > 0
                    ? () => setState(() => _dayOffset--)
                    : null,
                icon: Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: _dayOffset > 0
                      ? AppColors.textSecondary
                      : AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in kAvailableDailyTags)
                Builder(
                  builder: (context) {
                    final selected = activeTags.contains(tag);
                    final (emoji, accent) = _tagMeta(tag);
                    return FilterChip(
                      avatar: Text(emoji, style: const TextStyle(fontSize: 14)),
                      label: Text(tag),
                      selected: selected,
                      onSelected: (_) => widget.onToggle(dayKey, tag),
                      showCheckmark: false,
                      selectedColor: accent.withValues(alpha: 0.2),
                      backgroundColor: AppColors.cardElevated,
                      side: BorderSide(
                        color: selected ? accent : AppColors.hairline,
                      ),
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openCalendarPicker(
    BuildContext context,
    String selectedDayKey,
  ) async {
    final baseDt = DateTime.tryParse(widget.baseDayKey) ?? DateTime.now();
    final baseDate = DateTime(baseDt.year, baseDt.month, baseDt.day);
    final selDt = DateTime.tryParse(selectedDayKey) ?? baseDate;

    final picked = await showDialog<DateTime>(
      context: context,
      builder: (ctx) => _TagCalendarDialog(
        initialMonth: DateTime(selDt.year, selDt.month, 1),
        selectedDate: DateTime(selDt.year, selDt.month, selDt.day),
        maxDate: baseDate,
        tagsByDay: widget.tagsByDay,
        tagColor: (tag) => _tagMeta(tag).$2,
      ),
    );
    if (picked == null || !mounted) return;
    final diff = baseDate.difference(picked).inDays;
    setState(() => _dayOffset = diff < 0 ? 0 : diff);
  }
}

class _TagCalendarDialog extends StatefulWidget {
  const _TagCalendarDialog({
    required this.initialMonth,
    required this.selectedDate,
    required this.maxDate,
    required this.tagsByDay,
    required this.tagColor,
  });

  final DateTime initialMonth;
  final DateTime selectedDate;
  final DateTime maxDate;
  final Map<String, Set<String>> tagsByDay;
  final Color Function(String tag) tagColor;

  @override
  State<_TagCalendarDialog> createState() => _TagCalendarDialogState();
}

class _TagCalendarDialogState extends State<_TagCalendarDialog> {
  late DateTime _month;

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  void initState() {
    super.initState();
    _month = widget.initialMonth;
  }

  @override
  Widget build(BuildContext context) {
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final firstWeekdayOffset =
        (DateTime(_month.year, _month.month, 1).weekday - 1) % 7;
    final canNextMonth =
        _month.year < widget.maxDate.year ||
        (_month.year == widget.maxDate.year &&
            _month.month < widget.maxDate.month);

    return AlertDialog(
      backgroundColor: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.hairline),
      ),
      titlePadding: const EdgeInsets.fromLTRB(16, 14, 12, 6),
      contentPadding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
      title: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(
              () => _month = DateTime(_month.year, _month.month - 1, 1),
            ),
            icon: const Icon(Icons.chevron_left, color: AppColors.textPrimary),
          ),
          Expanded(
            child: Text(
              '${_months[_month.month - 1]} ${_month.year}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: canNextMonth
                ? () => setState(
                    () => _month = DateTime(_month.year, _month.month + 1, 1),
                  )
                : null,
            icon: Icon(
              Icons.chevron_right,
              color: canNextMonth
                  ? AppColors.textPrimary
                  : AppColors.textMuted,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                  Expanded(
                    child: Center(
                      child: Text(
                        d,
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: firstWeekdayOffset + daysInMonth,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 0.92,
              ),
              itemBuilder: (context, idx) {
                if (idx < firstWeekdayOffset) {
                  return const SizedBox.shrink();
                }
                final day = idx - firstWeekdayOffset + 1;
                final dt = DateTime(_month.year, _month.month, day);
                final isFuture = dt.isAfter(widget.maxDate);
                final isSelected = dt == widget.selectedDate;
                final dk = dayKeyFromLocalDate(dt);
                final tags = widget.tagsByDay[dk] ?? const <String>{};

                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: isFuture ? null : () => Navigator.of(context).pop(dt),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.cardElevated
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.nothingRed
                            : Colors.transparent,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$day',
                          style: TextStyle(
                            color: isFuture
                                ? AppColors.textMuted
                                : AppColors.textPrimary,
                            fontSize: 12,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 3),
                        if (tags.isNotEmpty)
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 2,
                            runSpacing: 2,
                            children: [
                              for (final t in kAvailableDailyTags)
                                if (tags.contains(t))
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: widget.tagColor(t),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                            ],
                          )
                        else
                          const SizedBox(height: 5),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                for (final t in kAvailableDailyTags)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: widget.tagColor(t),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        t,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showRingPickerDialog(
  BuildContext context,
  AppState state,
) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _RingPickerDialog(state: state),
  );
}

class _RingPickerDialog extends StatefulWidget {
  const _RingPickerDialog({required this.state});

  final AppState state;

  @override
  State<_RingPickerDialog> createState() => _RingPickerDialogState();
}

class _RingPickerDialogState extends State<_RingPickerDialog> {
  late final TextEditingController _macCtrl;

  @override
  void initState() {
    super.initState();
    _macCtrl = TextEditingController(
      text: widget.state.settings.savedDeviceId ?? '',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.state.startScan();
      }
    });
  }

  @override
  void dispose() {
    if (widget.state.isScanning) {
      Future.microtask(widget.state.stopScan);
    }
    _macCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return ListenableBuilder(
      listenable: state,
      builder: (ctx, _) => AlertDialog(
        backgroundColor: AppColors.card,
        title: const Text('Connect R11M Ring'),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (state.isScanning)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: LinearProgressIndicator(color: AppColors.teal),
                  ),
                const Text(
                  'If your computer is currently connected to the ring, disconnect there first.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text(
                    'Show all BLE devices',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: state.scanAllBleDevices,
                  activeThumbColor: AppColors.teal,
                  onChanged: state.setScanAllBleDevices,
                ),
                if (state.discoveredRings.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      state.isScanning
                          ? 'Scanning Bluetooth LE...'
                          : 'No devices discovered.',
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: state.discoveredRings.length,
                      itemBuilder: (_, idx) {
                        final dev = state.discoveredRings[idx];
                        return ListTile(
                          dense: true,
                          title: Text(
                            dev.name?.isNotEmpty == true
                                ? dev.name!
                                : 'Unnamed BLE Device',
                          ),
                          subtitle: Text(dev.deviceId),
                          trailing: Text(
                            dev.rssi != null ? '${dev.rssi} dBm' : '',
                            style: const TextStyle(color: AppColors.textMuted),
                          ),
                          onTap: () async {
                            Navigator.of(ctx).pop();
                            await state.connectToDevice(dev);
                          },
                        );
                      },
                    ),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _macCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Or enter ring MAC',
                          hintText: 'CA:50:2D:0B:B3:82',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () async {
                        final mac = _macCtrl.text.trim();
                        if (mac.isEmpty) return;
                        Navigator.of(ctx).pop();
                        await state.connectByAddress(mac);
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.teal,
                        foregroundColor: AppColors.canvas,
                      ),
                      child: const Text('Connect'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: state.isScanning ? state.stopScan : state.startScan,
            child: Text(state.isScanning ? 'Stop' : 'Rescan'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

void showBatteryHistoryDialog(BuildContext context, AppState state) {
  final samples = List<BatterySample>.of(state.batterySamples);
  final liveInfo = state.deviceInfo;
  if (liveInfo != null && samples.isEmpty) {
    samples.add(
      BatterySample(
        timestampS: localDateTimeToRingSeconds(DateTime.now()),
        batteryPct: liveInfo.batteryPct,
        batteryState: liveInfo.batteryState.code,
        deviceId: state.connectedDeviceId ?? 'r11m',
        source: 'live',
      ),
    );
  }

  final latest = samples.isNotEmpty ? samples.last : null;
  final batState = liveInfo?.batteryState ??
      (latest != null
          ? R11mBatteryState.fromCode(latest.batteryState)
          : R11mBatteryState.unknown);
  final stateLabel = switch (batState) {
    R11mBatteryState.charging => 'Charging',
    R11mBatteryState.full => 'Full',
    R11mBatteryState.low => 'Low',
    R11mBatteryState.normal => 'Discharging',
    R11mBatteryState.unknown => 'Logged',
  };

  // Estimate net discharge rate across the latest monotonic uncharged segment.
  double? drainPerDay;
  if (samples.length >= 2) {
    var segStart = samples.length - 1;
    while (segStart > 0 &&
        samples[segStart - 1].batteryPct >= samples[segStart].batteryPct &&
        samples[segStart].batteryState != R11mBatteryState.charging.code) {
      segStart--;
    }
    final first = samples[segStart];
    final last = samples.last;
    final hours = (last.timestampS - first.timestampS) / 3600.0;
    final drop = first.batteryPct - last.batteryPct;
    if (hours >= 1.0 && drop > 0) {
      drainPerDay = (drop / hours) * 24.0;
    }
  }

  final firstTs = samples.isNotEmpty ? samples.first.timestampS : 0;
  final lastTs = samples.isNotEmpty ? samples.last.timestampS : 0;
  final spanHours = math.max(1.0, (lastTs - firstTs) / 3600.0);
  final spots = [
    for (final b in samples)
      FlSpot(
        (b.timestampS - firstTs) / 3600.0,
        b.batteryPct.toDouble().clamp(0, 100),
      ),
  ];

  String fmtDt(int ts) {
    final dt = ringSecondsToLocalDateTime(ts);
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$m/$d $hh:$mm';
  }

  showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.card,
      title: Row(
        children: [
          Icon(
            batState == R11mBatteryState.charging
                ? Icons.battery_charging_full
                : Icons.battery_std,
            color: (latest?.batteryPct ?? 100) > 20
                ? AppColors.teal
                : AppColors.coral,
          ),
          const SizedBox(width: 8),
          const Expanded(child: Text('Ring Battery State')),
          if (latest != null)
            Text(
              '${latest.batteryPct}%',
              style: const TextStyle(
                color: AppColors.teal,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                Text(
                  'State: $stateLabel',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                Text(
                  'Logged: ${samples.length} pts • Sync logs: ${state.syncLogsCount}',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                if (state.batteryEstimate.remaining != null)
                  Text(
                    'Est. ${state.batteryEstimate.formattedRemaining}'
                    '${state.batteryEstimate.effectivePctPerDay != null ? ' (~${state.batteryEstimate.effectivePctPerDay!.toStringAsFixed(1)}%/d eff.)' : ''}',
                    style: const TextStyle(
                      color: AppColors.teal,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  )
                else if (drainPerDay != null)
                  Text(
                    'Drain: ~${drainPerDay.toStringAsFixed(1)}%/day',
                    style: const TextStyle(
                      color: AppColors.amber,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (spots.length < 2)
              SizedBox(
                height: 140,
                child: Center(
                  child: Text(
                    samples.isEmpty
                        ? 'Connect or sync the ring to start logging battery history.'
                        : 'Only 1 battery reading logged (${samples.first.batteryPct}% at ${fmtDt(samples.first.timestampS)}).\nSync or connect again later to plot the curve.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
              )
            else
              SizedBox(
                height: 210,
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: spanHours,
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
                    extraLinesData: ExtraLinesData(
                      horizontalLines: [
                        HorizontalLine(
                          y: 20,
                          color: AppColors.coral.withValues(alpha: 0.45),
                          strokeWidth: 1,
                          dashArray: [5, 5],
                        ),
                      ],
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
                          reservedSize: 36,
                          interval: 25,
                          getTitlesWidget: (v, _) => Text(
                            '${v.toInt()}%',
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
                          interval: spanHours / 2,
                          getTitlesWidget: (v, _) {
                            final ts = firstTs + (v * 3600).round();
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                fmtDt(ts),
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
                        getTooltipItems: (touched) => touched.map((spot) {
                          final ts = firstTs + (spot.x * 3600).round();
                          return LineTooltipItem(
                            '${spot.y.round()}%\n${fmtDt(ts)}',
                            const TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: spots,
                        isCurved: false,
                        color: AppColors.teal,
                        barWidth: 2.5,
                        dotData: FlDotData(show: spots.length <= 24),
                        belowBarData: BarAreaData(
                          show: true,
                          color: AppColors.teal.withValues(alpha: 0.14),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
