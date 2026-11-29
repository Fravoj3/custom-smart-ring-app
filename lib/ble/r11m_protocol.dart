import 'dart:convert';
import 'dart:typed_data';

/// Verified GATT UUIDs and protocol constants for the R11M (Yucheng `ycbtsdk`) ring.
abstract final class R11mUuids {
  static const String service = 'be940000-7333-be46-b7ae-689e71722bd5';
  static const String commandChar = 'be940001-7333-be46-b7ae-689e71722bd5';
  static const String otaForbiddenChar = 'be940002-7333-be46-b7ae-689e71722bd5';
  static const String liveDataChar = 'be940003-7333-be46-b7ae-689e71722bd5';

  // WeChat Sport passive step stream (read + notify/indicate).
  static const String wechatSportService = '0000fee7-0000-1000-8000-00805f9b34fb';
  static const String wechatStepChar = '0000fea1-0000-1000-8000-00805f9b34fb';
  static const String wechatSportShort = 'fee7';
  static const String wechatStepShort = 'fea1';

  static bool matchesUuid(String discovered, String full128, [String? short4]) {
    final lower = discovered.toLowerCase();
    return lower == full128 || (short4 != null && lower == short4);
  }
}

/// Protocol status codes returned by the R11M ring.
abstract final class R11mStatus {
  static const int ok = 0x00;
  static const int crcMismatch = 0x04;
  static const int unsupported = 0xFC;
}

/// Group & command opcodes.
abstract final class R11mOpcodes {
  // Group 0x01: Settings / Time
  static const int groupSetting = 0x01;
  static const int cmdSetTime = 0x00;
  static const int cmdSetAutoMonitor = 0x0C;

  // Group 0x02: Device info
  static const int groupInfo = 0x02;
  static const int cmdDeviceInfo = 0x00;
  static const int cmdSupportFunction = 0x01;
  static const int cmdDeviceName = 0x03;
  static const int cmdNowStep = 0x0C;

  // Group 0x03: App Control / Live Measurement
  static const int groupControl = 0x03;
  static const int cmdRealData = 0x09;
  static const int cmdLiveMeasurement = 0x2F;

  // Group 0x04: Device -> App Events
  static const int groupDeviceEvent = 0x04;
  static const int cmdLiveTestEnded = 0x0E;

  // Group 0x05: Non-destructive History Sync
  static const int groupHistory = 0x05;
  static const int cmdQuerySport = 0x02;
  static const int cmdQuerySleep = 0x04;
  static const int cmdQueryHr = 0x06;
  static const int cmdQueryHistoryAll = 0x09;

  static const int cmdDataSport = 0x11;
  static const int cmdDataSleep = 0x13;
  static const int cmdDataHr = 0x15;
  static const int cmdDataHistoryAll = 0x18;

  static const int cmdHistorySyncEnd = 0x80;

  // Group 0x06: Live Data Notifications (on be940003)
  static const int groupLive = 0x06;
  static const int cmdLiveSport = 0x00;
  static const int cmdLiveHr = 0x01;
  static const int cmdLiveSpo2 = 0x02;
  static const int cmdLiveBp = 0x03;

  // Forbidden groups (OTA / Factory)
  static const int groupFactoryForbidden = 0x08;
  static const int groupOtaForbidden = 0x0A;
}

enum LiveMeasureType {
  hr(0),
  bp(1),
  spo2(2);

  const LiveMeasureType(this.code);
  final int code;
}

enum R11mBatteryState {
  normal(0),
  low(1),
  charging(2),
  full(3),
  unknown(-1);

  const R11mBatteryState(this.code);
  final int code;

  static R11mBatteryState fromCode(int code) {
    for (final state in values) {
      if (state.code == code) return state;
    }
    return R11mBatteryState.unknown;
  }
}

enum SleepStageCode {
  deep(241),
  light(242),
  rem(243),
  awake(244),
  unknown(0);

  const SleepStageCode(this.code);
  final int code;

  static SleepStageCode fromCode(int code) {
    for (final s in values) {
      if (s.code == code) return s;
    }
    return SleepStageCode.unknown;
  }
}

/// Computes CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, no reflection/XOR).
int crc16CcittFalse(List<int> data, [int start = 0, int? end]) {
  final stop = end ?? data.length;
  var crc = 0xFFFF;
  for (var i = start; i < stop; i++) {
    crc ^= (data[i] & 0xFF) << 8;
    for (var bit = 0; bit < 8; bit++) {
      if ((crc & 0x8000) != 0) {
        crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
      } else {
        crc = (crc << 1) & 0xFFFF;
      }
    }
  }
  return crc & 0xFFFF;
}

/// Converts ring-local seconds since 2000-01-01 00:00:00 into a local [DateTime].
///
/// Uses UTC calendar arithmetic for the 2000-01-01 base so DST transitions
/// between 2000 and the sample timestamp never shift the ring's local clock.
DateTime ringSecondsToLocalDateTime(int ringSeconds) {
  final wallUtc = DateTime.utc(2000, 1, 1).add(Duration(seconds: ringSeconds));
  return DateTime(
    wallUtc.year,
    wallUtc.month,
    wallUtc.day,
    wallUtc.hour,
    wallUtc.minute,
    wallUtc.second,
  );
}

/// Converts a local [DateTime] into ring-local seconds since 2000-01-01 00:00:00.
int localDateTimeToRingSeconds(DateTime localTime) {
  final wallUtc = DateTime.utc(
    localTime.year,
    localTime.month,
    localTime.day,
    localTime.hour,
    localTime.minute,
    localTime.second,
  );
  return wallUtc.difference(DateTime.utc(2000, 1, 1)).inSeconds;
}

/// Validates that a frame does not target OTA, Factory, or history delete opcodes.
void assertSafeR11mCommand(int group, int cmd) {
  if (group == R11mOpcodes.groupFactoryForbidden) {
    throw ArgumentError('Refusing to build Factory command (group 0x08)');
  }
  if (group == R11mOpcodes.groupOtaForbidden) {
    throw ArgumentError('Refusing to build OTA command (group 0x0A)');
  }
  if (group == R11mOpcodes.groupHistory && cmd >= 0x40 && cmd <= 0x44) {
    throw ArgumentError(
      'Refusing to build destructive history delete opcode 05 ${cmd.toRadixString(16).padLeft(2, '0')}',
    );
  }
}

/// Builds a framed R11M BLE packet:
/// `[group: u8][cmd: u8][length: u16 LE][payload: N][crc16: u16 LE]`
Uint8List buildR11mFrame(int group, int cmd, [List<int> payload = const []]) {
  assertSafeR11mCommand(group, cmd);
  final totalLength = 6 + payload.length;
  final bytes = Uint8List(totalLength);
  bytes[0] = group & 0xFF;
  bytes[1] = cmd & 0xFF;
  bytes[2] = totalLength & 0xFF;
  bytes[3] = (totalLength >> 8) & 0xFF;
  for (var i = 0; i < payload.length; i++) {
    bytes[4 + i] = payload[i] & 0xFF;
  }
  final crc = crc16CcittFalse(bytes, 0, totalLength - 2);
  bytes[totalLength - 2] = crc & 0xFF;
  bytes[totalLength - 1] = (crc >> 8) & 0xFF;
  return bytes;
}

/// Decoded R11M frame.
class R11mFrame {
  const R11mFrame({
    required this.group,
    required this.cmd,
    required this.payload,
    required this.crcValid,
  });

  final int group;
  final int cmd;
  final Uint8List payload;
  final bool crcValid;

  int get statusByte => payload.isNotEmpty ? payload[0] : -1;
}

/// Decodes a single complete R11M frame. Throws [FormatException] on malformed length.
R11mFrame decodeR11mFrame(List<int> raw) {
  if (raw.length < 6) {
    throw FormatException('R11M frame too short (${raw.length} bytes)');
  }
  final declaredLength = raw[2] | (raw[3] << 8);
  if (declaredLength < 6 || declaredLength != raw.length) {
    throw FormatException(
      'R11M frame length mismatch: header=$declaredLength actual=${raw.length}',
    );
  }
  final expectedCrc = raw[declaredLength - 2] | (raw[declaredLength - 1] << 8);
  final actualCrc = crc16CcittFalse(raw, 0, declaredLength - 2);
  return R11mFrame(
    group: raw[0],
    cmd: raw[1],
    payload: Uint8List.fromList(raw.sublist(4, declaredLength - 2)),
    crcValid: expectedCrc == actualCrc,
  );
}

/// Stateful stream/packet accumulator for BLE notifications that may fragment or coalesce.
class R11mFrameAccumulator {
  final List<int> _buffer = <int>[];

  void clear() => _buffer.clear();

  /// Appends incoming notification bytes and extracts any complete frames.
  List<R11mFrame> addChunk(List<int> chunk) {
    if (chunk.isEmpty) return const [];
    _buffer.addAll(chunk);
    final frames = <R11mFrame>[];

    while (_buffer.length >= 6) {
      final declaredLength = _buffer[2] | (_buffer[3] << 8);
      if (declaredLength < 6 || declaredLength > 65535) {
        // Resynchronize by dropping the first byte if framing is misaligned.
        _buffer.removeAt(0);
        continue;
      }
      if (_buffer.length < declaredLength) {
        break;
      }
      final packetBytes = _buffer.sublist(0, declaredLength);
      final frame = decodeR11mFrame(packetBytes);
      _buffer.removeRange(0, declaredLength);
      frames.add(frame);
    }

    return frames;
  }
}

/// Command builders (`be940001`).
abstract final class R11mCommands {
  static Uint8List setTime(DateTime localTime) {
    final weekday = localTime.weekday - 1; // Mon=0 .. Sun=6
    return buildR11mFrame(R11mOpcodes.groupSetting, R11mOpcodes.cmdSetTime, [
      localTime.year & 0xFF,
      (localTime.year >> 8) & 0xFF,
      localTime.month,
      localTime.day,
      localTime.hour,
      localTime.minute,
      localTime.second,
      weekday,
    ]);
  }

  static Uint8List setAutoMonitor({
    bool enabled = true,
    int intervalMinutes = 15,
  }) {
    final clamped = intervalMinutes.clamp(1, 255);
    return buildR11mFrame(
      R11mOpcodes.groupSetting,
      R11mOpcodes.cmdSetAutoMonitor,
      [enabled ? 1 : 0, clamped],
    );
  }

  static Uint8List getDeviceInfo() => buildR11mFrame(
        R11mOpcodes.groupInfo,
        R11mOpcodes.cmdDeviceInfo,
        const [0x47, 0x43], // "GC"
      );

  static Uint8List getSupportFunction() => buildR11mFrame(
        R11mOpcodes.groupInfo,
        R11mOpcodes.cmdSupportFunction,
        const [0x47, 0x46], // "GF"
      );

  static Uint8List getDeviceName() => buildR11mFrame(
        R11mOpcodes.groupInfo,
        R11mOpcodes.cmdDeviceName,
        const [0x47, 0x50], // "GP"
      );

  static Uint8List getNowStep() => buildR11mFrame(
        R11mOpcodes.groupInfo,
        R11mOpcodes.cmdNowStep,
      );

  /// Enables or disables Yucheng `03 09` (`RealData`) step notifications (`06 00`)
  /// on `be940003` while the app is actively open.
  static Uint8List setRealSportData({
    required bool enabled,
    int intervalSeconds = 1,
  }) =>
      buildR11mFrame(
        R11mOpcodes.groupControl,
        R11mOpcodes.cmdRealData,
        [enabled ? 1 : 0, 0x00, intervalSeconds.clamp(1, 60)],
      );

  static Uint8List liveMeasurement({
    required bool start,
    required LiveMeasureType type,
  }) =>
      buildR11mFrame(
        R11mOpcodes.groupControl,
        R11mOpcodes.cmdLiveMeasurement,
        [start ? 1 : 0, type.code],
      );

  static Uint8List ackLiveTestEnded() => buildR11mFrame(
        R11mOpcodes.groupDeviceEvent,
        R11mOpcodes.cmdLiveTestEnded,
        const [R11mStatus.ok],
      );

  static Uint8List queryHistory(int queryCmd) =>
      buildR11mFrame(R11mOpcodes.groupHistory, queryCmd);

  static Uint8List ackHistorySync({required bool crcMatched}) => buildR11mFrame(
        R11mOpcodes.groupHistory,
        R11mOpcodes.cmdHistorySyncEnd,
        [crcMatched ? R11mStatus.ok : R11mStatus.crcMismatch],
      );
}

class R11mDeviceInfo {
  const R11mDeviceInfo({
    required this.deviceId,
    required this.subVersion,
    required this.mainVersion,
    required this.batteryState,
    required this.batteryPct,
    required this.bindState,
    required this.syncState,
  });

  final int deviceId;
  final int subVersion;
  final int mainVersion;
  final R11mBatteryState batteryState;
  final int batteryPct;
  final int bindState;
  final int syncState;

  String get firmwareVersion => '$mainVersion.$subVersion';
}

class R11mHistoryHeader {
  const R11mHistoryHeader({
    required this.recordCount,
    required this.totalPackets,
    required this.totalBytes,
  });

  final int recordCount;
  final int totalPackets;
  final int totalBytes;

  bool get isEmpty => recordCount == 0 || totalBytes == 0;
}

class R11mHistoryEndSummary {
  const R11mHistoryEndSummary({
    required this.packetCount,
    required this.expectedBytes,
    required this.expectedCrc16,
  });

  final int packetCount;
  final int expectedBytes;
  final int expectedCrc16;
}

class R11mSportRecord {
  const R11mSportRecord({
    required this.startS,
    required this.endS,
    required this.steps,
    required this.distanceM,
    required this.calories,
  });

  final int startS;
  final int endS;
  final int steps;
  final int distanceM;
  final int calories;
}

class R11mSleepStage {
  const R11mSleepStage({
    required this.stageType,
    required this.startS,
    required this.durationS,
  });

  final int stageType;
  final int startS;
  final int durationS;

  SleepStageCode get kind => SleepStageCode.fromCode(stageType);
}

class R11mSleepSession {
  const R11mSleepSession({
    required this.startS,
    required this.endS,
    required this.remS,
    required this.deepS,
    required this.lightS,
    required this.stages,
  });

  final int startS;
  final int endS;
  final int remS;
  final int deepS;
  final int lightS;
  final List<R11mSleepStage> stages;

  int get totalDurationS => endS > startS ? endS - startS : remS + deepS + lightS;
}

class R11mHrRecord {
  const R11mHrRecord({
    required this.timestampS,
    required this.type,
    required this.bpm,
  });

  final int timestampS;
  final int type;
  final int bpm;
}

class R11mHistoryAllRecord {
  const R11mHistoryAllRecord({
    required this.startS,
    required this.steps,
    required this.hr,
    required this.sbp,
    required this.dbp,
    required this.spo2,
  });

  final int startS;
  final int steps;
  final int hr;
  final int sbp;
  final int dbp;
  final int spo2;
}

class R11mLiveReading {
  const R11mLiveReading({
    this.hr,
    this.spo2,
    this.sbp,
    this.dbp,
    this.ended = false,
  });

  final int? hr;
  final int? spo2;
  final int? sbp;
  final int? dbp;
  final bool ended;
}

/// Binary payload parsers for R11M responses and history buffers.
abstract final class R11mParsers {
  static int _u16Le(List<int> b, int o) => (b[o] & 0xFF) | ((b[o + 1] & 0xFF) << 8);

  static int _u24Le(List<int> b, int o) =>
      (b[o] & 0xFF) | ((b[o + 1] & 0xFF) << 8) | ((b[o + 2] & 0xFF) << 16);

  static int _u32Le(List<int> b, int o) =>
      (b[o] & 0xFF) |
      ((b[o + 1] & 0xFF) << 8) |
      ((b[o + 2] & 0xFF) << 16) |
      ((b[o + 3] & 0xFF) << 24);

  static R11mDeviceInfo parseDeviceInfo(List<int> payload) {
    if (payload.length < 8) {
      throw FormatException('DeviceInfo payload too short: ${payload.length}');
    }
    return R11mDeviceInfo(
      deviceId: _u16Le(payload, 0),
      subVersion: payload[2] & 0xFF,
      mainVersion: payload[3] & 0xFF,
      batteryState: R11mBatteryState.fromCode(payload[4] & 0xFF),
      batteryPct: payload[5] & 0xFF,
      bindState: payload[6] & 0xFF,
      syncState: payload[7] & 0xFF,
    );
  }

  static String parseDeviceName(List<int> payload) {
    final zeroIdx = payload.indexOf(0);
    final slice = zeroIdx >= 0 ? payload.sublist(0, zeroIdx) : payload;
    return ascii.decode(slice, allowInvalid: true).trim();
  }

  static R11mHistoryHeader parseHistoryHeader(List<int> payload) {
    if (payload.length < 10) {
      return const R11mHistoryHeader(
        recordCount: 0,
        totalPackets: 0,
        totalBytes: 0,
      );
    }
    return R11mHistoryHeader(
      recordCount: _u16Le(payload, 0),
      totalPackets: _u32Le(payload, 2),
      totalBytes: _u32Le(payload, 6),
    );
  }

  static R11mHistoryEndSummary parseHistoryEndSummary(List<int> payload) {
    if (payload.length < 6) {
      throw FormatException('HistoryEnd payload too short: ${payload.length}');
    }
    return R11mHistoryEndSummary(
      packetCount: _u16Le(payload, 0),
      expectedBytes: _u16Le(payload, 2),
      expectedCrc16: _u16Le(payload, 4),
    );
  }

  /// Parses `05 11` Steps/Sport records (14B each: `<IIHHH`).
  static List<R11mSportRecord> parseSportHistory(List<int> buffer) {
    const stride = 14;
    final count = buffer.length ~/ stride;
    final out = <R11mSportRecord>[];
    for (var i = 0; i < count; i++) {
      final o = i * stride;
      out.add(
        R11mSportRecord(
          startS: _u32Le(buffer, o),
          endS: _u32Le(buffer, o + 4),
          steps: _u16Le(buffer, o + 8),
          distanceM: _u16Le(buffer, o + 10),
          calories: _u16Le(buffer, o + 12),
        ),
      );
    }
    return out;
  }

  /// Parses `05 13` Sleep sessions (20B header + 8B stage entries).
  static List<R11mSleepSession> parseSleepHistory(List<int> buffer) {
    final sessions = <R11mSleepSession>[];
    var offset = 0;
    while (offset + 20 <= buffer.length) {
      final blockLen = _u16Le(buffer, offset + 2);
      if (blockLen < 20 || offset + blockLen > buffer.length) {
        break;
      }

      final startS = _u32Le(buffer, offset + 4);
      final endS = _u32Le(buffer, offset + 8);
      final unitFlag = _u16Le(buffer, offset + 12);
      final rawRem = _u16Le(buffer, offset + 14);
      final rawDeep = _u16Le(buffer, offset + 16);
      final rawLight = _u16Le(buffer, offset + 18);

      final isSeconds = unitFlag == 0xFFFF;
      final remS = isSeconds ? rawRem : rawRem * 60;
      final deepS = isSeconds ? rawDeep : rawDeep * 60;
      final lightS = isSeconds ? rawLight : rawLight * 60;

      final stages = <R11mSleepStage>[];
      var stageOffset = offset + 20;
      final blockEnd = offset + blockLen;
      while (stageOffset + 8 <= blockEnd) {
        final stageType = buffer[stageOffset] & 0xFF;
        final stageStart = _u32Le(buffer, stageOffset + 1);
        final stageDur = _u24Le(buffer, stageOffset + 5);
        stages.add(
          R11mSleepStage(
            stageType: stageType,
            startS: stageStart,
            durationS: stageDur,
          ),
        );
        stageOffset += 8;
      }

      sessions.add(
        R11mSleepSession(
          startS: startS,
          endS: endS,
          remS: remS,
          deepS: deepS,
          lightS: lightS,
          stages: stages,
        ),
      );
      offset += blockLen;
    }
    return sessions;
  }

  /// Parses `05 15` Heart Rate records (6B each: `<IBB`).
  static List<R11mHrRecord> parseHrHistory(List<int> buffer) {
    const stride = 6;
    final count = buffer.length ~/ stride;
    final out = <R11mHrRecord>[];
    for (var i = 0; i < count; i++) {
      final o = i * stride;
      out.add(
        R11mHrRecord(
          timestampS: _u32Le(buffer, o),
          type: buffer[o + 4] & 0xFF,
          bpm: buffer[o + 5] & 0xFF,
        ),
      );
    }
    return out;
  }

  /// Parses `05 18` HistoryAll records (20B each).
  static List<R11mHistoryAllRecord> parseHistoryAll(List<int> buffer) {
    const stride = 20;
    final count = buffer.length ~/ stride;
    final out = <R11mHistoryAllRecord>[];
    for (var i = 0; i < count; i++) {
      final o = i * stride;
      out.add(
        R11mHistoryAllRecord(
          startS: _u32Le(buffer, o),
          steps: _u16Le(buffer, o + 4),
          hr: buffer[o + 6] & 0xFF,
          sbp: buffer[o + 7] & 0xFF,
          dbp: buffer[o + 8] & 0xFF,
          spo2: buffer[o + 9] & 0xFF,
        ),
      );
    }
    return out;
  }

  /// Parses live measurement packets (`be940003` notifications).
  static R11mLiveReading? parseLiveFrame(R11mFrame frame) {
    if (frame.group == R11mOpcodes.groupDeviceEvent &&
        frame.cmd == R11mOpcodes.cmdLiveTestEnded) {
      return const R11mLiveReading(ended: true);
    }
    if (frame.group != R11mOpcodes.groupLive) return null;

    if (frame.cmd == R11mOpcodes.cmdLiveHr && frame.payload.isNotEmpty) {
      return R11mLiveReading(hr: frame.payload[0] & 0xFF);
    }
    if (frame.cmd == R11mOpcodes.cmdLiveSpo2 && frame.payload.isNotEmpty) {
      return R11mLiveReading(spo2: frame.payload[0] & 0xFF);
    }
    if (frame.cmd == R11mOpcodes.cmdLiveBp && frame.payload.length >= 3) {
      return R11mLiveReading(
        sbp: frame.payload[0] & 0xFF,
        dbp: frame.payload[1] & 0xFF,
        hr: frame.payload[2] & 0xFF,
      );
    }
    return null;
  }

  /// Parses a `06 00` (`RealData` / `UploadSport`) frame into [R11mLiveSteps].
  /// Payload is 6 bytes: `[steps_u16_LE, dist_u16_LE, cal_u16_LE]`.
  static R11mLiveSteps? parseLiveSportFrame(R11mFrame frame) {
    if (frame.group != R11mOpcodes.groupLive ||
        frame.cmd != R11mOpcodes.cmdLiveSport) {
      return null;
    }
    if (frame.payload.length < 6) return null;
    final steps = _u16Le(frame.payload, 0);
    final dist = _u16Le(frame.payload, 2);
    final cal = _u16Le(frame.payload, 4);
    if (steps <= 0) return null;
    return R11mLiveSteps(
      steps: steps,
      distanceM: dist,
      calories: cal,
      timestampS: localDateTimeToRingSeconds(DateTime.now()),
    );
  }

  /// Parses a `02 0c` (`NowStep`) reply into [R11mLiveSteps].
  /// Payload (14 bytes): `[steps_u16_LE, 0x00, cal_u16_LE, dist_u24_LE, ...]`.
  static R11mLiveSteps? parseNowStep(R11mFrame frame) {
    if (frame.group != R11mOpcodes.groupInfo ||
        frame.cmd != R11mOpcodes.cmdNowStep) {
      return null;
    }
    if (frame.payload.length < 7) return null;
    final steps = _u16Le(frame.payload, 0);
    // byte 2 is a zero spacer
    final cal = _u16Le(frame.payload, 3);
    final dist = _u24Le(frame.payload, 5);
    if (steps <= 0) return null;
    return R11mLiveSteps(
      steps: steps,
      distanceM: dist,
      calories: cal,
      timestampS: localDateTimeToRingSeconds(DateTime.now()),
    );
  }

  /// Parses the WeChat Sport `fea1` passive step payload:
  /// `[flags: u8][optional steps: u24 LE][optional dist_m: u24 LE][optional kcal: u24 LE]`.
  static R11mLiveSteps? parseWechatFea1(List<int> data, {int? timestampS}) {
    if (data.length < 4) return null;
    final flags = data[0] & 0xFF;
    var offset = 1;

    int? readU24() {
      if (offset + 3 > data.length) return null;
      final v = _u24Le(data, offset);
      offset += 3;
      return v;
    }

    final steps = (flags & 0x01) != 0 ? readU24() : null;
    final dist = (flags & 0x02) != 0 ? readU24() : null;
    final cal = (flags & 0x04) != 0 ? readU24() : null;
    if (steps == null) return null;
    return R11mLiveSteps(
      steps: steps,
      distanceM: dist,
      calories: cal,
      timestampS: timestampS ?? localDateTimeToRingSeconds(DateTime.now()),
    );
  }
}

class R11mLiveSteps {
  const R11mLiveSteps({
    required this.steps,
    this.distanceM,
    this.calories,
    required this.timestampS,
  });

  final int steps;
  final int? distanceM;
  final int? calories;
  final int timestampS;
}
