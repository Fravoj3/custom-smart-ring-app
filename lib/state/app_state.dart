import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';

import '../analytics/baselines.dart';
import '../analytics/battery_estimator.dart';
import '../analytics/wellness_metrics.dart';
import '../ble/r11m_client.dart';
import '../ble/r11m_protocol.dart';
import '../data/app_settings.dart';
import '../data/lan_sync.dart';
import '../data/local_db.dart';
import '../data/mock_data.dart';
import '../data/syncthing_io.dart';
import '../platform/android_widget_bridge.dart';
import '../platform/background_sync_bridge.dart';
import '../platform/desktop_widget_bridge.dart';

class AppState extends ChangeNotifier {
  AppState({
    required this.db,
    R11mClient? client,
  }) : _client = client ?? R11mClient();

  final HealthStore db;
  final R11mClient _client;

  static const String _prefDemoMode = 'demo_mode';
  static const String _prefSyncFolder = 'syncthing_folder';
  static const String _prefAutoInterval = 'auto_monitor_interval';
  static const String _prefSettings = 'app_settings';
  static const String _prefLiveDailySteps = 'live_daily_steps';

  bool _initialized = false;
  bool _demoMode = false;
  bool _demoPinnedByUser = false;
  bool _isScanning = false;
  bool _isSyncing = false;
  bool _isAutoConnecting = false;
  String? _statusMessage;
  String? _errorMessage;
  DateTime? _lastSyncAt;

  AppSettings _settings = const AppSettings();

  final List<BleDevice> _discoveredRings = [];
  R11mDeviceInfo? _deviceInfo;
  String? _connectedName;
  int _autoMonitorMinutes = 30;
  String _syncthingFolder = '';
  SyncthingImportSummary? _lastSyncthingSummary;

  R11mLiveReading? _latestLiveReading;
  final List<R11mLiveReading> _liveHistory = [];
  LiveMeasureType? _activeLiveType;

  List<R11mSleepSession> _sleepSessions = const [];
  List<R11mHrRecord> _hrSamples = const [];
  List<Spo2Sample> _spo2Samples = const [];
  List<R11mSportRecord> _sportIntervals = const [];
  List<BatterySample> _batterySamples = const [];
  int _syncLogsCount = 0;
  int _lastLivePersistedS = 0;
  Map<String, Set<String>> _tagsByDay = const {};
  BaselineEvaluation _evaluation = BaselineAnalytics.evaluate(
    sessions: const [],
    hrSamples: const [],
    spo2Samples: const [],
    tagsByDay: const {},
  );

  late final MockHealthDataset _mockDataset = generateMockDataset();
  final Map<String, Set<String>> _demoTagsOverlay = {};

  StreamSubscription<BleDevice>? _scanSub;
  StreamSubscription<bool>? _connSub;
  StreamSubscription<R11mLiveReading>? _liveSub;
  StreamSubscription<R11mLiveSteps>? _liveStepsSub;
  Timer? _backgroundSyncTimer;
  Timer? _foregroundStepTimer;
  Timer? _lanAutoSyncTimer;
  Timer? _errorClearTimer;
  bool _backgroundTimerAllowed = true;
  bool _lanSyncAllowed = true;
  bool _isAppForeground = true;
  bool _isPollingSteps = false;
  DateTime? _lastForegroundStepSyncAt;
  R11mLiveSteps? _liveDailySteps;
  String? _liveDailyStepsDayKey;
  int? _fea1AnchorSteps;
  double? _liveWalkingSpeedKmh;
  int _liveBurstSteps = 0;
  DateTime? _lastStepIncreaseAt;
  ({DateTime at, int steps, double distM})? _speedStart;
  LanSyncService? _lanService;
  List<String> _localIps = const [];
  List<DiscoveredLanPeer> _discoveredLanPeers = const [];
  bool _isDiscoveringLan = false;
  bool _isLanSyncing = false;
  bool _scanAllBleDevices = false;
  String? _lanStatus;
  DateTime? _lastAutoSyncAt;
  DateTime? _lastLanSyncAt;
  bool? _pairedPeerOnline;

  bool get initialized => _initialized;
  bool get demoMode => _demoMode;
  bool get isScanning => _isScanning;
  bool get isSyncing => _isSyncing;
  bool get isAutoConnecting => _isAutoConnecting;
  bool get isPollingSteps => _isPollingSteps;
  bool get hasWechatStepStream => _client.hasWechatStepStream;
  DateTime? get lastForegroundStepSyncAt => _lastForegroundStepSyncAt;
  R11mLiveSteps? get liveStepsToday =>
      _liveDailyStepsDayKey == dayKeyFromLocalDate(DateTime.now())
          ? _liveDailySteps
          : null;
  double? get liveWalkingSpeedKmh => _liveWalkingSpeedKmh;
  int get liveBurstSteps => _liveBurstSteps;
  bool get scanAllBleDevices => _scanAllBleDevices;
  bool get isConnected => _client.isConnected;
  String? get connectedDeviceId => _client.connectedDeviceId;
  String? get connectedName => _connectedName;
  R11mDeviceInfo? get deviceInfo => _deviceInfo;
  int get autoMonitorMinutes => _autoMonitorMinutes;
  String get syncthingFolder => _syncthingFolder;
  SyncthingImportSummary? get lastSyncthingSummary => _lastSyncthingSummary;
  String? get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  DateTime? get lastSyncAt => _lastSyncAt;
  AppSettings get settings => _settings;
  List<String> get localIps => _localIps;
  int get lanPort => _lanService?.boundPort ?? _settings.lanPort;
  bool get lanRunning => _lanService?.isRunning ?? false;
  List<DiscoveredLanPeer> get discoveredLanPeers => _discoveredLanPeers;
  bool get isDiscoveringLan => _isDiscoveringLan;
  bool get isLanSyncing => _isLanSyncing;
  String? get lanStatus => _lanStatus;
  DateTime? get lastAutoSyncAt => _lastAutoSyncAt;
  DateTime? get lastLanSyncAt => _lastLanSyncAt;
  bool? get pairedPeerOnline => _pairedPeerOnline;
  int? get currentBatteryPct =>
      _deviceInfo?.batteryPct ??
      (_batterySamples.isNotEmpty ? _batterySamples.last.batteryPct : null);
  R11mBatteryState get currentBatteryState =>
      _deviceInfo?.batteryState ??
      (_batterySamples.isNotEmpty
          ? R11mBatteryState.fromCode(_batterySamples.last.batteryState)
          : R11mBatteryState.unknown);
  BatteryEstimate get batteryEstimate => estimateRemainingBatteryTime(
    _batterySamples,
    livePct: _deviceInfo?.batteryPct,
    liveStateCode: _deviceInfo?.batteryState.code,
  );
  bool get isLiveStepBatteryBlocked {
    final pct = currentBatteryPct;
    final minPct = _settings.liveStepMinBatteryPct;
    return pct != null &&
        minPct > 0 &&
        pct <= minPct &&
        currentBatteryState != R11mBatteryState.charging &&
        currentBatteryState != R11mBatteryState.full;
  }
  bool get isLiveStepSyncActive =>
      _settings.foregroundStepSync && !isLiveStepBatteryBlocked;
  int? get latestHrBpm {
    final live = _latestLiveReading;
    if (live != null && !live.ended && live.hr != null && live.hr! > 25) {
      return calibrateHr(live.hr!);
    }
    for (var i = _hrSamples.length - 1; i >= 0; i--) {
      if (_hrSamples[i].bpm > 25) {
        return calibrateHr(_hrSamples[i].bpm);
      }
    }
    return null;
  }
  int? get latestSpo2Pct {
    final live = _latestLiveReading;
    if (live != null && !live.ended && live.spo2 != null && live.spo2! > 0) {
      return calibrateSpo2(live.spo2!);
    }
    for (var i = _spo2Samples.length - 1; i >= 0; i--) {
      if (_spo2Samples[i].spo2 > 0) {
        return calibrateSpo2(_spo2Samples[i].spo2);
      }
    }
    return null;
  }
  ({int sbp, int dbp})? get latestBp {
    final live = _latestLiveReading;
    if (live != null &&
        !live.ended &&
        live.sbp != null &&
        live.sbp! > 0 &&
        live.dbp != null &&
        live.dbp! > 0) {
      return (sbp: calibrateSbp(live.sbp!), dbp: calibrateDbp(live.dbp!));
    }
    for (var i = _spo2Samples.length - 1; i >= 0; i--) {
      final s = _spo2Samples[i];
      if (s.sbp != null && s.sbp! > 0 && s.dbp != null && s.dbp! > 0) {
        return (sbp: calibrateSbp(s.sbp!), dbp: calibrateDbp(s.dbp!));
      }
    }
    return null;
  }
  SleepScoreResult? get latestSleepScore {
    final latest = _evaluation.latestNight;
    if (latest == null) return null;
    return computeSleepScore(latest, sleepGoalHours: _settings.sleepGoalHours);
  }
  StressIndexResult? get currentStressIndex => computeStressIndex(
    latestHr: latestHrBpm,
    latestSbp: latestBp?.sbp,
    latestDbp: latestBp?.dbp,
    latestSpo2: latestSpo2Pct,
    evaluation: _evaluation,
  );
  DailyVibeSummary get dailyVibe {
    final todayKey = _sportDayKey;
    final stepsByDay = <String, int>{};
    for (final s in _sportIntervals) {
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS));
      if (k == todayKey) continue;
      stepsByDay[k] = (stepsByDay[k] ?? 0) + s.steps;
    }
    final prevSteps = stepsByDay.values.toList();
    final recentSteps = prevSteps.length > 14
        ? prevSteps.sublist(prevSteps.length - 14)
        : prevSteps;

    final nights = _evaluation.nights;
    final latestNight = _evaluation.latestNight;
    int? latestSleepMin;
    if (latestNight != null) {
      final s = latestNight.session;
      final dur = s.endS > s.startS ? s.endS - s.startS : s.totalDurationS;
      latestSleepMin = dur ~/ 60;
    }
    final prevSleepMins = <int>[];
    for (var i = 0; i < nights.length - 1; i++) {
      final s = nights[i].session;
      final dur = s.endS > s.startS ? s.endS - s.startS : s.totalDurationS;
      prevSleepMins.add(dur ~/ 60);
    }
    final recentSleep = prevSleepMins.length > 14
        ? prevSleepMins.sublist(prevSleepMins.length - 14)
        : prevSleepMins;

    return computeDailyVibe(
      todaySteps: todaySteps,
      previousDailySteps: recentSteps,
      latestSleepScore: latestSleepScore,
      latestSleepMinutes: latestSleepMin,
      previousSleepMinutes: recentSleep,
      stress: currentStressIndex,
      evaluation: _evaluation,
    );
  }
  Future<void> saveLiveMeasurement({
    int? hr,
    int? spo2,
    int? sbp,
    int? dbp,
  }) async {
    final ts = localDateTimeToRingSeconds(DateTime.now());
    final hrs = <R11mHrRecord>[
      if (hr != null && hr > 0) R11mHrRecord(timestampS: ts, type: 1, bpm: hr),
    ];
    final spo2s = <Spo2Sample>[
      if ((spo2 != null && spo2 > 0) || (sbp != null && sbp > 0))
        Spo2Sample(
          timestampS: ts,
          spo2: spo2 ?? 0,
          sbp: sbp,
          dbp: dbp,
        ),
    ];
    if (hrs.isEmpty && spo2s.isEmpty) return;
    await db.insertSyncBundle(hrSamples: hrs, spo2Samples: spo2s);
    await _reloadViewData();
    _statusMessage = 'Saved manual sensor measurement';
    notifyListeners();
  }
  List<BleDevice> get discoveredRings => List.unmodifiable(_discoveredRings);
  R11mLiveReading? get latestLiveReading => _latestLiveReading;
  List<R11mLiveReading> get liveHistory => List.unmodifiable(_liveHistory);
  LiveMeasureType? get activeLiveType => _activeLiveType;

  List<R11mSleepSession> get sleepSessions => _sleepSessions;
  List<R11mHrRecord> get hrSamples => _hrSamples;
  List<Spo2Sample> get spo2Samples => _spo2Samples;
  List<R11mSportRecord> get sportIntervals => _sportIntervals;
  List<BatterySample> get batterySamples => _batterySamples;
  int get syncLogsCount => _syncLogsCount;
  Map<String, Set<String>> get tagsByDay => _tagsByDay;
  BaselineEvaluation get evaluation => _evaluation;

  int calibrateHr(int rawBpm) => (rawBpm + _settings.hrOffsetBpm).clamp(30, 220);

  int calibrateSpo2(int rawSpo2) =>
      (rawSpo2 + _settings.spo2OffsetPct).clamp(60, 100);

  int calibrateSbp(int rawSbp) => (rawSbp + _settings.sbpOffset).clamp(60, 240);

  int calibrateDbp(int rawDbp) => (rawDbp + _settings.dbpOffset).clamp(35, 160);

  String get activeDayKey {
    final latest = _evaluation.latestNight;
    if (latest != null) return latest.dayKey;
    return dayKeyFromLocalDate(DateTime.now());
  }

  String get _sportDayKey {
    final todayKey = dayKeyFromLocalDate(DateTime.now());
    if (_liveDailySteps != null && _liveDailyStepsDayKey == todayKey) {
      return todayKey;
    }
    for (final s in _sportIntervals) {
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS));
      if (k == todayKey) return todayKey;
    }
    return activeDayKey;
  }

  double intervalDistanceM(R11mSportRecord s) {
    if (_settings.strideCm != 74) {
      return s.steps * _settings.strideCm / 100.0;
    }
    if (s.distanceM > 0) return s.distanceM.toDouble();
    return s.steps * 0.74;
  }

  /// Average walking speed in km/h for [s] when duration is valid, else null.
  double? intervalSpeedKmh(R11mSportRecord s) {
    final durS = s.endS - s.startS;
    if (durS <= 0 || s.steps <= 0) return null;
    final distM = intervalDistanceM(s);
    if (distM <= 0) return null;
    return (distM / durS) * 3.6;
  }

  /// Speed- and weight-adjusted net active calories for a sport interval.
  double intervalCaloriesKcal(R11mSportRecord s) {
    if (s.steps <= 0) return s.calories.toDouble();
    final durS = s.endS - s.startS;
    if (durS <= 0) return s.calories.toDouble();
    final distM = intervalDistanceM(s);
    final speedKmh = (distM / durS) * 3.6;
    final weight = _settings.weightKg.toDouble();
    if (speedKmh >= 2.0) {
      final double met;
      if (speedKmh < 3.2) {
        met = 2.8;
      } else if (speedKmh < 4.5) {
        met = 3.5;
      } else if (speedKmh < 5.6) {
        met = 4.3;
      } else if (speedKmh < 6.8) {
        met = 5.5;
      } else {
        met = 8.0;
      }
      final netMet = met - 1.0;
      return netMet * weight * (durS / 3600.0);
    }
    // Sparse steps spread across a longer bucket: estimate active walking minutes (~100 spm).
    final activeHours = (s.steps / 100.0) / 60.0;
    return 2.2 * weight * activeHours;
  }

  List<R11mSportRecord> get todaySportIntervals {
    final targetKey = _sportDayKey;
    return [
      for (final s in _sportIntervals)
        if (dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS)) ==
            targetKey)
          s,
    ];
  }

  int _syncedStepsForDay(String dayKey) {
    var synced = 0;
    for (final s in _sportIntervals) {
      if (dayKeyFromLocalDate(ringSecondsToLocalDateTime(s.startS)) == dayKey) {
        synced += s.steps;
      }
    }
    return synced;
  }

  /// Additional steps recorded via live `fea1` stream beyond synced intervals for [_sportDayKey].
  int get liveExtraStepsToday {
    final targetKey = _sportDayKey;
    final synced = _syncedStepsForDay(targetKey);
    final live = _liveDailyStepsDayKey == targetKey ? _liveDailySteps : null;
    if (live == null) return 0;
    if (live.steps >= synced) return live.steps - synced;
    final anchor = _fea1AnchorSteps;
    if (anchor == null) return 0;
    return live.steps >= anchor ? (live.steps - anchor) : live.steps;
  }

  int get todaySteps {
    final synced = _syncedStepsForDay(_sportDayKey);
    return synced + liveExtraStepsToday;
  }

  int get todayDistanceM {
    var syncedDist = 0.0;
    for (final s in todaySportIntervals) {
      syncedDist += intervalDistanceM(s);
    }
    final live = _liveDailyStepsDayKey == _sportDayKey ? _liveDailySteps : null;
    final extraSteps = liveExtraStepsToday;
    if (extraSteps > 0 && live != null) {
      final syncedSteps = _syncedStepsForDay(_sportDayKey);
      if (syncedSteps == 0 &&
          _settings.strideCm == 74 &&
          live.distanceM != null &&
          live.distanceM! > syncedDist) {
        return live.distanceM!;
      }
      return (syncedDist + extraSteps * _settings.strideCm / 100.0).round();
    }
    return syncedDist.round();
  }

  int get todayCalories {
    var syncedKcal = 0.0;
    for (final s in todaySportIntervals) {
      syncedKcal += intervalCaloriesKcal(s);
    }
    final live = _liveDailyStepsDayKey == _sportDayKey ? _liveDailySteps : null;
    final extraSteps = liveExtraStepsToday;
    if (extraSteps > 0 && live != null) {
      final syncedSteps = _syncedStepsForDay(_sportDayKey);
      final spd = _liveWalkingSpeedKmh ?? todayAvgSpeedKmh ?? 4.0;
      final extraDistM = extraSteps * _settings.strideCm / 100.0;
      final extraDurS = spd > 0.5
          ? (extraDistM / (spd / 3.6)).round().clamp(1, 7200)
          : (extraSteps / 1.65).round().clamp(1, 7200);
      final extraKcal = intervalCaloriesKcal(
        R11mSportRecord(
          startS: 0,
          endS: extraDurS,
          steps: extraSteps,
          distanceM: extraDistM.round(),
          calories: live.calories ?? 0,
        ),
      );
      final computed = (syncedKcal + extraKcal).round();
      if (syncedSteps == 0 && live.calories != null && live.calories! > computed) {
        return live.calories!;
      }
      return computed;
    }
    return syncedKcal.round();
  }

  /// Step-weighted average walking speed (km/h) across active intervals on [_sportDayKey].
  double? get todayAvgSpeedKmh {
    var weightedSum = 0.0;
    var stepWeight = 0;
    for (final s in todaySportIntervals) {
      if (s.steps < 20) continue;
      final spd = intervalSpeedKmh(s);
      if (spd != null && spd >= 0.8 && spd <= 18.0) {
        weightedSum += spd * s.steps;
        stepWeight += s.steps;
      }
    }
    if (stepWeight > 0) return weightedSum / stepWeight;

    // Fallback for 30-min sport windows where brief walks dilute dist/dur < 0.8 km/h.
    for (final s in todaySportIntervals) {
      if (s.steps <= 0) continue;
      final spd = intervalSpeedKmh(s);
      if (spd != null && spd > 0.05 && spd <= 18.0) {
        weightedSum += spd * s.steps;
        stepWeight += s.steps;
      }
    }
    if (stepWeight == 0) return null;
    return weightedSum / stepWeight;
  }

  double? get todayPeakSpeedKmh {
    double? peak;
    for (final s in todaySportIntervals) {
      if (s.steps < 40) continue;
      final spd = intervalSpeedKmh(s);
      if (spd != null && spd >= 0.8 && spd <= 18.0) {
        if (peak == null || spd > peak) peak = spd;
      }
    }
    return peak;
  }

  double get latestSleepHours {
    final session = _evaluation.latestNight?.session;
    if (session == null) return 0;
    final durS = session.endS > session.startS
        ? session.endS - session.startS
        : session.totalDurationS;
    return durS / 3600.0;
  }

  Future<void> init({
    bool enableSyncthingOnLaunch = true,
    bool enableAutoConnect = true,
    bool enableBackgroundSyncTimer = true,
    bool enableLanSync = true,
    String? initialSyncFolder,
  }) async {
    _backgroundTimerAllowed = enableBackgroundSyncTimer;
    _lanSyncAllowed = enableLanSync;

    _connSub = _client.connectionStateStream.listen((connected) {
      if (!connected) {
        final wasMeasuring = _activeLiveType != null;
        _activeLiveType = null;
        _latestLiveReading = null;
        _statusMessage = 'Ring disconnected';
        if (wasMeasuring && _errorMessage == null) {
          _errorMessage = 'Ring disconnected during live measurement.';
        }
      }
      notifyListeners();
    });

    _liveSub = _client.liveReadingsStream.listen((reading) {
      _latestLiveReading = reading;
      if (!reading.ended) {
        _liveHistory.add(reading);
        if (_liveHistory.length > 40) {
          _liveHistory.removeAt(0);
        }
        unawaited(_persistLiveReading(reading));
      } else {
        _activeLiveType = null;
      }
      notifyListeners();
    });

    _liveStepsSub = _client.liveStepsStream.listen((ls) {
      final now = DateTime.now();
      final k = dayKeyFromLocalDate(ringSecondsToLocalDateTime(ls.timestampS));
      final prev = _liveDailySteps;
      final totalDistM = (_settings.strideCm == 74 && ls.distanceM != null)
          ? ls.distanceM!.toDouble()
          : ls.steps * _settings.strideCm / 100.0;

      if (_liveDailyStepsDayKey != k ||
          _fea1AnchorSteps == null ||
          ls.steps < _fea1AnchorSteps!) {
        final synced = _syncedStepsForDay(k);
        _fea1AnchorSteps =
            (synced > 0 && ls.steps < synced) ? ls.steps : (ls.steps >= synced ? synced : 0);
        _speedStart = (at: now, steps: ls.steps, distM: totalDistM);
        _lastStepIncreaseAt = now;
        _liveWalkingSpeedKmh = null;
      } else if (prev != null && ls.steps > prev.steps) {
        _liveBurstSteps = ls.steps - prev.steps;
        _lastStepIncreaseAt = now;
        final start = _speedStart ?? (at: now, steps: prev.steps, distM: totalDistM);
        final dSteps = ls.steps - start.steps;
        final dtSec = now.difference(start.at).inMilliseconds / 1000.0;

        if (dSteps >= 4) {
          if (dtSec >= 0.5 && dtSec <= 20.0 && dSteps <= 25) {
            final rawDist = totalDistM - start.distM;
            final dDist = rawDist > 0
                ? rawDist
                : (dSteps * _settings.strideCm / 100.0);
            final rawSpd = ((dDist / dtSec) * 3.6).clamp(1.0, 14.0);
            _liveWalkingSpeedKmh = _liveWalkingSpeedKmh == null
                ? rawSpd
                : (_liveWalkingSpeedKmh! * 0.4) + (rawSpd * 0.6);
          }
          _speedStart = (at: now, steps: ls.steps, distM: totalDistM);
        }
      } else {
        // Keep _speedStart fresh while standing still so next walk starts at dt ~ 1s.
        if (_speedStart == null || ls.steps == _speedStart!.steps) {
          _speedStart = (at: now, steps: ls.steps, distM: totalDistM);
        }
        if (_lastStepIncreaseAt != null &&
            now.difference(_lastStepIncreaseAt!).inSeconds >= 12 &&
            _liveWalkingSpeedKmh != null) {
          _liveWalkingSpeedKmh = null;
        }
      }

      _liveDailySteps = ls;
      _liveDailyStepsDayKey = k;
      _lastForegroundStepSyncAt = now;
      if (_demoMode && !_demoPinnedByUser) {
        unawaited(_exitDemoOnLiveRing().then((_) => notifyListeners()));
        return;
      }
      final computedTotalSteps =
          k == _sportDayKey ? todaySteps : ls.steps;
      debugPrint(
        '[R11M] state liveSteps=${ls.steps} anchor=$_fea1AnchorSteps extra=$liveExtraStepsToday todaySteps=$todaySteps speed=${_liveWalkingSpeedKmh?.toStringAsFixed(1)} demo=$_demoMode',
      );
      if (prev?.steps != ls.steps) {
        unawaited(
          db.setPref(
            _prefLiveDailySteps,
            jsonEncode({
              'day_key': k,
              'steps': computedTotalSteps,
              'distance_m': todayDistanceM,
              'calories': todayCalories,
              'timestamp_s': ls.timestampS,
            }),
          ),
        );
        unawaited(AndroidWidgetBridge.updateFromState(this));
        unawaited(DesktopWidgetBridge.updateFromState(this));
      }
      notifyListeners();
    });

    final savedSettingsJson = await db.getPref(_prefSettings);
    _settings = AppSettings.fromJsonString(savedSettingsJson);
    if (_settings.lanPairPin == null || _settings.lanServerToken == null) {
      _settings = _settings.copyWith(
        lanPairPin: _settings.lanPairPin ?? LanSyncService.generatePin(),
        lanServerToken:
            _settings.lanServerToken ?? LanSyncService.generateToken(),
      );
      await db.setPref(_prefSettings, _settings.encode());
    }

    final savedFolder = await db.getPref(_prefSyncFolder);
    _syncthingFolder = initialSyncFolder ??
        savedFolder ??
        await SyncthingIo.defaultSyncFolderPath();

    final savedInterval = await db.getPref(_prefAutoInterval);
    if (savedInterval != null) {
      _autoMonitorMinutes = int.tryParse(savedInterval) ?? 15;
    }

    if (enableSyncthingOnLaunch) {
      try {
        _lastSyncthingSummary = await SyncthingIo.importUnseenFiles(
          syncDir: Directory(_syncthingFolder),
          db: db,
        );
      } catch (_) {}
    }

    final savedDemo = await db.getPref(_prefDemoMode);
    if (savedDemo != null) {
      _demoMode = savedDemo == 'true';
      _demoPinnedByUser = _demoMode;
    } else {
      final realSessions = await db.getSleepSessions(limit: 1);
      final realSports = await db.getSportIntervalsInRange(0, 0x7FFFFFFF);
      _demoMode = realSessions.isEmpty && realSports.isEmpty;
      _demoPinnedByUser = false;
    }

    _demoTagsOverlay
      ..clear()
      ..addAll({
        for (final e in _mockDataset.tagsByDay.entries)
          e.key: Set<String>.from(e.value),
      });

    await _reloadViewData();
    _initialized = true;
    notifyListeners();

    if (_backgroundTimerAllowed) {
      _restartBackgroundSyncTimer();
      _restartForegroundStepTimer();
    }

    if (_lanSyncAllowed) {
      await _restartLanService();
      if (_settings.hasPairedPeer) {
        unawaited(syncWithLanPeer(silent: true));
      }
    }

    if (enableAutoConnect &&
        _settings.autoConnect &&
        _settings.savedDeviceId != null) {
      unawaited(attemptAutoConnect());
    }

    if (enableBackgroundSyncTimer || enableLanSync) {
      unawaited(_syncOsBackgroundSchedule());
    }
  }

  Future<void> _syncOsBackgroundSchedule() async {
    final interval = math.min(
      _settings.backgroundSyncEnabled ? _settings.backgroundSyncMinutes : 60,
      _settings.lanAutoSyncEnabled && _settings.hasPairedPeer
          ? _settings.lanAutoSyncMinutes
          : 60,
    );
    await BackgroundSyncBridge.configure(
      enabled: _settings.closedAppBackgroundSync &&
          (_settings.backgroundSyncEnabled ||
              (_settings.lanAutoSyncEnabled && _settings.hasPairedPeer)),
      intervalMinutes: interval,
    );
  }

  /// Headless one-shot sync used by Android JobService and Linux systemd timer
  /// when the UI app is closed.
  Future<void> runOneShotBackgroundSync() async {
    if (_demoMode || !_settings.closedAppBackgroundSync) return;
    if (_settings.backgroundSyncEnabled &&
        _settings.savedDeviceId != null &&
        !_client.isConnected) {
      var connectedHere = false;
      try {
        await attemptAutoConnect().timeout(const Duration(seconds: 22));
        connectedHere = _client.isConnected;
      } catch (_) {}
      if (connectedHere) {
        try {
          await syncRingNow(isBackground: true)
              .timeout(const Duration(seconds: 25));
        } catch (_) {}
        try {
          await disconnectRing();
        } catch (_) {}
      }
    }
    if (_settings.lanSyncEnabled &&
        _settings.lanAutoSyncEnabled &&
        _settings.hasPairedPeer) {
      await syncWithLanPeer(silent: true);
    }
  }

  Future<void> _restartLanService() async {
    await _lanService?.stop();
    _lanService = null;
    if (!_lanSyncAllowed || !_settings.lanSyncEnabled) {
      notifyListeners();
      return;
    }

    _localIps = await LanSyncService.localIpv4Addresses();
    final pin = _settings.lanPairPin ?? LanSyncService.generatePin();
    final token = _settings.lanServerToken ?? LanSyncService.generateToken();
    if (pin != _settings.lanPairPin || token != _settings.lanServerToken) {
      _settings = _settings.copyWith(lanPairPin: pin, lanServerToken: token);
      await db.setPref(_prefSettings, _settings.encode());
    }

    final service = LanSyncService(
      db: db,
      deviceName: LanSyncService.defaultDeviceName(),
      pairPin: pin,
      authToken: token,
      onDataReceived: () async {
        await _reloadViewData();
        _lastLanSyncAt = DateTime.now();
        _pairedPeerOnline = true;
        _lanStatus = 'Received update from peer';
        notifyListeners();
      },
      onPeerPaired: (peer) async {
        await updateSettings(
          _settings.copyWith(
            pairedPeerUrl: peer.peerUrl,
            pairedPeerName: peer.peerName,
            pairedPeerToken: peer.authToken,
          ),
        );
        _lanStatus = 'Paired with ${peer.peerName}';
        notifyListeners();
      },
    );
    try {
      await service.start(port: _settings.lanPort);
      _lanService = service;
      _restartLanAutoSyncTimer();
    } catch (e) {
      final lower = e.toString().toLowerCase();
      _lanStatus = lower.contains('address already in use')
          ? 'Listening (background service)'
          : 'LAN listener error: $e';
    }
    notifyListeners();
  }

  Future<void> regenerateLanPin() async {
    await updateSettings(
      _settings.copyWith(lanPairPin: LanSyncService.generatePin()),
    );
    if (_lanSyncAllowed) {
      await _restartLanService();
    }
  }

  Future<void> discoverLanPeers() async {
    if (_isDiscoveringLan) return;
    _isDiscoveringLan = true;
    _lanStatus = 'Scanning local Wi-Fi for R11M peers...';
    notifyListeners();
    try {
      _discoveredLanPeers = await LanSyncService.discoverPeers();
      _lanStatus = _discoveredLanPeers.isEmpty
          ? 'No peers found via broadcast; enter IP & PIN manually.'
          : 'Found ${_discoveredLanPeers.length} peer(s) on Wi-Fi';
    } finally {
      _isDiscoveringLan = false;
      notifyListeners();
    }
  }

  Future<String> prepareLanAddressAndCode() async {
    if (!_settings.lanSyncEnabled) {
      await updateSettings(_settings.copyWith(lanSyncEnabled: true));
    }
    if (_lanSyncAllowed && !lanRunning) {
      await _restartLanService();
    } else {
      _localIps = await LanSyncService.localIpv4Addresses();
    }
    final pin = _settings.lanPairPin ?? LanSyncService.generatePin();
    if (pin != _settings.lanPairPin) {
      await updateSettings(_settings.copyWith(lanPairPin: pin));
    }
    final host = _localIps.isNotEmpty ? _localIps.first : '127.0.0.1';
    final addr = '$host:$lanPort';
    _lanStatus = 'Ready at $addr • Code $pin';
    notifyListeners();
    return '$addr | $pin';
  }

  Future<void> pairWithLanPeer(String hostOrUrl, String pin) async {
    _errorMessage = null;
    _lanStatus = 'Connecting to $hostOrUrl...';
    notifyListeners();
    try {
      final myHost = _localIps.isNotEmpty ? _localIps.first : null;
      final result = await LanSyncService.pairWithPeer(
        hostOrUrl: hostOrUrl,
        pin: pin,
        initiatorName: LanSyncService.defaultDeviceName(),
        initiatorUrl: myHost != null ? 'http://$myHost:$lanPort' : null,
        initiatorToken: _settings.lanServerToken,
      );
      await updateSettings(
        _settings.copyWith(
          pairedPeerUrl: result.peerUrl,
          pairedPeerName: result.peerName,
          pairedPeerToken: result.authToken,
        ),
      );
      _lanStatus = 'Connected to ${result.peerName}';
      _restartLanAutoSyncTimer();
      await syncWithLanPeer();
    } catch (e) {
      final msg = _formatSyncError(e, prefix: 'LAN connection failed');
      _lanStatus = msg;
      _setError(msg);
    }
    notifyListeners();
  }

  Future<void> unpairLanPeer() async {
    await updateSettings(_settings.copyWith(clearPairedPeer: true));
    _lanAutoSyncTimer?.cancel();
    _lanStatus = 'Peer unpaired';
    notifyListeners();
  }

  Future<void> syncWithLanPeer({bool silent = false}) async {
    if (!_settings.hasPairedPeer || _isLanSyncing) return;
    _isLanSyncing = true;
    if (!silent) {
      _lanStatus = 'Syncing with ${_settings.pairedPeerName ?? 'peer'}...';
      _setError(null);
      notifyListeners();
    }
    try {
      if (!_demoMode && todaySteps > 0) {
        await db.setPref(
          _prefLiveDailySteps,
          jsonEncode({
            'day_key': _sportDayKey,
            'steps': todaySteps,
            'distance_m': todayDistanceM,
            'calories': todayCalories,
            'timestamp_s': localDateTimeToRingSeconds(DateTime.now()),
          }),
        );
      }
      LanSyncResult res;
      try {
        res = await LanSyncService.syncBidirectional(
          db: db,
          peerUrl: _settings.pairedPeerUrl!,
          peerToken: _settings.pairedPeerToken!,
          peerName: _settings.pairedPeerName ?? 'Peer',
        );
      } catch (firstErr) {
        final lower = firstErr.toString().toLowerCase();
        if (lower.contains('unauthorized') || lower.contains('401')) {
          rethrow;
        }
        // DHCP may have changed the peer's IP: re-discover via UDP and retry.
        final peers = await LanSyncService.discoverPeers(
          timeout: const Duration(seconds: 2),
        );
        final targetName = (_settings.pairedPeerName ?? '').toLowerCase();
        DiscoveredLanPeer? match;
        for (final p in peers) {
          if (targetName.isNotEmpty && p.name.toLowerCase() == targetName) {
            match = p;
            break;
          }
        }
        match ??= peers.length == 1 ? peers.first : null;
        if (match == null || match.url == _settings.pairedPeerUrl) {
          rethrow;
        }
        _settings = _settings.copyWith(pairedPeerUrl: match.url);
        await db.setPref(_prefSettings, _settings.encode());
        res = await LanSyncService.syncBidirectional(
          db: db,
          peerUrl: match.url,
          peerToken: _settings.pairedPeerToken!,
          peerName: match.name,
        );
      }
      await _reloadViewData();
      _lastSyncAt = DateTime.now();
      _lastLanSyncAt = _lastSyncAt;
      _pairedPeerOnline = true;
      _lanStatus =
          'Synced with ${res.peerName} (↓${res.pulledRecords} / ↑${res.pushedRecords})';
    } catch (e) {
      _pairedPeerOnline = false;
      if (!silent) {
        final msg = _formatSyncError(e, prefix: 'Peer sync failed');
        _lanStatus = msg;
        _setError(msg);
      }
    } finally {
      _isLanSyncing = false;
      notifyListeners();
    }
  }

  void _setError(
    String? message, {
    Duration autoClearAfter = const Duration(seconds: 5),
  }) {
    _errorClearTimer?.cancel();
    _errorMessage = message;
    if (message != null) {
      _errorClearTimer = Timer(autoClearAfter, () {
        if (_errorMessage == message) {
          _errorMessage = null;
          notifyListeners();
        }
      });
    }
  }

  String _formatSyncError(Object e, {String prefix = 'Sync failed'}) {
    final raw = e.toString();
    final lower = raw.toLowerCase();
    if (lower.contains('timed out') || lower.contains('timeoutexception')) {
      return '$prefix: Device did not respond in time.';
    }
    if (lower.contains('connection refused') ||
        lower.contains('no route to host') ||
        lower.contains('network is unreachable') ||
        lower.contains('socketexception') ||
        lower.contains('failed host lookup')) {
      return '$prefix: Peer is offline or not on the same Wi-Fi.';
    }
    if (lower.contains('unauthorized') || lower.contains('401')) {
      return '$prefix: Pairing mismatch — please re-pair devices.';
    }
    if (lower.contains('bluetooth') ||
        lower.contains('gatt') ||
        lower.contains('ble')) {
      return '$prefix: Ring Bluetooth connection interrupted.';
    }
    final cleaned = raw
        .replaceFirst(RegExp(r'^(Bad state|Exception|StateError):\s*'), '')
        .split('\n')
        .first
        .trim();
    return cleaned.isEmpty ? prefix : '$prefix: $cleaned';
  }

  void _restartLanAutoSyncTimer() {
    _lanAutoSyncTimer?.cancel();
    if (!_lanSyncAllowed ||
        !_settings.lanSyncEnabled ||
        !_settings.lanAutoSyncEnabled ||
        !_settings.hasPairedPeer) {
      return;
    }
    final mins = _settings.lanAutoSyncMinutes.clamp(5, 120);
    _lanAutoSyncTimer = Timer.periodic(Duration(minutes: mins), (_) {
      if (!_demoMode && !_isLanSyncing) {
        unawaited(syncWithLanPeer(silent: true));
      }
    });
  }

  void _restartBackgroundSyncTimer() {
    _backgroundSyncTimer?.cancel();
    _backgroundSyncTimer = null;
    if (!_backgroundTimerAllowed || !_settings.backgroundSyncEnabled) {
      return;
    }
    final mins = _settings.backgroundSyncMinutes.clamp(5, 240);
    _backgroundSyncTimer = Timer.periodic(
      Duration(minutes: mins),
      (_) => unawaited(_runBackgroundSyncCycle()),
    );
  }

  void setAppForeground(bool foreground) {
    if (_isAppForeground == foreground) return;
    _isAppForeground = foreground;
    if (_backgroundTimerAllowed) {
      _restartForegroundStepTimer();
    }
    if (foreground && isLiveStepSyncActive && _client.isConnected) {
      if (_client.hasWechatStepStream) {
        unawaited(_startWechatStepStream());
      } else if (!_isSyncing) {
        unawaited(_pollForegroundSteps());
      }
    } else if (!foreground || !isLiveStepSyncActive) {
      if (_client.isLiveStepsSubscribed) {
        unawaited(_client.stopLiveSteps());
      }
      unawaited(_client.setLowPowerMode());
    }
  }

  Future<void> _startWechatStepStream() async {
    if (!isLiveStepSyncActive) return;
    try {
      await _client.startLiveSteps();
      _restartForegroundStepTimer();
    } catch (_) {}
  }

  void _restartForegroundStepTimer() {
    _foregroundStepTimer?.cancel();
    _foregroundStepTimer = null;
    if (!_backgroundTimerAllowed ||
        !_isAppForeground ||
        !isLiveStepSyncActive) {
      return;
    }
    // Poll 05:02/05:09 every 30s even when fea1/06:00 are streaming, because
    // the ring's live counters (fea1, 06:00, 02:0c) may not update in real-time
    // on R11M firmware 2.18 — 05:11 sport records are the authoritative source.
    _foregroundStepTimer = Timer.periodic(
      const Duration(seconds: 120),
      (_) => _pollForegroundSteps(),
    );
  }

  Future<void> _pollForegroundSteps() async {
    if (!_initialized ||
        !_isAppForeground ||
        !isLiveStepSyncActive ||
        !_client.isConnected ||
        _isSyncing ||
        _isPollingSteps ||
        _activeLiveType != null) {
      return;
    }

    _isPollingSteps = true;
    try {
      final result = await _client.syncStepsForeground();
      await _purgeLegacyHistoryAllSport(result);
      final sports = result.combinedSportRecords;
      final hrs = result.combinedHrRecords;
      final spo2s = result.spo2Samples;
      await db.insertSyncBundle(
        hrSamples: hrs,
        spo2Samples: spo2s,
        sportIntervals: sports,
      );
      _lastForegroundStepSyncAt = DateTime.now();
      if (!_demoMode) {
        await _reloadViewData();
      }
      if (sports.isNotEmpty) {
        final hh = _lastForegroundStepSyncAt!.hour.toString().padLeft(2, '0');
        final mm =
            _lastForegroundStepSyncAt!.minute.toString().padLeft(2, '0');
        final ss =
            _lastForegroundStepSyncAt!.second.toString().padLeft(2, '0');
        _statusMessage = 'Live steps updated ($hh:$mm:$ss)';
      }
      // Re-anchor fea1 after syncing so liveExtraStepsToday is computed
      // against the freshly-synced sport intervals, not stale data.
      if (_liveDailySteps != null &&
          _liveDailyStepsDayKey == dayKeyFromLocalDate(DateTime.now())) {
        _fea1AnchorSteps = _liveDailySteps!.steps;
      }
      notifyListeners();
    } catch (_) {
      // Quietly skip transient polling errors; explicit sync shows full banner.
    } finally {
      _isPollingSteps = false;
    }
  }

  Future<void> _runBackgroundSyncCycle() async {
    if (!_initialized) return;
    if (!_client.isConnected &&
        _settings.autoConnect &&
        _settings.savedDeviceId != null) {
      await attemptAutoConnect();
    }
    if (_client.isConnected && !_isSyncing) {
      await syncRingNow(isBackground: true);
    } else {
      await refreshSyncthing(silent: true);
    }
    if (_settings.hasPairedPeer) {
      await syncWithLanPeer(silent: true);
    }
  }

  Future<void> attemptAutoConnect() async {
    final savedId = _settings.savedDeviceId;
    if (savedId == null || _client.isConnected || _isAutoConnecting) return;

    _isAutoConnecting = true;
    _statusMessage =
        'Auto-connecting to ${_settings.savedDeviceName ?? savedId}...';
    notifyListeners();

    try {
      await _client.connect(savedId);
      _connectedName = _settings.savedDeviceName ?? 'R11M';
      _deviceInfo = await _client.getDeviceInfo();
      await _recordBatterySample(_deviceInfo!, source: 'auto_connect');
      await _exitDemoOnLiveRing();
      try {
        await _client.syncTime();
      } catch (_) {}
      if (_isAppForeground && isLiveStepSyncActive) {
        unawaited(_startWechatStepStream());
      }
      _statusMessage =
          'Auto-connected (${_deviceInfo!.batteryPct}% • fw ${_deviceInfo!.firmwareVersion})';
      if (_settings.backgroundSyncEnabled && !_isSyncing) {
        unawaited(syncRingNow(isBackground: true));
      }
    } catch (_) {
      // Fallback: short scan (needed on Linux BlueZ when device isn't cached).
      try {
        BleDevice? found;
        await for (final dev in _client.scanForR11m(
          timeout: const Duration(seconds: 7),
          filterR11mOnly: false,
        )) {
          if (dev.deviceId.toLowerCase() == savedId.toLowerCase()) {
            found = dev;
            break;
          }
        }
        if (found != null) {
          await _client.connect(found.deviceId);
          _connectedName =
              found.name?.isNotEmpty == true ? found.name : _settings.savedDeviceName ?? 'R11M';
          _deviceInfo = await _client.getDeviceInfo();
          await _recordBatterySample(_deviceInfo!, source: 'auto_connect');
          await _exitDemoOnLiveRing();
          try {
            await _client.syncTime();
          } catch (_) {}
          if (_isAppForeground && isLiveStepSyncActive) {
            unawaited(_startWechatStepStream());
          }
          _statusMessage =
              'Auto-connected (${_deviceInfo!.batteryPct}% • fw ${_deviceInfo!.firmwareVersion})';
          if (_settings.backgroundSyncEnabled && !_isSyncing) {
            unawaited(syncRingNow(isBackground: true));
          }
        } else {
          _statusMessage = 'Remembered ring ${_settings.savedDeviceName ?? savedId} out of range';
        }
      } catch (_) {
        _statusMessage = 'Auto-connect waiting for ring';
      }
    } finally {
      _isAutoConnecting = false;
      notifyListeners();
    }
  }

  Future<void> updateSettings(AppSettings next) async {
    final timerChanged =
        next.backgroundSyncEnabled != _settings.backgroundSyncEnabled ||
            next.backgroundSyncMinutes != _settings.backgroundSyncMinutes;
    final fgStepChanged =
        next.foregroundStepSync != _settings.foregroundStepSync ||
        next.liveStepMinBatteryPct != _settings.liveStepMinBatteryPct;
    final lanChanged = next.lanSyncEnabled != _settings.lanSyncEnabled ||
        next.lanPort != _settings.lanPort;
    final lanAutoChanged =
        next.lanAutoSyncEnabled != _settings.lanAutoSyncEnabled ||
            next.lanAutoSyncMinutes != _settings.lanAutoSyncMinutes ||
            next.pairedPeerUrl != _settings.pairedPeerUrl ||
            lanChanged;
    final evalChanged = next.hrOffsetBpm != _settings.hrOffsetBpm ||
        next.spo2OffsetPct != _settings.spo2OffsetPct ||
        next.strainZThreshold != _settings.strainZThreshold;
    final effectiveNext = next.sharedDiffersFrom(_settings) &&
            next.updatedAtMs == _settings.updatedAtMs
        ? next.copyWith(
            updatedAtMs: DateTime.now().millisecondsSinceEpoch,
          )
        : next;

    _settings = effectiveNext;
    await db.setPref(_prefSettings, effectiveNext.encode());

    if (timerChanged && _backgroundTimerAllowed) {
      _restartBackgroundSyncTimer();
    }
    if (fgStepChanged) {
      if (_backgroundTimerAllowed) {
        _restartForegroundStepTimer();
      }
      if (isLiveStepSyncActive && _isAppForeground && _client.isConnected) {
        unawaited(_startWechatStepStream());
      } else if (!isLiveStepSyncActive && _client.isLiveStepsSubscribed) {
        unawaited(_client.stopLiveSteps());
      }
    }
    if (lanChanged && _lanSyncAllowed) {
      await _restartLanService();
    }
    if (lanAutoChanged && _lanSyncAllowed) {
      _restartLanAutoSyncTimer();
    }
    if ((timerChanged ||
            lanAutoChanged ||
            next.closedAppBackgroundSync != _settings.closedAppBackgroundSync) &&
        (_backgroundTimerAllowed || _lanSyncAllowed)) {
      unawaited(_syncOsBackgroundSchedule());
    }
    if (evalChanged) {
      await _reloadViewData();
    }
    notifyListeners();
  }

  Future<void> forgetSavedRing() async {
    await disconnectRing();
    await updateSettings(_settings.copyWith(clearSavedDevice: true));
    _statusMessage = 'Remembered ring cleared';
    notifyListeners();
  }

  Future<void> _exitDemoOnLiveRing() async {
    if (_demoMode) {
      _demoMode = false;
      _demoPinnedByUser = false;
      await db.setPref(_prefDemoMode, 'false');
      await _reloadViewData();
    }
  }

  Future<void> setDemoMode(bool enabled) async {
    _demoMode = enabled;
    _demoPinnedByUser = enabled;
    await db.setPref(_prefDemoMode, enabled ? 'true' : 'false');
    await _reloadViewData();
    notifyListeners();
  }

  Future<void> _reloadViewData() async {
    if (_demoMode) {
      _sleepSessions = _mockDataset.sleepSessions;
      _hrSamples = _mockDataset.hrSamples;
      _spo2Samples = _mockDataset.spo2Samples;
      _sportIntervals = _mockDataset.sportIntervals;
      _batterySamples = _mockDataset.batterySamples;
      _syncLogsCount = 12;
      _tagsByDay = {
        for (final e in _demoTagsOverlay.entries) e.key: Set<String>.from(e.value),
      };
    } else {
      final savedSettings = await db.getPref(_prefSettings);
      if (savedSettings != null && savedSettings.isNotEmpty) {
        _settings = AppSettings.fromJsonString(savedSettings);
      }
      final rawLiveSteps = await db.getPref(_prefLiveDailySteps);
      if (rawLiveSteps != null && rawLiveSteps.isNotEmpty) {
        try {
          final m = jsonDecode(rawLiveSteps);
          if (m is Map<String, dynamic>) {
            final dk = m['day_key'] as String? ?? '';
            final steps = (m['steps'] as num?)?.toInt() ?? 0;
            final todayK = dayKeyFromLocalDate(DateTime.now());
            if (dk == todayK && steps > (_liveDailySteps?.steps ?? 0)) {
              _liveDailyStepsDayKey = dk;
              _liveDailySteps = R11mLiveSteps(
                steps: steps,
                distanceM: (m['distance_m'] as num?)?.toInt(),
                calories: (m['calories'] as num?)?.toInt(),
                timestampS: (m['timestamp_s'] as num?)?.toInt() ??
                    localDateTimeToRingSeconds(DateTime.now()),
              );
            }
          }
        } catch (_) {}
      }
      _sleepSessions = await db.getSleepSessions(limit: 60);
      final now = DateTime.now();
      final minS = localDateTimeToRingSeconds(
        now.subtract(const Duration(days: 60)),
      );
      final maxS = localDateTimeToRingSeconds(now.add(const Duration(days: 2)));
      _hrSamples = await db.getHrSamplesInRange(minS, maxS);
      _spo2Samples = await db.getSpo2SamplesInRange(minS, maxS);
      _sportIntervals = await db.getSportIntervalsInRange(minS, maxS);
      _batterySamples = await db.getBatterySamples(limit: 500);
      final logs = await db.getSyncLogs(limit: 200);
      _syncLogsCount = logs.length;
      final detectedBatteryOut = BaselineAnalytics.detectBatteryOutDays(
        batterySamples: _batterySamples,
        sessions: _sleepSessions,
        hrSamples: _hrSamples,
      );
      if (detectedBatteryOut.isNotEmpty) {
        final allTagRecords = await db.getAllTagRecords();
        final recordedBatteryDays = <String>{
          for (final r in allTagRecords)
            if (r.tag == 'Battery Out') r.dayKey,
        };
        for (final dk in detectedBatteryOut) {
          if (!recordedBatteryDays.contains(dk)) {
            await db.setDailyTag(dayKey: dk, tag: 'Battery Out', active: true);
          }
        }
      }
      _tagsByDay = await db.getActiveTagsByDay();
    }

    _evaluation = BaselineAnalytics.evaluate(
      sessions: _sleepSessions,
      hrSamples: _hrSamples,
      spo2Samples: _spo2Samples,
      tagsByDay: _tagsByDay,
      hrOffsetBpm: _settings.hrOffsetBpm,
      spo2OffsetPct: _settings.spo2OffsetPct,
      strainZThreshold: _settings.strainZThreshold,
    );
    unawaited(AndroidWidgetBridge.updateFromState(this));
    unawaited(DesktopWidgetBridge.updateFromState(this));
  }

  Future<void> toggleTag(String dayKey, String tag) async {
    final current = _tagsByDay[dayKey]?.contains(tag) ?? false;
    final next = !current;

    if (_demoMode) {
      final set = _demoTagsOverlay.putIfAbsent(dayKey, () => <String>{});
      if (next) {
        set.add(tag);
      } else {
        set.remove(tag);
      }
      await _reloadViewData();
      notifyListeners();
      return;
    }

    final ts = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await db.setDailyTag(
      dayKey: dayKey,
      tag: tag,
      active: next,
      updatedAtS: ts,
    );

    if (_syncthingFolder.isNotEmpty) {
      try {
        await SyncthingIo.exportBatch(
          syncDir: Directory(_syncthingFolder),
          deviceId: _client.connectedDeviceId ?? 'local',
          dailyTags: [
            DailyTagRecord(
              dayKey: dayKey,
              tag: tag,
              active: next,
              updatedAtS: ts,
            ),
          ],
        );
      } catch (_) {}
    }

    await _reloadViewData();
    notifyListeners();
    if (_settings.hasPairedPeer) {
      unawaited(syncWithLanPeer(silent: true));
    }
  }

  Future<void> setScanAllBleDevices(bool showAll) async {
    _scanAllBleDevices = showAll;
    if (_isScanning) {
      await stopScan();
      unawaited(startScan());
    } else {
      notifyListeners();
    }
  }

  Future<void> connectByAddress(String macAddress) async {
    final cleaned = macAddress.trim().toLowerCase();
    if (cleaned.isEmpty) return;
    await connectToDevice(BleDevice(deviceId: cleaned, name: 'R11M'));
    if (!_client.isConnected) {
      _errorMessage = null;
      _statusMessage = 'Scanning for $cleaned...';
      notifyListeners();
      try {
        BleDevice? found;
        await for (final dev in _client.scanForR11m(
          timeout: const Duration(seconds: 6),
          filterR11mOnly: false,
        )) {
          if (dev.deviceId.toLowerCase() == cleaned) {
            found = dev;
            break;
          }
        }
        if (found != null) {
          await connectToDevice(found);
        }
      } catch (_) {}
    }
  }

  Future<void> startScan() async {
    if (_isScanning) return;
    _errorMessage = null;
    _discoveredRings.clear();
    _isScanning = true;
    _statusMessage = _scanAllBleDevices
        ? 'Scanning all nearby BLE devices...'
        : 'Scanning for R11M ring...';
    notifyListeners();

    await _scanSub?.cancel();
    _scanSub = _client
        .scanForR11m(filterR11mOnly: !_scanAllBleDevices)
        .listen(
      (device) {
        final idx =
            _discoveredRings.indexWhere((d) => d.deviceId == device.deviceId);
        if (idx >= 0) {
          _discoveredRings[idx] = device;
        } else {
          _discoveredRings.add(device);
        }
        notifyListeners();
      },
      onError: (Object e) {
        _errorMessage = e.toString();
        _isScanning = false;
        notifyListeners();
      },
      onDone: () {
        _isScanning = false;
        if (_discoveredRings.isEmpty && _errorMessage == null) {
          _statusMessage = 'No R11M ring found nearby.';
        }
        notifyListeners();
      },
    );
  }

  Future<void> stopScan() async {
    await _scanSub?.cancel();
    _scanSub = null;
    await _client.stopScan();
    _isScanning = false;
    notifyListeners();
  }

  Future<void> connectToDevice(BleDevice device) async {
    _errorMessage = null;
    _statusMessage = 'Connecting to ${device.name ?? device.deviceId}...';
    notifyListeners();

    try {
      await stopScan();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await _client.connect(device.deviceId);
      final name = device.name?.isNotEmpty == true ? device.name! : 'R11M';
      _connectedName = name;
      _deviceInfo = await _client.getDeviceInfo();
      await _recordBatterySample(_deviceInfo!, source: 'connect');
      await _exitDemoOnLiveRing();
      try {
        await _client.syncTime();
      } catch (_) {}
      if (_isAppForeground && isLiveStepSyncActive) {
        unawaited(_startWechatStepStream());
      }

      // Remember device for automatic future connections.
      await updateSettings(
        _settings.copyWith(
          savedDeviceId: device.deviceId,
          savedDeviceName: name,
        ),
      );

      _statusMessage =
          'Connected (${_deviceInfo!.batteryPct}% • fw ${_deviceInfo!.firmwareVersion})';
    } catch (e) {
      _setError(_formatSyncError(e, prefix: 'Connection failed'));
      _statusMessage = null;
    }
    notifyListeners();
  }

  Future<void> disconnectRing() async {
    await _client.disconnect();
    _deviceInfo = null;
    _connectedName = null;
    _activeLiveType = null;
    _statusMessage = 'Disconnected';
    notifyListeners();
  }

  Future<void> updateAutoMonitorInterval(int minutes) async {
    _autoMonitorMinutes = minutes;
    await db.setPref(_prefAutoInterval, '$minutes');
    if (_client.isConnected) {
      try {
        await _client.setAutoMonitor(enabled: true, intervalMinutes: minutes);
        _statusMessage = 'Auto-monitor set to every $minutes min';
      } catch (e) {
        _errorMessage = 'Failed to set interval: $e';
      }
    }
    notifyListeners();
  }

  Future<void> toggleLiveMeasurement(LiveMeasureType type) async {
    if (!_client.isConnected) {
      _errorMessage = 'Connect your R11M ring first.';
      notifyListeners();
      return;
    }
    _errorMessage = null;
    try {
      if (_activeLiveType == type) {
        await _client.stopLiveMeasurement(type);
        _activeLiveType = null;
      } else {
        if (_activeLiveType != null) {
          await _client.stopLiveMeasurement(_activeLiveType!);
        }
        _latestLiveReading = null;
        _liveHistory.clear();
        _activeLiveType = type;
        await _client.startLiveMeasurement(type);
      }
    } catch (e) {
      _errorMessage = 'Live measurement error: $e';
      _activeLiveType = null;
    }
    notifyListeners();
  }

  Future<void> _recordBatterySample(
    R11mDeviceInfo info, {
    required String source,
  }) async {
    final ts = localDateTimeToRingSeconds(DateTime.now());
    final sample = BatterySample(
      timestampS: ts,
      batteryPct: info.batteryPct,
      batteryState: info.batteryState.code,
      deviceId: _client.connectedDeviceId ?? _settings.savedDeviceId ?? 'r11m',
      source: source,
    );
    await db.insertSyncBundle(batterySamples: [sample]);
    if (_syncthingFolder.isNotEmpty) {
      try {
        await SyncthingIo.exportBatch(
          syncDir: Directory(_syncthingFolder),
          deviceId: sample.deviceId,
          batterySamples: [sample],
        );
      } catch (_) {}
    }
    if (!_demoMode) {
      _batterySamples = await db.getBatterySamples(limit: 500);
    }
  }

  Future<void> _persistLiveReading(R11mLiveReading reading) async {
    final hrVal = reading.hr ?? 0;
    final spo2Val = reading.spo2 ?? 0;
    final hasBp = (reading.sbp ?? 0) > 0 && (reading.dbp ?? 0) > 0;
    if (hrVal <= 0 && spo2Val <= 0 && !hasBp) return;

    final ts = localDateTimeToRingSeconds(DateTime.now());
    if (ts < _lastLivePersistedS + 4) return;
    _lastLivePersistedS = ts;

    final hrs = <R11mHrRecord>[
      if (hrVal > 25) R11mHrRecord(timestampS: ts, type: 2, bpm: hrVal),
    ];
    final spo2s = <Spo2Sample>[
      if (spo2Val > 0 || hasBp)
        Spo2Sample(
          timestampS: ts,
          spo2: spo2Val,
          sbp: reading.sbp,
          dbp: reading.dbp,
        ),
    ];
    await db.insertSyncBundle(hrSamples: hrs, spo2Samples: spo2s);
    if (_syncthingFolder.isNotEmpty) {
      try {
        await SyncthingIo.exportBatch(
          syncDir: Directory(_syncthingFolder),
          deviceId: _client.connectedDeviceId ?? 'r11m',
          hrSamples: hrs,
          spo2Samples: spo2s,
        );
      } catch (_) {}
    }
    if (!_demoMode) {
      await _reloadViewData();
      notifyListeners();
    }
  }

  Future<void> syncRingNow({bool isBackground = false}) async {
    if (!_client.isConnected) {
      if (!isBackground) {
        _errorMessage = 'Connect your R11M ring to sync.';
        notifyListeners();
      }
      return;
    }
    if (_isSyncing) return;

    _isSyncing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final result = await _client.syncAll(
        syncClock: true,
        autoMonitorIntervalMinutes: _autoMonitorMinutes,
        onProgress: (msg) {
          _statusMessage = isBackground ? 'Background: $msg' : msg;
          notifyListeners();
        },
      );
      if (result.deviceInfo != null) {
        _deviceInfo = result.deviceInfo;
      }

      await _purgeLegacyHistoryAllSport(result);
      final hrs = result.combinedHrRecords;
      final spo2s = result.spo2Samples;
      final sports = result.combinedSportRecords;

      final nowTs = localDateTimeToRingSeconds(DateTime.now());
      final devId = _client.connectedDeviceId ?? 'r11m';
      final batteryList = <BatterySample>[
        if (result.deviceInfo != null)
          BatterySample(
            timestampS: nowTs,
            batteryPct: result.deviceInfo!.batteryPct,
            batteryState: result.deviceInfo!.batteryState.code,
            deviceId: devId,
            source: isBackground ? 'bg_sync' : 'sync',
          ),
      ];
      final supportHex = result.supportFunction
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      final syncLog = SyncLogRecord(
        syncId: '${nowTs}_$devId',
        timestampS: nowTs,
        deviceId: devId,
        firmwareVersion: result.deviceInfo?.firmwareVersion,
        batteryPct: result.deviceInfo?.batteryPct,
        batteryState: result.deviceInfo?.batteryState.code,
        supportHex: supportHex.isEmpty ? null : supportHex,
        sportB64: result.rawSportBytes.isEmpty
            ? ''
            : base64Encode(result.rawSportBytes),
        sleepB64: result.rawSleepBytes.isEmpty
            ? ''
            : base64Encode(result.rawSleepBytes),
        hrB64:
            result.rawHrBytes.isEmpty ? '' : base64Encode(result.rawHrBytes),
        historyAllB64: result.rawHistoryAllBytes.isEmpty
            ? ''
            : base64Encode(result.rawHistoryAllBytes),
        summaryJson: jsonEncode({
          'source': isBackground ? 'bg_sync' : 'sync',
          'sport_count': result.sportRecords.length,
          'sleep_count': result.sleepSessions.length,
          'hr_count': result.hrRecords.length,
          'history_all_count': result.historyAllRecords.length,
          'bucket_errors': result.bucketErrors,
          'history_all': [
            for (final a in result.historyAllRecords)
              {
                'start_s': a.startS,
                'steps': a.steps,
                'hr': a.hr,
                'sbp': a.sbp,
                'dbp': a.dbp,
                'spo2': a.spo2,
              },
          ],
        }),
      );

      final stats = await db.insertSyncBundle(
        hrSamples: hrs,
        spo2Samples: spo2s,
        sportIntervals: sports,
        sleepSessions: result.sleepSessions,
        batterySamples: batteryList,
        syncLogs: [syncLog],
      );

      if (_syncthingFolder.isNotEmpty && stats.total > 0) {
        await SyncthingIo.exportBatch(
          syncDir: Directory(_syncthingFolder),
          deviceId: devId,
          hrSamples: hrs,
          spo2Samples: spo2s,
          sportIntervals: sports,
          sleepSessions: result.sleepSessions,
          batterySamples: batteryList,
          syncLogs: [syncLog],
        );
      }

      if (_syncthingFolder.isNotEmpty) {
        _lastSyncthingSummary = await SyncthingIo.importUnseenFiles(
          syncDir: Directory(_syncthingFolder),
          db: db,
        );
      }

      if (_settings.hasPairedPeer) {
        unawaited(syncWithLanPeer(silent: true));
      }

      _lastSyncAt = DateTime.now();
      if (isBackground) {
        _lastAutoSyncAt = _lastSyncAt;
      }
      if (!isBackground) {
        _demoMode = false;
        _demoPinnedByUser = false;
        await db.setPref(_prefDemoMode, 'false');
      }
      final todayKey = dayKeyFromLocalDate(DateTime.now());
      final syncedBefore = _syncedStepsForDay(todayKey);
      await _reloadViewData();
      final syncedAfter = _syncedStepsForDay(todayKey);
      final deltaSynced = math.max(0, syncedAfter - syncedBefore);
      if (_liveDailySteps != null &&
          _liveDailyStepsDayKey == todayKey &&
          _fea1AnchorSteps != null) {
        _fea1AnchorSteps = math.min(
          _liveDailySteps!.steps,
          _fea1AnchorSteps! + deltaSynced,
        );
      }
      if (_isAppForeground && isLiveStepSyncActive) {
        try {
          await _client.startLiveSteps();
        } catch (_) {}
      } else if (_client.isLiveStepsSubscribed) {
        unawaited(_client.stopLiveSteps());
      }
      if (_backgroundTimerAllowed) {
        _restartForegroundStepTimer();
      }
      _statusMessage =
          '${isBackground ? 'Auto-synced' : 'Synced'} '
          '${result.sleepSessions.length} sleep, ${hrs.length} HR, '
          '${sports.length} sport, ${spo2s.length} SpO2';
      if (result.bucketErrors.isNotEmpty) {
        _setError('Partial sync warning: ${result.bucketErrors.join(' • ')}');
      }
    } catch (e) {
      if (isBackground) {
        _statusMessage = _formatSyncError(e, prefix: 'Background sync failed');
      } else {
        _setError(_formatSyncError(e, prefix: 'Ring sync failed'));
      }
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> _purgeLegacyHistoryAllSport(R11mSyncResult result) async {
    if (result.historyAllRecords.isEmpty) return;
    if (db case final LocalDb localDb) {
      final sportStarts = result.sportRecords.map((s) => s.startS).toSet();
      final syntheticStarts = result.historyAllRecords
          .map((a) => a.startS)
          .where((t) => !sportStarts.contains(t));
      final removed = await localDb.removeSyntheticHistoryAllSport(
        syntheticStarts,
      );
      if (removed > 0) {
        debugPrint(
          '[R11M] purged $removed legacy 05:18 synthetic sport interval(s)',
        );
      }
    }
  }

  Future<void> setSyncthingFolder(String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return;
    _syncthingFolder = trimmed;
    await db.setPref(_prefSyncFolder, trimmed);
    await refreshSyncthing();
  }

  Future<void> refreshSyncthing({bool silent = false}) async {
    if (_syncthingFolder.isEmpty) return;
    try {
      _lastSyncthingSummary = await SyncthingIo.importUnseenFiles(
        syncDir: Directory(_syncthingFolder),
        db: db,
      );
      await _reloadViewData();
      if (!silent) {
        _statusMessage =
            'Syncthing checked: ${_lastSyncthingSummary!.filesImported} new files';
        _errorMessage = null;
      }
    } catch (e) {
      if (!silent) {
        _setError(_formatSyncError(e, prefix: 'Syncthing error'));
      }
    }
    notifyListeners();
  }

  /// Releases timers, streams, and BLE client without closing the shared
  /// SQLite database (used by headless background sync engines on Android).
  Future<void> disposeWithoutClosingDb() async {
    _backgroundSyncTimer?.cancel();
    _foregroundStepTimer?.cancel();
    _lanAutoSyncTimer?.cancel();
    _errorClearTimer?.cancel();
    await _lanService?.stop();
    await _scanSub?.cancel();
    await _connSub?.cancel();
    await _liveSub?.cancel();
    await _liveStepsSub?.cancel();
    _client.dispose();
  }

  @override
  void dispose() {
    _backgroundSyncTimer?.cancel();
    _foregroundStepTimer?.cancel();
    _lanAutoSyncTimer?.cancel();
    _errorClearTimer?.cancel();
    _lanService?.stop();
    _scanSub?.cancel();
    _connSub?.cancel();
    _liveSub?.cancel();
    _liveStepsSub?.cancel();
    _client.dispose();
    db.close();
    super.dispose();
  }
}
