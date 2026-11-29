import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:r11m_health/ble/r11m_protocol.dart';

Uint8List _u16LeBytes(int v) => Uint8List.fromList([v & 0xFF, (v >> 8) & 0xFF]);

Uint8List _u24LeBytes(int v) =>
    Uint8List.fromList([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF]);

Uint8List _u32LeBytes(int v) => Uint8List.fromList([
      v & 0xFF,
      (v >> 8) & 0xFF,
      (v >> 16) & 0xFF,
      (v >> 24) & 0xFF,
    ]);

void main() {
  group('CRC-16/CCITT-FALSE', () {
    test('matches standard 123456789 check value 0x29B1', () {
      expect(crc16CcittFalse(ascii.encode('123456789')), 0x29B1);
    });

    test('DeviceInfo 02 00 "GC" frame encodes and decodes with valid CRC', () {
      final frameBytes = R11mCommands.getDeviceInfo();
      expect(frameBytes.sublist(0, 6), [0x02, 0x00, 0x08, 0x00, 0x47, 0x43]);
      final decoded = decodeR11mFrame(frameBytes);
      expect(decoded.group, 0x02);
      expect(decoded.cmd, 0x00);
      expect(decoded.payload, [0x47, 0x43]);
      expect(decoded.crcValid, isTrue);
    });

    test('detects corrupted CRC', () {
      final frameBytes = R11mCommands.getDeviceName();
      frameBytes[frameBytes.length - 1] ^= 0xFF;
      final decoded = decodeR11mFrame(frameBytes);
      expect(decoded.crcValid, isFalse);
    });
  });

  group('Command framing & safety guards', () {
    test('blocks OTA (0x0A), Factory (0x08), and history delete (05 40..44)', () {
      expect(() => buildR11mFrame(0x0A, 0x00), throwsArgumentError);
      expect(() => buildR11mFrame(0x08, 0x01), throwsArgumentError);
      for (var cmd = 0x40; cmd <= 0x44; cmd++) {
        expect(() => buildR11mFrame(0x05, cmd), throwsArgumentError);
      }
    });

    test('builds Set Time (01 00) with Mon=0..Sun=6 weekday', () {
      // 2026-11-28 is a Saturday -> DateTime.saturday == 6 -> ring weekday == 5
      final dt = DateTime(2026, 11, 28, 18, 30, 45);
      final frame = decodeR11mFrame(R11mCommands.setTime(dt));
      expect(frame.crcValid, isTrue);
      expect(frame.group, 0x01);
      expect(frame.cmd, 0x00);
      expect(frame.payload, [
        2026 & 0xFF,
        (2026 >> 8) & 0xFF,
        11,
        28,
        18,
        30,
        45,
        5,
      ]);
    });

    test('builds Auto-Monitor (01 0c) and Live Measurement (03 2f)', () {
      final autoFrame = decodeR11mFrame(
        R11mCommands.setAutoMonitor(enabled: true, intervalMinutes: 15),
      );
      expect(autoFrame.crcValid, isTrue);
      expect(autoFrame.payload, [1, 15]);

      final liveFrame = decodeR11mFrame(
        R11mCommands.liveMeasurement(start: true, type: LiveMeasureType.spo2),
      );
      expect(liveFrame.crcValid, isTrue);
      expect(liveFrame.payload, [1, 2]);
    });

    test('reassembles fragmented BLE notification chunks', () {
      final full1 = R11mCommands.getDeviceInfo();
      final full2 = R11mCommands.ackHistorySync(crcMatched: true);
      final combined = Uint8List.fromList([...full1, ...full2]);

      final acc = R11mFrameAccumulator();
      final partA = acc.addChunk(combined.sublist(0, 5));
      expect(partA, isEmpty);
      final partB = acc.addChunk(combined.sublist(5, 11));
      expect(partB.length, 1);
      expect(partB.first.cmd, 0x00);
      final partC = acc.addChunk(combined.sublist(11));
      expect(partC.length, 1);
      expect(partC.first.group, 0x05);
      expect(partC.first.cmd, 0x80);
      expect(partC.first.payload, [0x00]);
    });
  });

  group('Device & History Binary Parsers', () {
    test('parses DeviceInfo (02 00) matching R11M specs', () {
      // deviceId=163, subVer=18, mainVer=2, batState=0(normal), pct=84, bind=1, sync=0
      final payload = Uint8List.fromList([
        163, 0, // deviceId 163 u16 LE
        18, 2, // subVer 18, mainVer 2 -> "2.18"
        0, // batState normal
        84, // batteryPct
        1, 0,
      ]);
      final info = R11mParsers.parseDeviceInfo(payload);
      expect(info.deviceId, 163);
      expect(info.firmwareVersion, '2.18');
      expect(info.batteryState, R11mBatteryState.normal);
      expect(info.batteryPct, 84);
    });

    test('parses DeviceName (02 03) null-terminated "R11M\\0"', () {
      expect(
        R11mParsers.parseDeviceName([0x52, 0x31, 0x31, 0x4D, 0x00, 0xFF]),
        'R11M',
      );
    });

    test('parses History Header (<10 bytes empty vs >=10 bytes <HII) and 05 80', () {
      final empty = R11mParsers.parseHistoryHeader([0x00, 0x00]);
      expect(empty.isEmpty, isTrue);

      final hdrBytes = Uint8List.fromList([
        ..._u16LeBytes(12),
        ..._u32LeBytes(2),
        ..._u32LeBytes(168),
      ]);
      final hdr = R11mParsers.parseHistoryHeader(hdrBytes);
      expect(hdr.isEmpty, isFalse);
      expect(hdr.recordCount, 12);
      expect(hdr.totalPackets, 2);
      expect(hdr.totalBytes, 168);

      final endBytes = Uint8List.fromList([
        ..._u16LeBytes(2),
        ..._u16LeBytes(168),
        ..._u16LeBytes(0xABCD),
      ]);
      final end = R11mParsers.parseHistoryEndSummary(endBytes);
      expect(end.packetCount, 2);
      expect(end.expectedBytes, 168);
      expect(end.expectedCrc16, 0xABCD);
    });

    test('parses Steps/Sport (05 11, 14B <IIHHH)', () {
      final startS = localDateTimeToRingSeconds(DateTime(2026, 11, 28, 10, 0));
      final endS = startS + 900;
      final raw = Uint8List.fromList([
        ..._u32LeBytes(startS),
        ..._u32LeBytes(endS),
        ..._u16LeBytes(1450),
        ..._u16LeBytes(1080),
        ..._u16LeBytes(58),
      ]);
      final records = R11mParsers.parseSportHistory(raw);
      expect(records.length, 1);
      expect(records.first.startS, startS);
      expect(records.first.endS, endS);
      expect(records.first.steps, 1450);
      expect(records.first.distanceM, 1080);
      expect(records.first.calories, 58);
    });

    test('parses Sleep (05 13) both seconds-mode (0xFFFF) and minutes-mode', () {
      final sleepStart = localDateTimeToRingSeconds(DateTime(2026, 11, 28, 23, 0));
      final sleepEnd = sleepStart + 7 * 3600;
      final blockLen = 20 + 8 * 4; // 4 stages

      // Seconds mode ([12..13] == 0xFFFF)
      final secSession = Uint8List.fromList([
        0x01, 0x00, // [0..1]
        ..._u16LeBytes(blockLen), // [2..3]
        ..._u32LeBytes(sleepStart), // [4..7]
        ..._u32LeBytes(sleepEnd), // [8..11]
        0xFF, 0xFF, // [12..13] seconds flag
        ..._u16LeBytes(5400), // REM 90m in s
        ..._u16LeBytes(4800), // Deep 80m in s
        ..._u16LeBytes(14400), // Light 240m in s
        // Stage 1: Light (242)
        242, ..._u32LeBytes(sleepStart), ..._u24LeBytes(3600),
        // Stage 2: Deep (241)
        241, ..._u32LeBytes(sleepStart + 3600), ..._u24LeBytes(4800),
        // Stage 3: Awake (244)
        244, ..._u32LeBytes(sleepStart + 8400), ..._u24LeBytes(300),
        // Stage 4: REM (243)
        243, ..._u32LeBytes(sleepStart + 8700), ..._u24LeBytes(5400),
      ]);

      // Minutes mode ([12..13] != 0xFFFF)
      final minSession = Uint8List.fromList([
        0x01, 0x00,
        ..._u16LeBytes(20),
        ..._u32LeBytes(sleepStart + 86400),
        ..._u32LeBytes(sleepEnd + 86400),
        0x01, 0x00, // not 0xFFFF -> minutes
        ..._u16LeBytes(85), // REM min
        ..._u16LeBytes(75), // Deep min
        ..._u16LeBytes(220), // Light min
      ]);

      final parsed = R11mParsers.parseSleepHistory([...secSession, ...minSession]);
      expect(parsed.length, 2);

      expect(parsed[0].remS, 5400);
      expect(parsed[0].deepS, 4800);
      expect(parsed[0].lightS, 14400);
      expect(parsed[0].stages.length, 4);
      expect(parsed[0].stages[0].kind, SleepStageCode.light);
      expect(parsed[0].stages[1].kind, SleepStageCode.deep);
      expect(parsed[0].stages[2].kind, SleepStageCode.awake);
      expect(parsed[0].stages[3].kind, SleepStageCode.rem);
      expect(parsed[0].stages[3].durationS, 5400);

      expect(parsed[1].remS, 85 * 60);
      expect(parsed[1].deepS, 75 * 60);
      expect(parsed[1].lightS, 220 * 60);
      expect(parsed[1].stages, isEmpty);
    });

    test('parses Heart Rate (05 15, 6B <IBB) and HistoryAll (05 18, 20B)', () {
      final ts = localDateTimeToRingSeconds(DateTime(2026, 11, 28, 3, 15));
      final hrRaw = Uint8List.fromList([
        ..._u32LeBytes(ts),
        0x01,
        54,
      ]);
      final hr = R11mParsers.parseHrHistory(hrRaw);
      expect(hr.length, 1);
      expect(hr.first.timestampS, ts);
      expect(hr.first.type, 1);
      expect(hr.first.bpm, 54);

      final allRaw = Uint8List.fromList([
        ..._u32LeBytes(ts),
        ..._u16LeBytes(320),
        56, // HR
        118, // SBP
        74, // DBP
        98, // SpO2
        ...List.filled(10, 0),
      ]);
      final all = R11mParsers.parseHistoryAll(allRaw);
      expect(all.length, 1);
      expect(all.first.startS, ts);
      expect(all.first.steps, 320);
      expect(all.first.hr, 56);
      expect(all.first.sbp, 118);
      expect(all.first.dbp, 74);
      expect(all.first.spo2, 98);
    });

    test('parses live measurement frames (06 01, 06 02, 06 03, 04 0e)', () {
      final hrFrame = decodeR11mFrame(buildR11mFrame(0x06, 0x01, [67]));
      expect(R11mParsers.parseLiveFrame(hrFrame)?.hr, 67);

      final spo2Frame = decodeR11mFrame(buildR11mFrame(0x06, 0x02, [98]));
      expect(R11mParsers.parseLiveFrame(spo2Frame)?.spo2, 98);

      final bpFrame = decodeR11mFrame(buildR11mFrame(0x06, 0x03, [120, 78, 69]));
      final bp = R11mParsers.parseLiveFrame(bpFrame)!;
      expect(bp.sbp, 120);
      expect(bp.dbp, 78);
      expect(bp.hr, 69);

      final endFrame = decodeR11mFrame(buildR11mFrame(0x04, 0x0E, [0x00]));
      expect(R11mParsers.parseLiveFrame(endFrame)?.ended, isTrue);
    });

    test('ringSecondsToLocalDateTime round-trips across DST dates', () {
      final summer = DateTime(2026, 7, 15, 2, 30, 15);
      final winter = DateTime(2026, 1, 15, 23, 45, 0);
      expect(ringSecondsToLocalDateTime(localDateTimeToRingSeconds(summer)), summer);
      expect(ringSecondsToLocalDateTime(localDateTimeToRingSeconds(winter)), winter);
    });
  });
}
