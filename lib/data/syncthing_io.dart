import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../ble/r11m_protocol.dart';
import 'local_db.dart';

class SyncthingImportSummary {
  const SyncthingImportSummary({
    required this.filesImported,
    required this.recordsImported,
  });

  final int filesImported;
  final int recordsImported;
}

/// Append-only, immutable `.jsonl` export/import for Syncthing PC ↔ Phone sync.
///
/// Raw `.sqlite` files are never synced; instead each sync or tag edit emits an
/// immutable `YYYYMMDD_HHMMSS_<deviceId>.jsonl` file that peers ingest once
/// (tracked via `imported_files`) using `INSERT OR IGNORE`.
class SyncthingIo {
  /// Returns the default Syncthing folder path (`~/RingSync` on Linux desktop).
  static Future<String> defaultSyncFolderPath() async {
    if (!kIsWeb && Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        return p.join(home, 'RingSync');
      }
    }
    if (!kIsWeb && Platform.isAndroid) {
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        return p.join(ext.path, 'RingSync');
      }
    }
    final docs = await getApplicationDocumentsDirectory();
    return p.join(docs.path, 'RingSync');
  }

  static String _sanitizeDeviceId(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    if (cleaned.isEmpty) return 'unknown';
    return cleaned.length > 16
        ? cleaned.substring(cleaned.length - 16)
        : cleaned;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  /// Builds an immutable `YYYYMMDD_HHMMSS_<deviceId>.jsonl` filename.
  static String formatFilename(DateTime timestamp, String deviceId) {
    final stamp = '${timestamp.year}'
        '${_two(timestamp.month)}'
        '${_two(timestamp.day)}_'
        '${_two(timestamp.hour)}'
        '${_two(timestamp.minute)}'
        '${_two(timestamp.second)}';
    return '${stamp}_${_sanitizeDeviceId(deviceId)}.jsonl';
  }

  /// Writes records atomically to an immutable `.jsonl` file in [syncDir].
  /// Returns `null` if there are no records to export.
  static Future<File?> exportBatch({
    required Directory syncDir,
    required String deviceId,
    List<R11mHrRecord> hrSamples = const [],
    List<Spo2Sample> spo2Samples = const [],
    List<R11mSportRecord> sportIntervals = const [],
    List<R11mSleepSession> sleepSessions = const [],
    List<DailyTagRecord> dailyTags = const [],
    List<BatterySample> batterySamples = const [],
    List<SyncLogRecord> syncLogs = const [],
    DateTime? timestamp,
  }) async {
    final lines = <String>[];

    for (final hr in hrSamples) {
      if (hr.bpm <= 0) continue;
      lines.add(
        jsonEncode({
          'type': 'hr',
          'timestamp_s': hr.timestampS,
          'hr_type': hr.type,
          'bpm': hr.bpm,
        }),
      );
    }

    for (final sp in spo2Samples) {
      final hasBp = (sp.sbp ?? 0) > 0 && (sp.dbp ?? 0) > 0;
      if (sp.spo2 <= 0 && !hasBp) continue;
      lines.add(
        jsonEncode({
          'type': 'spo2',
          'timestamp_s': sp.timestampS,
          'spo2': sp.spo2,
          if (sp.sbp != null) 'sbp': sp.sbp,
          if (sp.dbp != null) 'dbp': sp.dbp,
        }),
      );
    }

    for (final sport in sportIntervals) {
      lines.add(
        jsonEncode({
          'type': 'sport',
          'start_s': sport.startS,
          'end_s': sport.endS,
          'steps': sport.steps,
          'distance_m': sport.distanceM,
          'calories': sport.calories,
        }),
      );
    }

    for (final sleep in sleepSessions) {
      lines.add(
        jsonEncode({
          'type': 'sleep_session',
          'start_s': sleep.startS,
          'end_s': sleep.endS,
          'rem_s': sleep.remS,
          'deep_s': sleep.deepS,
          'light_s': sleep.lightS,
        }),
      );
      for (final stage in sleep.stages) {
        lines.add(
          jsonEncode({
            'type': 'sleep_stage',
            'start_s': stage.startS,
            'session_start_s': sleep.startS,
            'stage_type': stage.stageType,
            'duration_s': stage.durationS,
          }),
        );
      }
    }

    for (final tag in dailyTags) {
      lines.add(
        jsonEncode({
          'type': 'daily_tag',
          'day_key': tag.dayKey,
          'tag': tag.tag,
          'active': tag.active,
          'updated_at_s': tag.updatedAtS,
        }),
      );
    }

    for (final bat in batterySamples) {
      lines.add(
        jsonEncode({
          'type': 'battery',
          'timestamp_s': bat.timestampS,
          'battery_pct': bat.batteryPct,
          'battery_state': bat.batteryState,
          'device_id': bat.deviceId,
          'source': bat.source,
        }),
      );
    }

    for (final log in syncLogs) {
      lines.add(
        jsonEncode({
          'type': 'sync_log',
          'sync_id': log.syncId,
          'timestamp_s': log.timestampS,
          'device_id': log.deviceId,
          'firmware_version': ?log.firmwareVersion,
          'battery_pct': ?log.batteryPct,
          'battery_state': ?log.batteryState,
          'support_hex': ?log.supportHex,
          'sport_b64': log.sportB64,
          'sleep_b64': log.sleepB64,
          'hr_b64': log.hrB64,
          'history_all_b64': log.historyAllB64,
          'summary_json': log.summaryJson,
        }),
      );
    }

    if (lines.isEmpty) return null;
    if (!await syncDir.exists()) {
      await syncDir.create(recursive: true);
    }

    final now = timestamp ?? DateTime.now();
    var targetName = formatFilename(now, deviceId);
    var suffix = 1;
    while (await File(p.join(syncDir.path, targetName)).exists()) {
      final base = targetName.substring(0, targetName.length - '.jsonl'.length);
      targetName = '${base}_$suffix.jsonl';
      suffix++;
    }

    // Write via hidden temp file so Syncthing never observes partial writes.
    final tmpFile = File(p.join(syncDir.path, '.$targetName.tmp'));
    final finalFile = File(p.join(syncDir.path, targetName));
    await tmpFile.writeAsString('${lines.join('\n')}\n', flush: true);
    await tmpFile.rename(finalFile.path);
    return finalFile;
  }

  /// Scans [syncDir] for unseen `.jsonl` files and imports them into [db].
  static Future<SyncthingImportSummary> importUnseenFiles({
    required Directory syncDir,
    required HealthStore db,
  }) async {
    if (!await syncDir.exists()) {
      return const SyncthingImportSummary(
        filesImported: 0,
        recordsImported: 0,
      );
    }

    final candidates = <File>[];
    await for (final entity in syncDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;
      if (!name.toLowerCase().endsWith('.jsonl')) continue;
      candidates.add(entity);
    }
    candidates.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));

    var filesImported = 0;
    var recordsImported = 0;

    for (final file in candidates) {
      final filename = p.basename(file.path);
      if (await db.isFileImported(filename)) {
        continue;
      }

      final rawLines = await file.readAsLines();
      final hrSamples = <R11mHrRecord>[];
      final spo2Samples = <Spo2Sample>[];
      final sportIntervals = <R11mSportRecord>[];
      final sleepSessionsMap = <int, R11mSleepSession>{};
      final stagesBySession = <int, List<R11mSleepStage>>{};
      final dailyTags = <DailyTagRecord>[];
      final batterySamples = <BatterySample>[];
      final syncLogs = <SyncLogRecord>[];

      for (final line in rawLines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        try {
          final json = jsonDecode(trimmed);
          if (json is! Map<String, dynamic>) continue;
          switch (json['type']) {
            case 'hr':
              hrSamples.add(
                R11mHrRecord(
                  timestampS: (json['timestamp_s'] as num).toInt(),
                  type: (json['hr_type'] as num? ?? 0).toInt(),
                  bpm: (json['bpm'] as num).toInt(),
                ),
              );
            case 'spo2':
              spo2Samples.add(
                Spo2Sample(
                  timestampS: (json['timestamp_s'] as num).toInt(),
                  spo2: (json['spo2'] as num).toInt(),
                  sbp: (json['sbp'] as num?)?.toInt(),
                  dbp: (json['dbp'] as num?)?.toInt(),
                ),
              );
            case 'sport':
              sportIntervals.add(
                R11mSportRecord(
                  startS: (json['start_s'] as num).toInt(),
                  endS: (json['end_s'] as num).toInt(),
                  steps: (json['steps'] as num).toInt(),
                  distanceM: (json['distance_m'] as num).toInt(),
                  calories: (json['calories'] as num).toInt(),
                ),
              );
            case 'sleep_session':
              final startS = (json['start_s'] as num).toInt();
              sleepSessionsMap[startS] = R11mSleepSession(
                startS: startS,
                endS: (json['end_s'] as num).toInt(),
                remS: (json['rem_s'] as num).toInt(),
                deepS: (json['deep_s'] as num).toInt(),
                lightS: (json['light_s'] as num).toInt(),
                stages: const [],
              );
            case 'sleep_stage':
              final sessionStartS = (json['session_start_s'] as num).toInt();
              stagesBySession
                  .putIfAbsent(sessionStartS, () => <R11mSleepStage>[])
                  .add(
                    R11mSleepStage(
                      stageType: (json['stage_type'] as num).toInt(),
                      startS: (json['start_s'] as num).toInt(),
                      durationS: (json['duration_s'] as num).toInt(),
                    ),
                  );
            case 'daily_tag':
              dailyTags.add(
                DailyTagRecord(
                  dayKey: json['day_key'] as String,
                  tag: json['tag'] as String,
                  active: json['active'] as bool? ?? true,
                  updatedAtS: (json['updated_at_s'] as num).toInt(),
                ),
              );
            case 'battery':
              batterySamples.add(
                BatterySample(
                  timestampS: (json['timestamp_s'] as num).toInt(),
                  batteryPct: (json['battery_pct'] as num).toInt(),
                  batteryState: (json['battery_state'] as num? ?? 0).toInt(),
                  deviceId: json['device_id'] as String? ?? '',
                  source: json['source'] as String? ?? 'sync',
                ),
              );
            case 'sync_log':
              syncLogs.add(
                SyncLogRecord(
                  syncId: json['sync_id'] as String,
                  timestampS: (json['timestamp_s'] as num).toInt(),
                  deviceId: json['device_id'] as String? ?? '',
                  firmwareVersion: json['firmware_version'] as String?,
                  batteryPct: (json['battery_pct'] as num?)?.toInt(),
                  batteryState: (json['battery_state'] as num?)?.toInt(),
                  supportHex: json['support_hex'] as String?,
                  sportB64: json['sport_b64'] as String? ?? '',
                  sleepB64: json['sleep_b64'] as String? ?? '',
                  hrB64: json['hr_b64'] as String? ?? '',
                  historyAllB64: json['history_all_b64'] as String? ?? '',
                  summaryJson: json['summary_json'] as String? ?? '{}',
                ),
              );
          }
        } catch (_) {
          // Skip malformed lines without aborting the rest of the file.
        }
      }

      final sleepSessions = sleepSessionsMap.entries.map((entry) {
        final s = entry.value;
        return R11mSleepSession(
          startS: s.startS,
          endS: s.endS,
          remS: s.remS,
          deepS: s.deepS,
          lightS: s.lightS,
          stages: stagesBySession[entry.key] ?? const [],
        );
      }).toList();

      final stats = await db.insertSyncBundle(
        hrSamples: hrSamples,
        spo2Samples: spo2Samples,
        sportIntervals: sportIntervals,
        sleepSessions: sleepSessions,
        dailyTags: dailyTags,
        batterySamples: batterySamples,
        syncLogs: syncLogs,
      );

      final count = stats.total + dailyTags.length;
      await db.markFileImported(filename, count);
      filesImported++;
      recordsImported += count;
    }

    return SyncthingImportSummary(
      filesImported: filesImported,
      recordsImported: recordsImported,
    );
  }
}
