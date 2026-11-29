import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../ble/r11m_protocol.dart';

class Spo2Sample {
  const Spo2Sample({
    required this.timestampS,
    required this.spo2,
    this.sbp,
    this.dbp,
  });

  final int timestampS;
  final int spo2;
  final int? sbp;
  final int? dbp;
}

class DailyTagRecord {
  const DailyTagRecord({
    required this.dayKey,
    required this.tag,
    required this.active,
    required this.updatedAtS,
  });

  final String dayKey;
  final String tag;
  final bool active;
  final int updatedAtS;
}

class BatterySample {
  const BatterySample({
    required this.timestampS,
    required this.batteryPct,
    required this.batteryState,
    this.deviceId = '',
    this.source = 'sync',
  });

  final int timestampS;
  final int batteryPct;
  final int batteryState;
  final String deviceId;
  final String source;
}

class SyncLogRecord {
  const SyncLogRecord({
    required this.syncId,
    required this.timestampS,
    required this.deviceId,
    this.firmwareVersion,
    this.batteryPct,
    this.batteryState,
    this.supportHex,
    this.sportB64 = '',
    this.sleepB64 = '',
    this.hrB64 = '',
    this.historyAllB64 = '',
    required this.summaryJson,
  });

  final String syncId;
  final int timestampS;
  final String deviceId;
  final String? firmwareVersion;
  final int? batteryPct;
  final int? batteryState;
  final String? supportHex;
  final String sportB64;
  final String sleepB64;
  final String hrB64;
  final String historyAllB64;
  final String summaryJson;
}

class SyncInsertStats {
  const SyncInsertStats({
    this.hrCount = 0,
    this.spo2Count = 0,
    this.sportCount = 0,
    this.sleepSessionCount = 0,
    this.sleepStageCount = 0,
    this.batteryCount = 0,
    this.syncLogCount = 0,
  });

  final int hrCount;
  final int spo2Count;
  final int sportCount;
  final int sleepSessionCount;
  final int sleepStageCount;
  final int batteryCount;
  final int syncLogCount;

  int get total =>
      hrCount +
      spo2Count +
      sportCount +
      sleepSessionCount +
      sleepStageCount +
      batteryCount +
      syncLogCount;
}

/// Initializes `sqflite_common_ffi` on Linux and Windows desktop platforms.
void initSqliteForPlatform() {
  if (!kIsWeb && (Platform.isLinux || Platform.isWindows)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
}

/// Storage contract implemented by [LocalDb] and in-memory test fakes.
abstract interface class HealthStore {
  Future<void> close();
  Future<SyncInsertStats> insertSyncBundle({
    List<R11mHrRecord> hrSamples = const [],
    List<Spo2Sample> spo2Samples = const [],
    List<R11mSportRecord> sportIntervals = const [],
    List<R11mSleepSession> sleepSessions = const [],
    List<DailyTagRecord> dailyTags = const [],
    List<BatterySample> batterySamples = const [],
    List<SyncLogRecord> syncLogs = const [],
  });
  Future<void> setDailyTag({
    required String dayKey,
    required String tag,
    required bool active,
    int? updatedAtS,
  });
  Future<List<R11mSleepSession>> getSleepSessions({int limit = 60});
  Future<List<R11mHrRecord>> getHrSamplesInRange(int startS, int endS);
  Future<List<Spo2Sample>> getSpo2SamplesInRange(int startS, int endS);
  Future<List<R11mSportRecord>> getSportIntervalsInRange(int startS, int endS);
  Future<List<BatterySample>> getBatterySamples({int limit = 500});
  Future<List<SyncLogRecord>> getSyncLogs({int limit = 200});
  Future<Map<String, Set<String>>> getActiveTagsByDay();
  Future<List<DailyTagRecord>> getAllTagRecords();
  Future<bool> isFileImported(String filename);
  Future<void> markFileImported(
    String filename,
    int recordCount, {
    int? importedAtS,
  });
  Future<String?> getPref(String key);
  Future<void> setPref(String key, String value);
}

/// Local SQLite database with `INSERT OR IGNORE` deduplication across repeated
/// non-destructive ring syncs and Syncthing `.jsonl` imports.
class LocalDb implements HealthStore {
  LocalDb._(this._db);

  final Database _db;

  static Future<LocalDb> open({String? customPath, bool inMemory = false}) async {
    initSqliteForPlatform();

    final String dbPath;
    if (inMemory) {
      dbPath = inMemoryDatabasePath;
    } else if (customPath != null) {
      dbPath = customPath;
    } else if (!kIsWeb &&
        (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      final supportDir = await getApplicationSupportDirectory();
      if (!await supportDir.exists()) {
        await supportDir.create(recursive: true);
      }
      dbPath = p.join(supportDir.path, 'r11m_health.sqlite');
    } else {
      dbPath = p.join(await getDatabasesPath(), 'r11m_health.sqlite');
    }

    final db = await openDatabase(
      dbPath,
      version: 2,
      onConfigure: (database) async {
        if (!inMemory) {
          await database.rawQuery('PRAGMA journal_mode=WAL');
          await database.rawQuery('PRAGMA busy_timeout=5000');
        }
      },
      onCreate: (database, version) async {
        await database.execute('''
          CREATE TABLE hr_samples (
            timestamp_s INTEGER PRIMARY KEY,
            type INTEGER NOT NULL DEFAULT 0,
            bpm INTEGER NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE spo2_samples (
            timestamp_s INTEGER PRIMARY KEY,
            spo2 INTEGER NOT NULL,
            sbp INTEGER,
            dbp INTEGER
          )
        ''');

        await database.execute('''
          CREATE TABLE sport_intervals (
            start_s INTEGER PRIMARY KEY,
            end_s INTEGER NOT NULL,
            steps INTEGER NOT NULL,
            distance_m INTEGER NOT NULL,
            calories INTEGER NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE sleep_sessions (
            start_s INTEGER PRIMARY KEY,
            end_s INTEGER NOT NULL,
            rem_s INTEGER NOT NULL,
            deep_s INTEGER NOT NULL,
            light_s INTEGER NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE sleep_stages (
            start_s INTEGER PRIMARY KEY,
            session_start_s INTEGER NOT NULL,
            stage_type INTEGER NOT NULL,
            duration_s INTEGER NOT NULL
          )
        ''');
        await database.execute(
          'CREATE INDEX idx_sleep_stages_session ON sleep_stages(session_start_s)',
        );

        await database.execute('''
          CREATE TABLE daily_tags (
            day_key TEXT NOT NULL,
            tag TEXT NOT NULL,
            active INTEGER NOT NULL DEFAULT 1,
            updated_at_s INTEGER NOT NULL,
            PRIMARY KEY (day_key, tag)
          )
        ''');

        await database.execute('''
          CREATE TABLE imported_files (
            filename TEXT PRIMARY KEY,
            imported_at_s INTEGER NOT NULL,
            record_count INTEGER NOT NULL
          )
        ''');

        await database.execute('''
          CREATE TABLE app_prefs (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');

        await _createV2Tables(database);
      },
      onUpgrade: (database, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createV2Tables(database);
        }
      },
    );

    return LocalDb._(db);
  }

  static Future<void> _createV2Tables(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS battery_samples (
        timestamp_s INTEGER PRIMARY KEY,
        battery_pct INTEGER NOT NULL,
        battery_state INTEGER NOT NULL,
        device_id TEXT NOT NULL DEFAULT '',
        source TEXT NOT NULL DEFAULT 'sync'
      )
    ''');

    await database.execute('''
      CREATE TABLE IF NOT EXISTS sync_logs (
        sync_id TEXT PRIMARY KEY,
        timestamp_s INTEGER NOT NULL,
        device_id TEXT NOT NULL,
        firmware_version TEXT,
        battery_pct INTEGER,
        battery_state INTEGER,
        support_hex TEXT,
        sport_b64 TEXT NOT NULL DEFAULT '',
        sleep_b64 TEXT NOT NULL DEFAULT '',
        hr_b64 TEXT NOT NULL DEFAULT '',
        history_all_b64 TEXT NOT NULL DEFAULT '',
        summary_json TEXT NOT NULL
      )
    ''');
  }

  @override
  Future<void> close() => _db.close();

  @override
  Future<SyncInsertStats> insertSyncBundle({
    List<R11mHrRecord> hrSamples = const [],
    List<Spo2Sample> spo2Samples = const [],
    List<R11mSportRecord> sportIntervals = const [],
    List<R11mSleepSession> sleepSessions = const [],
    List<DailyTagRecord> dailyTags = const [],
    List<BatterySample> batterySamples = const [],
    List<SyncLogRecord> syncLogs = const [],
  }) async {
    var hrCount = 0;
    var spo2Count = 0;
    var sportCount = 0;
    var sessionCount = 0;
    var stageCount = 0;
    var batteryCount = 0;
    var syncLogCount = 0;

    await _db.transaction((txn) async {
      final batch = txn.batch();

      for (final hr in hrSamples) {
        if (hr.bpm <= 0) continue;
        batch.insert(
          'hr_samples',
          {
            'timestamp_s': hr.timestampS,
            'type': hr.type,
            'bpm': hr.bpm,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        hrCount++;
      }

      for (final sp in spo2Samples) {
        final hasBp = (sp.sbp ?? 0) > 0 && (sp.dbp ?? 0) > 0;
        if (sp.spo2 <= 0 && !hasBp) continue;
        batch.insert(
          'spo2_samples',
          {
            'timestamp_s': sp.timestampS,
            'spo2': sp.spo2,
            'sbp': sp.sbp,
            'dbp': sp.dbp,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        spo2Count++;
      }

      for (final sport in sportIntervals) {
        batch.rawInsert(
          '''
          INSERT INTO sport_intervals (start_s, end_s, steps, distance_m, calories)
          VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(start_s) DO UPDATE SET
            end_s = MAX(end_s, excluded.end_s),
            steps = MAX(steps, excluded.steps),
            distance_m = MAX(distance_m, excluded.distance_m),
            calories = MAX(calories, excluded.calories)
          ''',
          [
            sport.startS,
            sport.endS,
            sport.steps,
            sport.distanceM,
            sport.calories,
          ],
        );
        sportCount++;
      }

      for (final sleep in sleepSessions) {
        batch.insert(
          'sleep_sessions',
          {
            'start_s': sleep.startS,
            'end_s': sleep.endS,
            'rem_s': sleep.remS,
            'deep_s': sleep.deepS,
            'light_s': sleep.lightS,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        sessionCount++;

        for (final stage in sleep.stages) {
          batch.insert(
            'sleep_stages',
            {
              'start_s': stage.startS,
              'session_start_s': sleep.startS,
              'stage_type': stage.stageType,
              'duration_s': stage.durationS,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          stageCount++;
        }
      }

      for (final b in batterySamples) {
        batch.insert(
          'battery_samples',
          {
            'timestamp_s': b.timestampS,
            'battery_pct': b.batteryPct.clamp(0, 100),
            'battery_state': b.batteryState,
            'device_id': b.deviceId,
            'source': b.source,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        batteryCount++;
      }

      for (final log in syncLogs) {
        batch.insert(
          'sync_logs',
          {
            'sync_id': log.syncId,
            'timestamp_s': log.timestampS,
            'device_id': log.deviceId,
            'firmware_version': log.firmwareVersion,
            'battery_pct': log.batteryPct,
            'battery_state': log.batteryState,
            'support_hex': log.supportHex,
            'sport_b64': log.sportB64,
            'sleep_b64': log.sleepB64,
            'hr_b64': log.hrB64,
            'history_all_b64': log.historyAllB64,
            'summary_json': log.summaryJson,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        syncLogCount++;
      }

      await batch.commit(noResult: true);

      for (final tag in dailyTags) {
        await _upsertTagTxn(txn, tag);
      }
    });

    return SyncInsertStats(
      hrCount: hrCount,
      spo2Count: spo2Count,
      sportCount: sportCount,
      sleepSessionCount: sessionCount,
      sleepStageCount: stageCount,
      batteryCount: batteryCount,
      syncLogCount: syncLogCount,
    );
  }

  Future<void> _upsertTagTxn(Transaction txn, DailyTagRecord record) async {
    final existing = await txn.query(
      'daily_tags',
      columns: ['updated_at_s'],
      where: 'day_key = ? AND tag = ?',
      whereArgs: [record.dayKey, record.tag],
      limit: 1,
    );
    if (existing.isEmpty) {
      await txn.insert(
        'daily_tags',
        {
          'day_key': record.dayKey,
          'tag': record.tag,
          'active': record.active ? 1 : 0,
          'updated_at_s': record.updatedAtS,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      return;
    }
    final existingUpdated = existing.first['updated_at_s'] as int;
    if (record.updatedAtS > existingUpdated) {
      await txn.update(
        'daily_tags',
        {
          'active': record.active ? 1 : 0,
          'updated_at_s': record.updatedAtS,
        },
        where: 'day_key = ? AND tag = ?',
        whereArgs: [record.dayKey, record.tag],
      );
    }
  }

  @override
  Future<void> setDailyTag({
    required String dayKey,
    required String tag,
    required bool active,
    int? updatedAtS,
  }) async {
    final ts = updatedAtS ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await _db.transaction((txn) async {
      await _upsertTagTxn(
        txn,
        DailyTagRecord(
          dayKey: dayKey,
          tag: tag,
          active: active,
          updatedAtS: ts,
        ),
      );
    });
  }

  @override
  Future<List<R11mSleepSession>> getSleepSessions({int limit = 60}) async {
    final sessionRows = await _db.query(
      'sleep_sessions',
      orderBy: 'start_s ASC',
      limit: limit,
    );
    if (sessionRows.isEmpty) return const [];

    final sessions = <R11mSleepSession>[];
    for (final row in sessionRows) {
      final startS = row['start_s'] as int;
      final stageRows = await _db.query(
        'sleep_stages',
        where: 'session_start_s = ?',
        whereArgs: [startS],
        orderBy: 'start_s ASC',
      );
      final stages = stageRows
          .map(
            (s) => R11mSleepStage(
              stageType: s['stage_type'] as int,
              startS: s['start_s'] as int,
              durationS: s['duration_s'] as int,
            ),
          )
          .toList();

      sessions.add(
        R11mSleepSession(
          startS: startS,
          endS: row['end_s'] as int,
          remS: row['rem_s'] as int,
          deepS: row['deep_s'] as int,
          lightS: row['light_s'] as int,
          stages: stages,
        ),
      );
    }
    return sessions;
  }

  @override
  Future<List<R11mHrRecord>> getHrSamplesInRange(int startS, int endS) async {
    final rows = await _db.query(
      'hr_samples',
      where: 'timestamp_s >= ? AND timestamp_s <= ?',
      whereArgs: [startS, endS],
      orderBy: 'timestamp_s ASC',
    );
    return rows
        .map(
          (r) => R11mHrRecord(
            timestampS: r['timestamp_s'] as int,
            type: r['type'] as int,
            bpm: r['bpm'] as int,
          ),
        )
        .toList();
  }

  @override
  Future<List<Spo2Sample>> getSpo2SamplesInRange(int startS, int endS) async {
    final rows = await _db.query(
      'spo2_samples',
      where: 'timestamp_s >= ? AND timestamp_s <= ?',
      whereArgs: [startS, endS],
      orderBy: 'timestamp_s ASC',
    );
    return rows
        .map(
          (r) => Spo2Sample(
            timestampS: r['timestamp_s'] as int,
            spo2: r['spo2'] as int,
            sbp: r['sbp'] as int?,
            dbp: r['dbp'] as int?,
          ),
        )
        .toList();
  }

  @override
  Future<List<R11mSportRecord>> getSportIntervalsInRange(
    int startS,
    int endS,
  ) async {
    final rows = await _db.query(
      'sport_intervals',
      where: 'start_s >= ? AND start_s <= ?',
      whereArgs: [startS, endS],
      orderBy: 'start_s ASC',
    );
    return rows
        .map(
          (r) => R11mSportRecord(
            startS: r['start_s'] as int,
            endS: r['end_s'] as int,
            steps: r['steps'] as int,
            distanceM: r['distance_m'] as int,
            calories: r['calories'] as int,
          ),
        )
        .toList();
  }

  @override
  Future<List<BatterySample>> getBatterySamples({int limit = 500}) async {
    final rows = await _db.query(
      'battery_samples',
      orderBy: 'timestamp_s DESC',
      limit: limit,
    );
    return rows.reversed
        .map(
          (r) => BatterySample(
            timestampS: r['timestamp_s'] as int,
            batteryPct: r['battery_pct'] as int,
            batteryState: r['battery_state'] as int,
            deviceId: (r['device_id'] as String?) ?? '',
            source: (r['source'] as String?) ?? 'sync',
          ),
        )
        .toList();
  }

  @override
  Future<List<SyncLogRecord>> getSyncLogs({int limit = 200}) async {
    final rows = await _db.query(
      'sync_logs',
      orderBy: 'timestamp_s DESC',
      limit: limit,
    );
    return rows
        .map(
          (r) => SyncLogRecord(
            syncId: r['sync_id'] as String,
            timestampS: r['timestamp_s'] as int,
            deviceId: r['device_id'] as String,
            firmwareVersion: r['firmware_version'] as String?,
            batteryPct: r['battery_pct'] as int?,
            batteryState: r['battery_state'] as int?,
            supportHex: r['support_hex'] as String?,
            sportB64: (r['sport_b64'] as String?) ?? '',
            sleepB64: (r['sleep_b64'] as String?) ?? '',
            hrB64: (r['hr_b64'] as String?) ?? '',
            historyAllB64: (r['history_all_b64'] as String?) ?? '',
            summaryJson: r['summary_json'] as String,
          ),
        )
        .toList();
  }

  @override
  Future<Map<String, Set<String>>> getActiveTagsByDay() async {
    final rows = await _db.query('daily_tags', where: 'active = 1');
    final map = <String, Set<String>>{};
    for (final row in rows) {
      final dayKey = row['day_key'] as String;
      final tag = row['tag'] as String;
      map.putIfAbsent(dayKey, () => <String>{}).add(tag);
    }
    return map;
  }

  @override
  Future<List<DailyTagRecord>> getAllTagRecords() async {
    final rows = await _db.query('daily_tags');
    return rows
        .map(
          (r) => DailyTagRecord(
            dayKey: r['day_key'] as String,
            tag: r['tag'] as String,
            active: (r['active'] as int) == 1,
            updatedAtS: r['updated_at_s'] as int,
          ),
        )
        .toList();
  }

  @override
  Future<bool> isFileImported(String filename) async {
    final rows = await _db.query(
      'imported_files',
      columns: ['filename'],
      where: 'filename = ?',
      whereArgs: [filename],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  @override
  Future<void> markFileImported(
    String filename,
    int recordCount, {
    int? importedAtS,
  }) async {
    final ts = importedAtS ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await _db.insert(
      'imported_files',
      {
        'filename': filename,
        'imported_at_s': ts,
        'record_count': recordCount,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  @override
  Future<String?> getPref(String key) async {
    final rows = await _db.query(
      'app_prefs',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  @override
  Future<void> setPref(String key, String value) async {
    await _db.insert(
      'app_prefs',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Removes legacy synthetic `1800s` sport rows that were synthesized from
  /// cumulative `HistoryAll` (`05 18`) snapshots on days with real `05 11` data.
  Future<int> removeSyntheticHistoryAllSport(Iterable<int> startSeconds) async {
    final ids = startSeconds.toSet().toList();
    if (ids.isEmpty) return 0;
    var removed = 0;
    const chunkSize = 100;
    for (var i = 0; i < ids.length; i += chunkSize) {
      final chunk = ids.skip(i).take(chunkSize).toList();
      final placeholders = List.filled(chunk.length, '?').join(',');
      removed += await _db.delete(
        'sport_intervals',
        where: 'start_s IN ($placeholders) AND (end_s - start_s) = 1800',
        whereArgs: chunk,
      );
    }
    return removed;
  }
}
