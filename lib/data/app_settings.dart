import 'dart:convert';

enum DisplayModePref {
  auto('Auto'),
  desktop('Computer'),
  phone('Phone');

  const DisplayModePref(this.label);
  final String label;
}

class AppSettings {
  const AppSettings({
    this.displayMode = DisplayModePref.auto,
    this.autoConnect = true,
    this.savedDeviceId,
    this.savedDeviceName,
    this.backgroundSyncEnabled = true,
    this.backgroundSyncMinutes = 30,
    this.closedAppBackgroundSync = true,
    this.stepGoal = 9000,
    this.caloriesGoal = 450,
    this.sleepGoalHours = 7.5,
    this.hrOffsetBpm = 0,
    this.spo2OffsetPct = 0,
    this.sbpOffset = 0,
    this.dbpOffset = 0,
    this.strainZThreshold = 1.5,
    this.strideCm = 74,
    this.weightKg = 70,
    this.foregroundStepSync = true,
    this.liveStepMinBatteryPct = 20,
    this.lanSyncEnabled = true,
    this.lanAutoSyncEnabled = true,
    this.lanAutoSyncMinutes = 15,
    this.lanPort = 48231,
    this.lanPairPin,
    this.lanServerToken,
    this.pairedPeerUrl,
    this.pairedPeerName,
    this.pairedPeerToken,
    this.updatedAtMs = 0,
  });

  final DisplayModePref displayMode;
  final bool autoConnect;
  final String? savedDeviceId;
  final String? savedDeviceName;
  final bool backgroundSyncEnabled;
  final int backgroundSyncMinutes;
  final bool closedAppBackgroundSync;
  final int stepGoal;
  final int caloriesGoal;
  final double sleepGoalHours;

  // Calibration offsets
  final int hrOffsetBpm;
  final int spo2OffsetPct;
  final int sbpOffset;
  final int dbpOffset;
  final double strainZThreshold;
  final int strideCm;
  final int weightKg;
  final bool foregroundStepSync;
  final int liveStepMinBatteryPct;

  // Direct LAN sync (Computer <-> Phone on same Wi-Fi)
  final bool lanSyncEnabled;
  final bool lanAutoSyncEnabled;
  final int lanAutoSyncMinutes;
  final int lanPort;
  final String? lanPairPin;
  final String? lanServerToken;
  final String? pairedPeerUrl;
  final String? pairedPeerName;
  final String? pairedPeerToken;
  final int updatedAtMs;

  bool get hasPairedPeer =>
      pairedPeerUrl != null &&
      pairedPeerUrl!.isNotEmpty &&
      pairedPeerToken != null &&
      pairedPeerToken!.isNotEmpty;

  AppSettings copyWith({
    DisplayModePref? displayMode,
    bool? autoConnect,
    String? savedDeviceId,
    bool clearSavedDevice = false,
    String? savedDeviceName,
    bool? backgroundSyncEnabled,
    int? backgroundSyncMinutes,
    bool? closedAppBackgroundSync,
    int? stepGoal,
    int? caloriesGoal,
    double? sleepGoalHours,
    int? hrOffsetBpm,
    int? spo2OffsetPct,
    int? sbpOffset,
    int? dbpOffset,
    double? strainZThreshold,
    int? strideCm,
    int? weightKg,
    bool? foregroundStepSync,
    int? liveStepMinBatteryPct,
    bool? lanSyncEnabled,
    bool? lanAutoSyncEnabled,
    int? lanAutoSyncMinutes,
    int? lanPort,
    String? lanPairPin,
    String? lanServerToken,
    String? pairedPeerUrl,
    String? pairedPeerName,
    String? pairedPeerToken,
    bool clearPairedPeer = false,
    int? updatedAtMs,
  }) {
    return AppSettings(
      displayMode: displayMode ?? this.displayMode,
      autoConnect: autoConnect ?? this.autoConnect,
      savedDeviceId:
          clearSavedDevice ? null : (savedDeviceId ?? this.savedDeviceId),
      savedDeviceName:
          clearSavedDevice ? null : (savedDeviceName ?? this.savedDeviceName),
      backgroundSyncEnabled:
          backgroundSyncEnabled ?? this.backgroundSyncEnabled,
      backgroundSyncMinutes:
          backgroundSyncMinutes ?? this.backgroundSyncMinutes,
      closedAppBackgroundSync:
          closedAppBackgroundSync ?? this.closedAppBackgroundSync,
      stepGoal: stepGoal ?? this.stepGoal,
      caloriesGoal: caloriesGoal ?? this.caloriesGoal,
      sleepGoalHours: sleepGoalHours ?? this.sleepGoalHours,
      hrOffsetBpm: hrOffsetBpm ?? this.hrOffsetBpm,
      spo2OffsetPct: spo2OffsetPct ?? this.spo2OffsetPct,
      sbpOffset: sbpOffset ?? this.sbpOffset,
      dbpOffset: dbpOffset ?? this.dbpOffset,
      strainZThreshold: strainZThreshold ?? this.strainZThreshold,
      strideCm: strideCm ?? this.strideCm,
      weightKg: weightKg ?? this.weightKg,
      foregroundStepSync: foregroundStepSync ?? this.foregroundStepSync,
      liveStepMinBatteryPct:
          liveStepMinBatteryPct ?? this.liveStepMinBatteryPct,
      lanSyncEnabled: lanSyncEnabled ?? this.lanSyncEnabled,
      lanAutoSyncEnabled: lanAutoSyncEnabled ?? this.lanAutoSyncEnabled,
      lanAutoSyncMinutes: lanAutoSyncMinutes ?? this.lanAutoSyncMinutes,
      lanPort: lanPort ?? this.lanPort,
      lanPairPin: lanPairPin ?? this.lanPairPin,
      lanServerToken: lanServerToken ?? this.lanServerToken,
      pairedPeerUrl:
          clearPairedPeer ? null : (pairedPeerUrl ?? this.pairedPeerUrl),
      pairedPeerName:
          clearPairedPeer ? null : (pairedPeerName ?? this.pairedPeerName),
      pairedPeerToken:
          clearPairedPeer ? null : (pairedPeerToken ?? this.pairedPeerToken),
      updatedAtMs: updatedAtMs ?? this.updatedAtMs,
    );
  }

  /// Whether any user-facing shared setting (goals, calibration, sync intervals)
  /// differs from [other]. Device-local fields (BLE pairing, LAN host/PIN,
  /// display mode) are intentionally excluded.
  bool sharedDiffersFrom(AppSettings other) =>
      backgroundSyncEnabled != other.backgroundSyncEnabled ||
      backgroundSyncMinutes != other.backgroundSyncMinutes ||
      stepGoal != other.stepGoal ||
      caloriesGoal != other.caloriesGoal ||
      sleepGoalHours != other.sleepGoalHours ||
      hrOffsetBpm != other.hrOffsetBpm ||
      spo2OffsetPct != other.spo2OffsetPct ||
      sbpOffset != other.sbpOffset ||
      dbpOffset != other.dbpOffset ||
      strainZThreshold != other.strainZThreshold ||
      strideCm != other.strideCm ||
      weightKg != other.weightKg ||
      foregroundStepSync != other.foregroundStepSync ||
      liveStepMinBatteryPct != other.liveStepMinBatteryPct;

  Map<String, dynamic> toSharedJsonMap() => {
        'backgroundSyncEnabled': backgroundSyncEnabled,
        'backgroundSyncMinutes': backgroundSyncMinutes,
        'closedAppBackgroundSync': closedAppBackgroundSync,
        'stepGoal': stepGoal,
        'caloriesGoal': caloriesGoal,
        'sleepGoalHours': sleepGoalHours,
        'hrOffsetBpm': hrOffsetBpm,
        'spo2OffsetPct': spo2OffsetPct,
        'sbpOffset': sbpOffset,
        'dbpOffset': dbpOffset,
        'strainZThreshold': strainZThreshold,
        'strideCm': strideCm,
        'weightKg': weightKg,
        'foregroundStepSync': foregroundStepSync,
        'liveStepMinBatteryPct': liveStepMinBatteryPct,
        'updatedAtMs': updatedAtMs,
      };

  AppSettings mergeShared(Map<String, dynamic> remote) {
    final remoteTs = (remote['updatedAtMs'] as num?)?.toInt() ?? 0;
    if (remoteTs <= updatedAtMs) return this;
    return copyWith(
      backgroundSyncEnabled:
          remote['backgroundSyncEnabled'] as bool? ?? backgroundSyncEnabled,
      backgroundSyncMinutes:
          (remote['backgroundSyncMinutes'] as num?)?.toInt() ??
              backgroundSyncMinutes,
      stepGoal: (remote['stepGoal'] as num?)?.toInt() ?? stepGoal,
      caloriesGoal: (remote['caloriesGoal'] as num?)?.toInt() ?? caloriesGoal,
      sleepGoalHours:
          (remote['sleepGoalHours'] as num?)?.toDouble() ?? sleepGoalHours,
      hrOffsetBpm: (remote['hrOffsetBpm'] as num?)?.toInt() ?? hrOffsetBpm,
      spo2OffsetPct:
          (remote['spo2OffsetPct'] as num?)?.toInt() ?? spo2OffsetPct,
      sbpOffset: (remote['sbpOffset'] as num?)?.toInt() ?? sbpOffset,
      dbpOffset: (remote['dbpOffset'] as num?)?.toInt() ?? dbpOffset,
      strainZThreshold:
          (remote['strainZThreshold'] as num?)?.toDouble() ?? strainZThreshold,
      strideCm: (remote['strideCm'] as num?)?.toInt() ?? strideCm,
      weightKg: (remote['weightKg'] as num?)?.toInt() ?? weightKg,
      foregroundStepSync:
          remote['foregroundStepSync'] as bool? ?? foregroundStepSync,
      liveStepMinBatteryPct:
          (remote['liveStepMinBatteryPct'] as num?)?.toInt() ??
              liveStepMinBatteryPct,
      updatedAtMs: remoteTs,
    );
  }

  Map<String, dynamic> toJson() => {
        'displayMode': displayMode.name,
        'autoConnect': autoConnect,
        'savedDeviceId': savedDeviceId,
        'savedDeviceName': savedDeviceName,
        'backgroundSyncEnabled': backgroundSyncEnabled,
        'backgroundSyncMinutes': backgroundSyncMinutes,
        'closedAppBackgroundSync': closedAppBackgroundSync,
        'stepGoal': stepGoal,
        'caloriesGoal': caloriesGoal,
        'sleepGoalHours': sleepGoalHours,
        'hrOffsetBpm': hrOffsetBpm,
        'spo2OffsetPct': spo2OffsetPct,
        'sbpOffset': sbpOffset,
        'dbpOffset': dbpOffset,
        'strainZThreshold': strainZThreshold,
        'strideCm': strideCm,
        'weightKg': weightKg,
        'foregroundStepSync': foregroundStepSync,
        'liveStepMinBatteryPct': liveStepMinBatteryPct,
        'lanSyncEnabled': lanSyncEnabled,
        'lanAutoSyncEnabled': lanAutoSyncEnabled,
        'lanAutoSyncMinutes': lanAutoSyncMinutes,
        'lanPort': lanPort,
        'lanPairPin': lanPairPin,
        'lanServerToken': lanServerToken,
        'pairedPeerUrl': pairedPeerUrl,
        'pairedPeerName': pairedPeerName,
        'pairedPeerToken': pairedPeerToken,
        'updatedAtMs': updatedAtMs,
      };

  String encode() => jsonEncode(toJson());

  factory AppSettings.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      final map = jsonDecode(raw);
      if (map is! Map<String, dynamic>) return const AppSettings();
      final modeName = map['displayMode'] as String?;
      final mode = DisplayModePref.values.firstWhere(
        (m) => m.name == modeName,
        orElse: () => DisplayModePref.auto,
      );
      return AppSettings(
        displayMode: mode,
        autoConnect: map['autoConnect'] as bool? ?? true,
        savedDeviceId: map['savedDeviceId'] as String?,
        savedDeviceName: map['savedDeviceName'] as String?,
        backgroundSyncEnabled: map['backgroundSyncEnabled'] as bool? ?? true,
        backgroundSyncMinutes:
            (map['backgroundSyncMinutes'] as num?)?.toInt() ?? 30,
        closedAppBackgroundSync:
            map['closedAppBackgroundSync'] as bool? ?? true,
        stepGoal: (map['stepGoal'] as num?)?.toInt() ?? 9000,
        caloriesGoal: (map['caloriesGoal'] as num?)?.toInt() ?? 450,
        sleepGoalHours: (map['sleepGoalHours'] as num?)?.toDouble() ?? 7.5,
        hrOffsetBpm: (map['hrOffsetBpm'] as num?)?.toInt() ?? 0,
        spo2OffsetPct: (map['spo2OffsetPct'] as num?)?.toInt() ?? 0,
        sbpOffset: (map['sbpOffset'] as num?)?.toInt() ?? 0,
        dbpOffset: (map['dbpOffset'] as num?)?.toInt() ?? 0,
        strainZThreshold:
            (map['strainZThreshold'] as num?)?.toDouble() ?? 1.5,
        strideCm: (map['strideCm'] as num?)?.toInt() ?? 74,
        weightKg: (map['weightKg'] as num?)?.toInt() ?? 70,
        foregroundStepSync: map['foregroundStepSync'] as bool? ?? true,
        liveStepMinBatteryPct:
            (map['liveStepMinBatteryPct'] as num?)?.toInt() ?? 20,
        lanSyncEnabled: map['lanSyncEnabled'] as bool? ?? true,
        lanAutoSyncEnabled: map['lanAutoSyncEnabled'] as bool? ?? true,
        lanAutoSyncMinutes:
            (map['lanAutoSyncMinutes'] as num?)?.toInt() ?? 15,
        lanPort: (map['lanPort'] as num?)?.toInt() ?? 48231,
        lanPairPin: map['lanPairPin'] as String?,
        lanServerToken: map['lanServerToken'] as String?,
        pairedPeerUrl: map['pairedPeerUrl'] as String?,
        pairedPeerName: map['pairedPeerName'] as String?,
        pairedPeerToken: map['pairedPeerToken'] as String?,
        updatedAtMs: (map['updatedAtMs'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const AppSettings();
    }
  }
}
