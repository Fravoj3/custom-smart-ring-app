import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:r11m_health/analytics/baselines.dart';
import 'package:r11m_health/analytics/battery_estimator.dart';
import 'package:r11m_health/analytics/wellness_metrics.dart';
import 'package:r11m_health/ble/r11m_client.dart';
import 'package:r11m_health/ble/r11m_protocol.dart';
import 'package:r11m_health/data/app_settings.dart';
import 'package:r11m_health/data/lan_sync.dart';
import 'package:r11m_health/data/local_db.dart';
import 'package:r11m_health/data/syncthing_io.dart';
import 'package:r11m_health/state/app_state.dart';
import 'package:universal_ble/universal_ble.dart';

Uint8List _u16(int v) => Uint8List.fromList([v & 0xFF, (v >> 8) & 0xFF]);
Uint8List _u32(int v) => Uint8List.fromList([
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ]);

class _MockBleTransport implements R11mBleTransport {
  final _cmdStream = StreamController<Uint8List>.broadcast();
  final _liveStream = StreamController<Uint8List>.broadcast();
  final _wechatStream = StreamController<Uint8List>.broadcast();
  final _connStream = StreamController<bool>.broadcast();
  final List<Uint8List> writtenFrames = [];
  final Map<int, Uint8List> bucketData = {};

  @override
  Future<void> requestPermissions() async {}

  @override
  Stream<BleDevice> get scanStream => const Stream.empty();

  @override
  Future<void> startScan() async {}

  @override
  Future<void> stopScan() async {}

  @override
  Stream<bool> connectionStream(String deviceId) => _connStream.stream;

  @override
  Future<void> connect(String deviceId) async {}

  @override
  Future<void> disconnect(String deviceId) async {}

  @override
  Future<List<R11mDiscoveredService>> discoverServices(String deviceId) async =>
      const [
        R11mDiscoveredService(
          uuid: R11mUuids.service,
          characteristics: [
            R11mDiscoveredCharacteristic(
              uuid: R11mUuids.commandChar,
              write: true,
              writeWithoutResponse: true,
              notify: true,
            ),
            R11mDiscoveredCharacteristic(
              uuid: R11mUuids.liveDataChar,
              notify: true,
            ),
          ],
        ),
        R11mDiscoveredService(
          uuid: R11mUuids.wechatSportService,
          characteristics: [
            R11mDiscoveredCharacteristic(
              uuid: R11mUuids.wechatStepChar,
              read: true,
              notify: true,
            ),
          ],
        ),
      ];

  @override
  Future<Uint8List> readCharacteristic(
    String deviceId,
    String serviceId,
    String characteristicId,
  ) async {
    if (characteristicId == R11mUuids.wechatStepChar) {
      return Uint8List.fromList([0x07, 0xf6, 0x08, 0x00, 0x75, 0x06, 0x00, 0x86, 0x00, 0x00]);
    }
    return Uint8List(0);
  }

  @override
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicId,
  ) {
    if (characteristicId == R11mUuids.commandChar) return _cmdStream.stream;
    if (characteristicId == R11mUuids.wechatStepChar) {
      return _wechatStream.stream;
    }
    return _liveStream.stream;
  }

  @override
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceId,
    String characteristicId,
  ) async {}

  @override
  Future<void> subscribeIndications(
    String deviceId,
    String serviceId,
    String characteristicId,
  ) async {}

  @override
  Future<void> unsubscribe(
    String deviceId,
    String serviceId,
    String characteristicId,
  ) async {}

  @override
  Future<void> requestHighPriority(String deviceId) async {}

  @override
  Future<void> requestBalancedPriority(String deviceId) async {}

  @override
  Future<void> writeWithResponse(
    String deviceId,
    String serviceId,
    String characteristicId,
    Uint8List value,
  ) =>
      writeWithoutResponse(deviceId, serviceId, characteristicId, value);

  @override
  Future<void> writeWithoutResponse(
    String deviceId,
    String serviceId,
    String characteristicId,
    Uint8List value,
  ) async {
    assert(characteristicId == R11mUuids.commandChar);
    writtenFrames.add(value);
    final req = decodeR11mFrame(value);

    // Ensure no destructive delete commands are ever written.
    expect(
      req.group == R11mOpcodes.groupHistory &&
          req.cmd >= 0x40 &&
          req.cmd <= 0x44,
      isFalse,
    );

    if (req.group == R11mOpcodes.groupInfo &&
        req.cmd == R11mOpcodes.cmdDeviceInfo) {
      _cmdStream.add(
        buildR11mFrame(0x02, 0x00, [163, 0, 18, 2, 0, 88, 1, 0]),
      );
      return;
    }

    if (req.group == R11mOpcodes.groupInfo &&
        req.cmd == R11mOpcodes.cmdSupportFunction) {
      _cmdStream.add(
        buildR11mFrame(0x02, 0x01, List<int>.filled(22, 0)),
      );
      return;
    }

    if (req.group == R11mOpcodes.groupSetting &&
        req.cmd == R11mOpcodes.cmdSetTime) {
      _cmdStream.add(buildR11mFrame(0x01, 0x00, [0x00]));
      return;
    }

    if (req.group == R11mOpcodes.groupSetting &&
        req.cmd == R11mOpcodes.cmdSetAutoMonitor) {
      _cmdStream.add(buildR11mFrame(0x01, 0x0C, [0x00]));
      return;
    }

    if (req.group == R11mOpcodes.groupControl &&
        req.cmd == R11mOpcodes.cmdRealData) {
      _cmdStream.add(buildR11mFrame(0x03, 0x09, [0x00]));
      return;
    }

    if (req.group == R11mOpcodes.groupInfo &&
        req.cmd == R11mOpcodes.cmdNowStep) {
      _cmdStream.add(buildR11mFrame(0x02, 0x0C, [
        0xf6, 0x08, 0x00, 0x86, 0x00, 0x75, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
      ]));
      return;
    }

    if (req.group == R11mOpcodes.groupHistory &&
        req.cmd != R11mOpcodes.cmdHistorySyncEnd) {
      final data = bucketData[req.cmd];
      if (data == null || data.isEmpty) {
        _cmdStream.add(buildR11mFrame(0x05, req.cmd, [0x00, 0x00]));
        return;
      }

      final dataCmd = switch (req.cmd) {
        R11mOpcodes.cmdQuerySport => R11mOpcodes.cmdDataSport,
        R11mOpcodes.cmdQuerySleep => R11mOpcodes.cmdDataSleep,
        R11mOpcodes.cmdQueryHr => R11mOpcodes.cmdDataHr,
        R11mOpcodes.cmdQueryHistoryAll => R11mOpcodes.cmdDataHistoryAll,
        _ => 0x10,
      };

      _cmdStream.add(
        buildR11mFrame(0x05, req.cmd, [
          ..._u16(1),
          ..._u32(1),
          ..._u32(data.length),
        ]),
      );
      _cmdStream.add(buildR11mFrame(0x05, dataCmd, data));
      final crc = crc16CcittFalse(data);
      _cmdStream.add(
        buildR11mFrame(0x05, R11mOpcodes.cmdHistorySyncEnd, [
          ..._u16(1),
          ..._u16(data.length),
          ..._u16(crc),
        ]),
      );
    }
  }

  Future<void> dispose() async {
    await _cmdStream.close();
    await _liveStream.close();
    await _wechatStream.close();
    await _connStream.close();
  }
}

void main() {
  group('BaselineAnalytics', () {
    List<R11mSleepSession> buildSessions(int count, DateTime startDay) {
      final out = <R11mSleepSession>[];
      for (var i = 0; i < count; i++) {
        final bed = startDay.add(Duration(days: i));
        final startS = localDateTimeToRingSeconds(
          DateTime(bed.year, bed.month, bed.day, 23, 0),
        );
        final endS = startS + 7 * 3600 + 30 * 60;
        out.add(
          R11mSleepSession(
            startS: startS,
            endS: endS,
            remS: 90 * 60,
            deepS: 80 * 60,
            lightS: 260 * 60,
            stages: [
              R11mSleepStage(
                stageType: SleepStageCode.deep.code,
                startS: startS + 1800,
                durationS: 4800,
              ),
            ],
          ),
        );
      }
      return out;
    }

    List<R11mHrRecord> buildOvernightHr(
      List<R11mSleepSession> sessions,
      List<int> nadirsBpm,
    ) {
      final out = <R11mHrRecord>[];
      for (var i = 0; i < sessions.length; i++) {
        final s = sessions[i];
        final nadir = nadirsBpm[i];
        // 15-min samples across 7.5 hours; lowest hammock valley in hours 2..4.
        for (var min = 0; min <= 450; min += 15) {
          final ts = s.startS + min * 60;
          final bpm = (min >= 150 && min <= 240)
              ? nadir
              : nadir + (min < 150 ? 6 : 4);
          out.add(R11mHrRecord(timestampS: ts, type: 1, bpm: bpm));
        }
      }
      return out;
    }

    test('computes nocturnal resting HR & hammock nadir timing', () {
      final sessions = buildSessions(1, DateTime(2026, 11, 1));
      final hrs = buildOvernightHr(sessions, [53]);
      final summary = BaselineAnalytics.computeNocturnalHr(
        session: sessions.first,
        hrSamples: hrs,
      );
      expect(summary, isNotNull);
      expect(summary!.restingHr, closeTo(53.0, 0.01));
      expect(summary.nadirFraction, inInclusiveRange(0.30, 0.55));
    });

    test('shows cold-start Learning baseline (Day X/14) until 14 untagged nights', () {
      final sessions = buildSessions(10, DateTime(2026, 11, 1));
      final hrs = buildOvernightHr(sessions, List.filled(10, 54));
      final eval = BaselineAnalytics.evaluate(
        sessions: sessions,
        hrSamples: hrs,
        spo2Samples: const [],
        tagsByDay: const {},
      );
      expect(eval.status, BaselineStatus.learning);
      expect(eval.headline, 'Learning baseline (Day 10/14)');
    });

    test('excludes tagged nights from healthy baseline updates', () {
      final sessions = buildSessions(14, DateTime(2026, 11, 1));
      final hrs = buildOvernightHr(sessions, [
        ...List.filled(13, 54),
        68, // Night 14 tagged Alcohol -> excluded!
      ]);
      final day14Key = wakeDayKeyForSession(sessions.last);
      final eval = BaselineAnalytics.evaluate(
        sessions: sessions,
        hrSamples: hrs,
        spo2Samples: const [],
        tagsByDay: {
          day14Key: {'Alcohol'},
        },
      );
      expect(eval.untaggedNightsCount, 13);
      expect(eval.status, BaselineStatus.learning);
      expect(eval.headline, 'Learning baseline (Day 13/14)');
    });

    test('triggers Illness Watch on 2 consecutive nights with z > 1.5', () {
      final sessions = buildSessions(18, DateTime(2026, 11, 1));
      final hrs = buildOvernightHr(sessions, [
        53, 54, 55, 53, 54, 55, 54, 53, 55, 54, 53, 54, 55, 54, 53, 54,
        61, // Night 17 elevated
        62, // Night 18 elevated (2nd consecutive)
      ]);
      final eval = BaselineAnalytics.evaluate(
        sessions: sessions,
        hrSamples: hrs,
        spo2Samples: const [],
        tagsByDay: const {},
      );
      expect(eval.status, BaselineStatus.illnessWatch);
      expect(eval.headline, 'Elevated Strain / Early Illness Watch');
      expect(eval.latestNight?.zScore, greaterThan(1.5));
    });

    test('triggers Illness Watch on 1 night z > 2.5 paired with SpO2 drop', () {
      final sessions = buildSessions(16, DateTime(2026, 11, 1));
      final hrs = buildOvernightHr(sessions, [
        53, 54, 55, 53, 54, 55, 54, 53, 55, 54, 53, 54, 55, 54, 53,
        65, // Sharp single-night spike (z > 2.5)
      ]);
      final spo2 = <Spo2Sample>[
        for (var i = 0; i < 15; i++)
          Spo2Sample(timestampS: sessions[i].startS + 3600, spo2: 98),
        Spo2Sample(timestampS: sessions.last.startS + 3600, spo2: 94),
      ];
      final eval = BaselineAnalytics.evaluate(
        sessions: sessions,
        hrSamples: hrs,
        spo2Samples: spo2,
        tagsByDay: const {},
      );
      expect(eval.status, BaselineStatus.illnessWatch);
    });
  });

  group('LocalDb + SyncthingIo + R11mClient', () {
    test('LocalDb deduplicates via INSERT OR IGNORE and SyncthingIo imports once', () async {
      final db = await LocalDb.open(inMemory: true);
      final tempDir = await Directory.systemTemp.createTemp('r11m_sync_test_');
      try {
        final ts = localDateTimeToRingSeconds(DateTime(2026, 11, 28, 3, 0));
        final hr = [R11mHrRecord(timestampS: ts, type: 1, bpm: 55)];
        final sport = [
          R11mSportRecord(
            startS: ts,
            endS: ts + 900,
            steps: 500,
            distanceM: 380,
            calories: 21,
          ),
        ];

        final file = await SyncthingIo.exportBatch(
          syncDir: tempDir,
          deviceId: 'R11M_B382',
          hrSamples: hr,
          sportIntervals: sport,
          timestamp: DateTime(2026, 11, 28, 9, 0, 0),
        );
        expect(file, isNotNull);
        expect(file!.path.endsWith('.jsonl'), isTrue);

        final firstImport =
            await SyncthingIo.importUnseenFiles(syncDir: tempDir, db: db);
        expect(firstImport.filesImported, 1);

        // Second pass skips already-imported file.
        final secondImport =
            await SyncthingIo.importUnseenFiles(syncDir: tempDir, db: db);
        expect(secondImport.filesImported, 0);

        // Re-inserting same records directly into SQLite is harmlessly deduplicated.
        await db.insertSyncBundle(hrSamples: hr, sportIntervals: sport);
        final rows = await db.getHrSamplesInRange(ts - 10, ts + 10);
        expect(rows.length, 1);
        expect(rows.first.bpm, 55);
      } finally {
        await db.close();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    });

    test('R11mClient performs non-destructive 3-step Group 05 sync with CRC ack', () async {
      final transport = _MockBleTransport();
      final ts = localDateTimeToRingSeconds(DateTime(2026, 11, 28, 4, 0));
      transport.bucketData[R11mOpcodes.cmdQueryHr] = Uint8List.fromList([
        ..._u32(ts),
        1,
        52,
      ]);

      final client = R11mClient(transport: transport);
      await client.connect('ca:50:2d:0b:b3:82');
      expect(client.hasWechatStepStream, isTrue);
      final liveSteps = await client.startLiveSteps();
      expect(liveSteps?.steps, 2294);
      expect(liveSteps?.distanceM, 1653);
      expect(liveSteps?.calories, 134);
      await client.stopLiveSteps();
      final res = await client.syncAll(syncClock: true);

      expect(res.deviceInfo?.deviceId, 163);
      expect(res.deviceInfo?.batteryPct, 88);
      expect(res.hrRecords.length, 1);
      expect(res.hrRecords.first.bpm, 52);

      // Verify 05 80 [0x00] ACK was sent and no delete opcodes were sent.
      final ackFrames = transport.writtenFrames
          .map(decodeR11mFrame)
          .where(
            (f) =>
                f.group == R11mOpcodes.groupHistory &&
                f.cmd == R11mOpcodes.cmdHistorySyncEnd,
          )
          .toList();
      expect(ackFrames.length, 1);
      expect(ackFrames.first.payload, [0x00]);

      await client.dispose();
      await transport.dispose();
    });

    test('AppSettings serializes calibration/display prefs and AppState remembers device', () async {
      const original = AppSettings(
        displayMode: DisplayModePref.desktop,
        autoConnect: true,
        savedDeviceId: 'ca:50:2d:0b:b3:82',
        savedDeviceName: 'R11M B382',
        backgroundSyncEnabled: true,
        backgroundSyncMinutes: 15,
        hrOffsetBpm: -2,
        spo2OffsetPct: 1,
        sbpOffset: -5,
        dbpOffset: 3,
        strainZThreshold: 1.8,
      );
      final roundTrip = AppSettings.fromJsonString(original.encode());
      expect(roundTrip.displayMode, DisplayModePref.desktop);
      expect(roundTrip.savedDeviceId, 'ca:50:2d:0b:b3:82');
      expect(roundTrip.hrOffsetBpm, -2);
      expect(roundTrip.sbpOffset, -5);
      expect(roundTrip.backgroundSyncMinutes, 15);

      final db = await LocalDb.open(inMemory: true);
      final transport = _MockBleTransport();
      final client = R11mClient(transport: transport);
      final state = AppState(db: db, client: client);
      await state.init(
        enableSyncthingOnLaunch: false,
        enableAutoConnect: false,
        enableBackgroundSyncTimer: false,
        enableLanSync: false,
      );

      await state.connectToDevice(
        BleDevice(deviceId: 'ca:50:2d:0b:b3:82', name: 'R11M B382'),
      );
      expect(state.settings.savedDeviceId, 'ca:50:2d:0b:b3:82');
      expect(state.settings.savedDeviceName, 'R11M B382');

      await state.updateSettings(
        state.settings.copyWith(hrOffsetBpm: 3, spo2OffsetPct: -1),
      );
      expect(state.calibrateHr(60), 63);
      expect(state.calibrateSpo2(98), 97);

      state.dispose();
      await transport.dispose();
    });

    test('LanSyncService pairs via PIN in Settings and syncs bidirectionally over LAN', () async {
      final computerDb = await LocalDb.open(inMemory: true);
      final phoneDb = await LocalDb.open(inMemory: true);

      final ts1 = localDateTimeToRingSeconds(DateTime(2026, 11, 28, 3, 0));
      final ts2 = localDateTimeToRingSeconds(DateTime(2026, 11, 28, 14, 0));

      await computerDb.insertSyncBundle(
        hrSamples: [R11mHrRecord(timestampS: ts1, type: 1, bpm: 54)],
        dailyTags: [
          const DailyTagRecord(
            dayKey: '2026-11-28',
            tag: 'Hard Workout',
            active: true,
            updatedAtS: 1000,
          ),
        ],
      );
      await phoneDb.insertSyncBundle(
        hrSamples: [R11mHrRecord(timestampS: ts2, type: 0, bpm: 78)],
        sportIntervals: [
          R11mSportRecord(
            startS: ts2,
            endS: ts2 + 1800,
            steps: 2100,
            distanceM: 1550,
            calories: 86,
          ),
        ],
      );

      LanPairResult? serverRecordedInitiator;
      final server = LanSyncService(
        db: computerDb,
        deviceName: 'Fedora-Desktop',
        pairPin: '654321',
        authToken: 'secret-token-xyz',
        onPeerPaired: (peer) async {
          serverRecordedInitiator = peer;
        },
      );
      await server.start(port: 0);

      try {
        final peerUrl = 'http://127.0.0.1:${server.boundPort}';

        // Wrong PIN rejected.
        await expectLater(
          () => LanSyncService.pairWithPeer(hostOrUrl: peerUrl, pin: '000000'),
          throwsStateError,
        );

        // Correct PIN pairs mutually and returns peer token.
        final paired = await LanSyncService.pairWithPeer(
          hostOrUrl: peerUrl,
          pin: '654321',
          initiatorName: 'Android-Phone',
          initiatorUrl: 'http://192.168.1.50:48231',
          initiatorToken: 'phone-token-abc',
        );
        expect(paired.peerName, 'Fedora-Desktop');
        expect(paired.authToken, 'secret-token-xyz');
        expect(serverRecordedInitiator?.peerName, 'Android-Phone');
        expect(serverRecordedInitiator?.authToken, 'phone-token-abc');

        // Phone syncs bidirectionally with Computer.
        final syncRes = await LanSyncService.syncBidirectional(
          db: phoneDb,
          peerUrl: paired.peerUrl,
          peerToken: paired.authToken,
          peerName: paired.peerName,
        );
        expect(syncRes.pulledRecords, greaterThanOrEqualTo(2));
        expect(syncRes.pushedRecords, greaterThanOrEqualTo(2));

        // Phone now has Computer's nocturnal HR + tag.
        final phoneHrs = await phoneDb.getHrSamplesInRange(0, 0x7FFFFFFF);
        expect(phoneHrs.map((e) => e.bpm), containsAll([54, 78]));
        final phoneTags = await phoneDb.getActiveTagsByDay();
        expect(phoneTags['2026-11-28'], contains('Hard Workout'));

        // Computer now has Phone's daytime HR + sport interval.
        final compHrs = await computerDb.getHrSamplesInRange(0, 0x7FFFFFFF);
        expect(compHrs.map((e) => e.bpm), containsAll([54, 78]));
        final compSports =
            await computerDb.getSportIntervalsInRange(0, 0x7FFFFFFF);
        expect(compSports.length, 1);
        expect(compSports.first.steps, 2100);
      } finally {
        await server.stop();
        await computerDb.close();
        await phoneDb.close();
      }
    });

    test('computes walking speed, speed-adjusted calories, and syncs battery/raw logs', () async {
      final tempDir = await Directory.systemTemp.createTemp('r11m_bat_test_');
      final db = await LocalDb.open(customPath: '${tempDir.path}/main.sqlite');
      try {
        final now = DateTime.now();
        final startS = localDateTimeToRingSeconds(
          DateTime(now.year, now.month, now.day, 12, 0),
        );
        // 30 min brisk walk: 3000 steps, 2400 m -> 4.8 km/h.
        final walk = R11mSportRecord(
          startS: startS,
          endS: startS + 1800,
          steps: 3000,
          distanceM: 2400,
          calories: 80,
        );
        final bat = BatterySample(
          timestampS: startS,
          batteryPct: 81,
          batteryState: 0,
          deviceId: 'R11M_B382',
          source: 'sync',
        );
        final rawLog = SyncLogRecord(
          syncId: '${startS}_R11M_B382',
          timestampS: startS,
          deviceId: 'R11M_B382',
          firmwareVersion: '2.18',
          batteryPct: 81,
          batteryState: 0,
          supportHex: '010203',
          sportB64: 'AQID',
          summaryJson: '{"sport_count":1}',
        );

        await db.insertSyncBundle(
          sportIntervals: [walk],
          batterySamples: [bat],
          syncLogs: [rawLog],
        );

        await SyncthingIo.exportBatch(
          syncDir: tempDir,
          deviceId: 'R11M_B382',
          sportIntervals: [walk],
          batterySamples: [bat],
          syncLogs: [rawLog],
        );
        final dbCopy =
            await LocalDb.open(customPath: '${tempDir.path}/copy.sqlite');
        final imported =
            await SyncthingIo.importUnseenFiles(syncDir: tempDir, db: dbCopy);
        expect(imported.filesImported, 1);
        expect((await dbCopy.getBatterySamples()).first.batteryPct, 81);
        expect((await dbCopy.getSyncLogs()).first.sportB64, 'AQID');
        await dbCopy.close();

        final state = AppState(db: db);
        await state.init(
          enableSyncthingOnLaunch: false,
          enableAutoConnect: false,
          enableBackgroundSyncTimer: false,
          enableLanSync: false,
        );
        await state.setDemoMode(false);
        expect(state.todayAvgSpeedKmh, closeTo(4.8, 0.05));
        expect(state.todayCalories, greaterThan(100));
        expect(state.batterySamples.length, 1);
        expect(state.syncLogsCount, 1);
        state.dispose();
      } finally {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    });

    test('adds live fea1 step delta onto higher synced SQLite step count', () async {
      final tempDir = await Directory.systemTemp.createTemp('r11m_delta_test_');
      final db = await LocalDb.open(customPath: '${tempDir.path}/delta.sqlite');
      final transport = _MockBleTransport();
      final client = R11mClient(transport: transport);
      try {
        final now = DateTime.now();
        final startS = localDateTimeToRingSeconds(
          DateTime(now.year, now.month, now.day, 10, 0),
        );
        await db.insertSyncBundle(
          sportIntervals: [
            R11mSportRecord(
              startS: startS,
              endS: startS + 1800,
              steps: 742,
              distanceM: 540,
              calories: 32,
            ),
          ],
        );

        final state = AppState(db: db, client: client);
        await state.init(
          enableSyncthingOnLaunch: false,
          enableAutoConnect: false,
          enableBackgroundSyncTimer: false,
          enableLanSync: false,
        );
        await state.setDemoMode(false);
        expect(state.todaySteps, 742);

        await client.connect('ca:50:2d:0b:b3:82');
        await client.startLiveSteps();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // Baseline 411 (< 742 synced), then +74 steps -> 485 total on fea1.
        transport._wechatStream.add(
          Uint8List.fromList([0x07, 0x9b, 0x01, 0x00, 0x28, 0x01, 0x00, 0x18, 0x00, 0x00]),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(state.todaySteps, 742);

        transport._wechatStream.add(
          Uint8List.fromList([0x07, 0xe5, 0x01, 0x00, 0x68, 0x01, 0x00, 0x1d, 0x00, 0x00]),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(state.todaySteps, 816);

        state.dispose();
        await transport.dispose();
      } finally {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      }
    });

    test(
      'combinedSportRecords avoids double-counting 05:18 cumulative snapshots',
      () {
        final day1Start = localDateTimeToRingSeconds(DateTime(2026, 11, 28, 10));
        final day2Start = localDateTimeToRingSeconds(DateTime(2026, 11, 27, 10));
        final result = R11mSyncResult(
          sportRecords: [
            R11mSportRecord(
              startS: day1Start,
              endS: day1Start + 900,
              steps: 150,
              distanceM: 110,
              calories: 6,
            ),
          ],
          sleepSessions: const [],
          hrRecords: const [],
          historyAllRecords: [
            // Same day as 05:11 -> must NOT be added again.
            R11mHistoryAllRecord(
              startS: day1Start + 3600,
              steps: 606,
              hr: 72,
              sbp: 118,
              dbp: 76,
              spo2: 98,
            ),
            // Separate day with no 05:11 -> takes deltas 200 and (606-200)=406.
            R11mHistoryAllRecord(
              startS: day2Start,
              steps: 200,
              hr: 70,
              sbp: 115,
              dbp: 75,
              spo2: 98,
            ),
            R11mHistoryAllRecord(
              startS: day2Start + 1800,
              steps: 606,
              hr: 74,
              sbp: 118,
              dbp: 76,
              spo2: 98,
            ),
          ],
        );

        final combined = result.combinedSportRecords;
        final day1Steps = combined
            .where((r) => ringSecondsToLocalDateTime(r.startS).day == 28)
            .fold<int>(0, (s, r) => s + r.steps);
        final day2Steps = combined
            .where((r) => ringSecondsToLocalDateTime(r.startS).day == 27)
            .fold<int>(0, (s, r) => s + r.steps);

        expect(day1Steps, 150);
        expect(day2Steps, 606);
      },
    );

    test(
      'estimateRemainingBatteryTime models non-linear discharge curve',
      () {
        final t0 = localDateTimeToRingSeconds(DateTime(2026, 11, 26, 10));
        final samples = [
          BatterySample(
            timestampS: t0,
            batteryPct: 80,
            batteryState: 0,
            deviceId: 'r11m',
            source: 'sync',
          ),
          BatterySample(
            timestampS: t0 + 24 * 3600,
            batteryPct: 60,
            batteryState: 0,
            deviceId: 'r11m',
            source: 'sync',
          ),
          BatterySample(
            timestampS: t0 + 48 * 3600,
            batteryPct: 40,
            batteryState: 0,
            deviceId: 'r11m',
            source: 'sync',
          ),
        ];
        final midEst = estimateRemainingBatteryTime(samples);
        expect(midEst.remaining, isNotNull);
        expect(midEst.isCharging, isFalse);

        // At 20% (bottom voltage knee), remaining hours should be less than
        // half of remaining hours at 40% due to non-linear drop below 25%.
        final lowEst = estimateRemainingBatteryTime([
          ...samples,
          BatterySample(
            timestampS: t0 + 72 * 3600,
            batteryPct: 20,
            batteryState: 0,
            deviceId: 'r11m',
            source: 'sync',
          ),
        ]);
        expect(lowEst.remaining, isNotNull);
        expect(
          lowEst.remaining!.inMinutes,
          lessThan(midEst.remaining!.inMinutes ~/ 2),
        );
      },
    );

    test(
      'computeSleepScore and computeStressIndex return bounded scores',
      () {
        final startS = localDateTimeToRingSeconds(DateTime(2026, 11, 27, 23));
        final night = NightAnalysis(
          dayKey: '2026-11-28',
          session: R11mSleepSession(
            startS: startS,
            endS: startS + 8 * 3600,
            remS: 6000,
            deepS: 5800,
            lightS: 16400,
            stages: [
              R11mSleepStage(
                stageType: 241,
                startS: startS,
                durationS: 5800,
              ),
              R11mSleepStage(
                stageType: 243,
                startS: startS + 5800,
                durationS: 6000,
              ),
              R11mSleepStage(
                stageType: 242,
                startS: startS + 11800,
                durationS: 16400,
              ),
            ],
          ),
          awakeCount: 0,
          tags: const {},
          excludedFromBaseline: false,
          nocturnalHr: NocturnalHrSummary(
            restingHr: 56,
            nadirTimestampS: startS + 4 * 3600,
            nadirFraction: 0.5,
            sampleCount: 16,
          ),
          medianSpo2: 98,
          baselineEwma: 56,
          baselineMad: 2.0,
          zScore: 0.0,
          untaggedBaselineNights: 15,
          status: BaselineStatus.optimal,
        );
        final eval = BaselineEvaluation(
          nights: [night],
          latestNight: night,
          untaggedNightsCount: 15,
          status: BaselineStatus.optimal,
          headline: 'Optimal',
          detail: 'Healthy',
        );
        final stressLow = computeStressIndex(
          latestHr: 58,
          latestSbp: 116,
          latestDbp: 74,
          latestSpo2: 98,
          evaluation: eval,
        );
        final stressHigh = computeStressIndex(
          latestHr: 105,
          latestSbp: 142,
          latestDbp: 90,
          latestSpo2: 94,
          evaluation: eval,
        );
        expect(stressLow, isNotNull);
        expect(stressHigh, isNotNull);
        expect(stressHigh!.score, greaterThan(stressLow!.score));

        final sleepScore = computeSleepScore(night);
        expect(sleepScore.score, inInclusiveRange(75, 100));
        expect(sleepScore.efficiencyPct, greaterThanOrEqualTo(95));
      },
    );
  });
}
