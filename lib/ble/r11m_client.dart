import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:universal_ble/universal_ble.dart';

import '../data/local_db.dart';
import 'r11m_protocol.dart';

class R11mSyncResult {
  const R11mSyncResult({
    this.deviceInfo,
    required this.sportRecords,
    required this.sleepSessions,
    required this.hrRecords,
    required this.historyAllRecords,
    this.bucketErrors = const [],
    this.supportFunction = const [],
    this.rawSportBytes = const [],
    this.rawSleepBytes = const [],
    this.rawHrBytes = const [],
    this.rawHistoryAllBytes = const [],
  });

  final R11mDeviceInfo? deviceInfo;
  final List<R11mSportRecord> sportRecords;
  final List<R11mSleepSession> sleepSessions;
  final List<R11mHrRecord> hrRecords;
  final List<R11mHistoryAllRecord> historyAllRecords;
  final List<String> bucketErrors;
  final List<int> supportFunction;
  final List<int> rawSportBytes;
  final List<int> rawSleepBytes;
  final List<int> rawHrBytes;
  final List<int> rawHistoryAllBytes;

  /// Combines dedicated HR (`05 15`) with non-zero HR snapshots from `HistoryAll` (`05 18`).
  List<R11mHrRecord> get combinedHrRecords {
    final seenTimestamps = <int>{for (final r in hrRecords) r.timestampS};
    final out = <R11mHrRecord>[...hrRecords];
    for (final all in historyAllRecords) {
      if (all.hr > 0 && seenTimestamps.add(all.startS)) {
        out.add(R11mHrRecord(timestampS: all.startS, type: 0, bpm: all.hr));
      }
    }
    return out;
  }

  /// Combines dedicated Sport (`05 11`) with step deltas from `HistoryAll` (`05 18`)
  /// **only** on days that have no `05 11` records at all.
  ///
  /// On R11M firmware `2.18`, `05 18` reports cumulative daily steps at each
  /// snapshot (matching `fea1`), so adding uncovered `05 18` snapshots onto a day
  /// that already has `05 11` bouts double-counts those steps.
  List<R11mSportRecord> get combinedSportRecords {
    int dayNumber(int ringS) {
      final dt = ringSecondsToLocalDateTime(ringS);
      return dt.year * 10000 + dt.month * 100 + dt.day;
    }

    final daysWithSport = <int>{
      for (final s in sportRecords) dayNumber(s.startS),
    };

    final out = <R11mSportRecord>[...sportRecords];
    final byDayAll = <int, List<R11mHistoryAllRecord>>{};
    for (final all in historyAllRecords) {
      if (all.steps <= 0) continue;
      final day = dayNumber(all.startS);
      if (daysWithSport.contains(day)) continue;
      byDayAll.putIfAbsent(day, () => []).add(all);
    }

    for (final entries in byDayAll.values) {
      entries.sort((a, b) => a.startS.compareTo(b.startS));
      var prevCumulative = 0;
      for (final all in entries) {
        final int delta;
        if (all.steps >= prevCumulative) {
          delta = all.steps - prevCumulative;
        } else {
          // Daily counter reset mid-stream.
          delta = all.steps;
        }
        prevCumulative = all.steps;
        if (delta <= 0) continue;
        out.add(
          R11mSportRecord(
            startS: all.startS,
            endS: all.startS + 1800,
            steps: delta,
            distanceM: (delta * 0.74).round(),
            calories: (delta * 0.04).round(),
          ),
        );
      }
    }
    return out;
  }

  /// Extracts SpO2 and/or BP snapshots from `HistoryAll` (`05 18`).
  List<Spo2Sample> get spo2Samples {
    final out = <Spo2Sample>[];
    for (final all in historyAllRecords) {
      final hasBp = all.sbp > 0 && all.dbp > 0;
      if (all.spo2 > 0 || hasBp) {
        out.add(
          Spo2Sample(
            timestampS: all.startS,
            spo2: all.spo2,
            sbp: all.sbp > 0 ? all.sbp : null,
            dbp: all.dbp > 0 ? all.dbp : null,
          ),
        );
      }
    }
    return out;
  }
}

class R11mDiscoveredCharacteristic {
  const R11mDiscoveredCharacteristic({
    required this.uuid,
    this.read = false,
    this.write = false,
    this.writeWithoutResponse = false,
    this.notify = false,
    this.indicate = false,
  });

  final String uuid;
  final bool read;
  final bool write;
  final bool writeWithoutResponse;
  final bool notify;
  final bool indicate;

  String describe() {
    final flags = <String>[
      if (read) 'R',
      if (writeWithoutResponse) 'WNR',
      if (write) 'W',
      if (notify) 'N',
      if (indicate) 'I',
    ];
    return '$uuid[${flags.join(',')}]';
  }
}

class R11mDiscoveredService {
  const R11mDiscoveredService({
    required this.uuid,
    required this.characteristics,
  });

  final String uuid;
  final List<R11mDiscoveredCharacteristic> characteristics;
}

/// Transport abstraction over `UniversalBle` to enable deterministic testing.
abstract interface class R11mBleTransport {
  Future<void> requestPermissions();
  Stream<BleDevice> get scanStream;
  Future<void> startScan();
  Future<void> stopScan();
  Stream<bool> connectionStream(String deviceId);
  Future<void> connect(String deviceId);
  Future<void> disconnect(String deviceId);
  Future<List<R11mDiscoveredService>> discoverServices(String deviceId);
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicId,
  );
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceId,
    String characteristicId,
  );
  Future<void> subscribeIndications(
    String deviceId,
    String serviceId,
    String characteristicId,
  );
  Future<void> unsubscribe(
    String deviceId,
    String serviceId,
    String characteristicId,
  );
  Future<void> writeWithoutResponse(
    String deviceId,
    String serviceId,
    String characteristicId,
    Uint8List value,
  );
  Future<void> writeWithResponse(
    String deviceId,
    String serviceId,
    String characteristicId,
    Uint8List value,
  );
  Future<Uint8List> readCharacteristic(
    String deviceId,
    String serviceId,
    String characteristicId,
  );
  Future<void> requestHighPriority(String deviceId);
  Future<void> requestBalancedPriority(String deviceId) async {}
}

class UniversalBleTransport implements R11mBleTransport {
  const UniversalBleTransport();

  String _cid(String deviceId) => UniversalBle.canonicalDeviceId(deviceId);

  @override
  Future<void> requestPermissions() => UniversalBle.requestPermissions();

  @override
  Stream<BleDevice> get scanStream => UniversalBle.scanStream;

  @override
  Future<void> startScan() => UniversalBle.startScan();

  @override
  Future<void> stopScan() => UniversalBle.stopScan();

  @override
  Stream<bool> connectionStream(String deviceId) =>
      UniversalBle.connectionStream(_cid(deviceId));

  @override
  Future<void> connect(String deviceId) => UniversalBle.connect(_cid(deviceId));

  @override
  Future<void> disconnect(String deviceId) =>
      UniversalBle.disconnect(_cid(deviceId));

  @override
  Future<List<R11mDiscoveredService>> discoverServices(String deviceId) async {
    final services = await UniversalBle.discoverServices(_cid(deviceId));
    return services
        .map(
          (s) => R11mDiscoveredService(
            uuid: s.uuid,
            characteristics: s.characteristics
                .map(
                  (c) => R11mDiscoveredCharacteristic(
                    uuid: c.uuid,
                    read: c.properties.contains(CharacteristicProperty.read),
                    write: c.properties.contains(CharacteristicProperty.write),
                    writeWithoutResponse: c.properties.contains(
                      CharacteristicProperty.writeWithoutResponse,
                    ),
                    notify: c.properties.contains(CharacteristicProperty.notify),
                    indicate:
                        c.properties.contains(CharacteristicProperty.indicate),
                  ),
                )
                .toList(),
          ),
        )
        .toList();
  }

  @override
  Stream<Uint8List> characteristicValueStream(
    String deviceId,
    String characteristicId,
  ) =>
      UniversalBle.characteristicValueStream(
        _cid(deviceId),
        characteristicId,
      );

  @override
  Future<void> subscribeNotifications(
    String deviceId,
    String serviceId,
    String characteristicId,
  ) =>
      UniversalBle.subscribeNotifications(
        _cid(deviceId),
        serviceId,
        characteristicId,
      );

  @override
  Future<void> subscribeIndications(
    String deviceId,
    String serviceId,
    String characteristicId,
  ) =>
      UniversalBle.subscribeIndications(
        _cid(deviceId),
        serviceId,
        characteristicId,
      );

  @override
  Future<void> unsubscribe(
    String deviceId,
    String serviceId,
    String characteristicId,
  ) =>
      UniversalBle.unsubscribe(_cid(deviceId), serviceId, characteristicId);

  @override
  Future<void> writeWithoutResponse(
    String deviceId,
    String serviceId,
    String characteristicId,
    Uint8List value,
  ) =>
      UniversalBle.write(
        _cid(deviceId),
        serviceId,
        characteristicId,
        value,
        withoutResponse: true,
      );

  @override
  Future<void> writeWithResponse(
    String deviceId,
    String serviceId,
    String characteristicId,
    Uint8List value,
  ) =>
      UniversalBle.write(
        _cid(deviceId),
        serviceId,
        characteristicId,
        value,
        withoutResponse: false,
      );

  @override
  Future<Uint8List> readCharacteristic(
    String deviceId,
    String serviceId,
    String characteristicId,
  ) =>
      UniversalBle.read(_cid(deviceId), serviceId, characteristicId);

  @override
  Future<void> requestBalancedPriority(String deviceId) async {
    final id = _cid(deviceId);
    try {
      await UniversalBle.requestConnectionPriority(
        id,
        BleConnectionPriority.balanced,
      );
    } catch (e) {
      debugPrint('[R11M] requestBalancedPriority skipped: $e');
    }
  }

  @override
  Future<void> requestHighPriority(String deviceId) async {
    final id = _cid(deviceId);
    try {
      await UniversalBle.requestConnectionPriority(
        id,
        BleConnectionPriority.highPerformance,
      );
    } catch (e) {
      debugPrint('[R11M] requestConnectionPriority skipped: $e');
    }
    try {
      final mtu = await UniversalBle.requestMtu(id, 247);
      debugPrint('[R11M] negotiated mtu=$mtu');
    } catch (e) {
      debugPrint('[R11M] requestMtu skipped: $e');
    }
  }
}

/// High-level BLE client for the R11M smart ring using `universal_ble`.
///
/// Connects without OS pairing/bonding dialogs and performs non-destructive
/// Group `05` history sync (never issuing `05 40`–`05 44` delete commands).
class R11mClient {
  R11mClient({R11mBleTransport? transport})
      : _transport = transport ?? const UniversalBleTransport();

  final R11mBleTransport _transport;

  final _cmdAcc = R11mFrameAccumulator();
  final _liveAcc = R11mFrameAccumulator();

  final _cmdFramesController = StreamController<R11mFrame>.broadcast();
  final _liveController = StreamController<R11mLiveReading>.broadcast();
  final _liveStepsController = StreamController<R11mLiveSteps>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();

  StreamSubscription<Uint8List>? _cmdSub;
  StreamSubscription<Uint8List>? _liveSub;
  StreamSubscription<Uint8List>? _wechatSub;
  StreamSubscription<bool>? _connSub;

  String? _connectedDeviceId;
  bool _isConnected = false;
  bool _scanning = false;
  bool _liveSubscribed = false;
  bool _wechatSubscribed = false;
  bool _preferWriteWithResponse = false;
  bool _subscribedWithIndications = false;
  String _serviceUuid = R11mUuids.service;
  String _cmdCharUuid = R11mUuids.commandChar;
  String _liveCharUuid = R11mUuids.liveDataChar;
  R11mDiscoveredCharacteristic? _cmdCharInfo;
  R11mDiscoveredCharacteristic? _liveCharInfo;
  String? _wechatServiceUuid;
  String? _wechatStepCharUuid;
  R11mDiscoveredCharacteristic? _wechatStepCharInfo;
  int _cmdRxPackets = 0;
  int _liveRxPackets = 0;
  String _lastCmdRxHex = '';
  String _lastWriteError = '';

  String? get connectedDeviceId => _connectedDeviceId;
  bool get isConnected => _isConnected;
  bool get hasWechatStepStream =>
      _wechatServiceUuid != null && _wechatStepCharUuid != null;
  bool get isLiveStepsSubscribed => _wechatSubscribed;
  Stream<bool> get connectionStateStream => _connectionController.stream;
  Stream<R11mLiveReading> get liveReadingsStream => _liveController.stream;
  Stream<R11mLiveSteps> get liveStepsStream => _liveStepsController.stream;

  /// Scans for nearby BLE devices.
  ///
  /// When [filterR11mOnly] is true, matches devices advertising `R11M` in
  /// their name or the `be940000` service.
  Stream<BleDevice> scanForR11m({
    Duration timeout = const Duration(seconds: 12),
    bool filterR11mOnly = true,
  }) async* {
    await _transport.requestPermissions();

    final seen = <String, BleDevice>{};
    final controller = StreamController<BleDevice>();
    late StreamSubscription<BleDevice> sub;
    Timer? timer;

    sub = _transport.scanStream.listen(
      (device) {
        if (filterR11mOnly) {
          final upperName = (device.name ?? '').toUpperCase();
          final hasService = device.services.any(
            (s) => s.toLowerCase() == R11mUuids.service,
          );
          if (!upperName.contains('R11M') && !hasService) {
            return;
          }
        }
        seen[device.deviceId] = device;
        if (!controller.isClosed) {
          controller.add(device);
        }
      },
      onError: (Object e, StackTrace st) {
        if (!controller.isClosed) controller.addError(e, st);
      },
    );

    _scanning = true;
    await _transport.startScan();
    timer = Timer(timeout, () async {
      await stopScan();
      await sub.cancel();
      if (!controller.isClosed) await controller.close();
    });

    try {
      yield* controller.stream;
    } finally {
      timer.cancel();
      await sub.cancel();
      await stopScan();
    }
  }

  Future<void> stopScan() async {
    if (!_scanning) return;
    _scanning = false;
    try {
      await _transport.stopScan();
    } catch (_) {}
  }

  /// Connects directly without OS pairing/bonding and subscribes to
  /// `be940001` (command/history) and `be940003` (live readings).
  Future<void> connect(String deviceId) async {
    if (_connectedDeviceId != null && _connectedDeviceId != deviceId) {
      await disconnect();
    }

    _cmdAcc.clear();
    _liveAcc.clear();
    _liveSubscribed = false;
    _wechatSubscribed = false;
    _preferWriteWithResponse = false;
    _subscribedWithIndications = false;
    _serviceUuid = R11mUuids.service;
    _cmdCharUuid = R11mUuids.commandChar;
    _liveCharUuid = R11mUuids.liveDataChar;
    _cmdCharInfo = null;
    _liveCharInfo = null;
    _wechatServiceUuid = null;
    _wechatStepCharUuid = null;
    _wechatStepCharInfo = null;
    _cmdRxPackets = 0;
    _liveRxPackets = 0;
    _lastCmdRxHex = '';
    _lastWriteError = '';

    await _connSub?.cancel();
    _connSub = _transport.connectionStream(deviceId).listen((connected) {
      debugPrint('[R11M] connState=$connected');
      _isConnected = connected;
      if (!connected) {
        _connectedDeviceId = null;
        _liveSubscribed = false;
        _wechatSubscribed = false;
      }
      if (!_connectionController.isClosed) {
        _connectionController.add(connected);
      }
    });

    await _transport.connect(deviceId);
    _connectedDeviceId = deviceId;
    _isConnected = true;
    if (!_connectionController.isClosed) {
      _connectionController.add(true);
    }

    final services = await _transport.discoverServices(deviceId);
    debugPrint('[R11M] services=${services.map((s) => s.uuid).join(", ")}');
    R11mDiscoveredService? targetService;
    R11mDiscoveredService? wechatService;
    for (final s in services) {
      if (s.uuid.toLowerCase() == R11mUuids.service) {
        targetService = s;
      } else if (R11mUuids.matchesUuid(
        s.uuid,
        R11mUuids.wechatSportService,
        R11mUuids.wechatSportShort,
      )) {
        wechatService = s;
      }
    }
    if (targetService == null) {
      await disconnect();
      throw StateError(
        'Device $deviceId does not expose Yucheng service ${R11mUuids.service}',
      );
    }

    if (wechatService != null) {
      _wechatServiceUuid = wechatService.uuid;
      for (final c in wechatService.characteristics) {
        if (R11mUuids.matchesUuid(
          c.uuid,
          R11mUuids.wechatStepChar,
          R11mUuids.wechatStepShort,
        )) {
          _wechatStepCharUuid = c.uuid;
          _wechatStepCharInfo = c;
          break;
        }
      }
      debugPrint(
        '[R11M] wechat=$_wechatServiceUuid stepChar=${_wechatStepCharInfo?.describe() ?? "none"}',
      );
    }

    _serviceUuid = targetService.uuid;
    for (final c in targetService.characteristics) {
      final lower = c.uuid.toLowerCase();
      if (lower == R11mUuids.commandChar) {
        _cmdCharUuid = c.uuid;
        _cmdCharInfo = c;
      } else if (lower == R11mUuids.liveDataChar) {
        _liveCharUuid = c.uuid;
        _liveCharInfo = c;
      }
    }
    debugPrint(
      '[R11M] service=$_serviceUuid chars=${targetService.characteristics.map((c) => c.describe()).join(", ")}',
    );
    if (_cmdCharInfo != null &&
        !_cmdCharInfo!.writeWithoutResponse &&
        _cmdCharInfo!.write) {
      _preferWriteWithResponse = true;
    }

    await _transport.requestBalancedPriority(deviceId);
    await Future<void>.delayed(const Duration(milliseconds: 120));

    await _cmdSub?.cancel();
    _cmdSub = _transport
        .characteristicValueStream(deviceId, _cmdCharUuid)
        .listen(_onCommandCharBytes);

    await _liveSub?.cancel();
    _liveSub = _transport
        .characteristicValueStream(deviceId, _liveCharUuid)
        .listen(_onLiveCharBytes);

    _subscribedWithIndications = await _subscribeChar(
      deviceId,
      _serviceUuid,
      _cmdCharUuid,
      _cmdCharInfo,
    );
    debugPrint(
      '[R11M] subscribed $_cmdCharUuid indicate=$_subscribedWithIndications writeWithResp=$_preferWriteWithResponse',
    );
    await Future<void>.delayed(const Duration(milliseconds: 150));

    try {
      final liveInd = await _subscribeChar(
        deviceId,
        _serviceUuid,
        _liveCharUuid,
        _liveCharInfo,
      );
      _liveSubscribed = true;
      debugPrint('[R11M] subscribed $_liveCharUuid indicate=$liveInd');
    } catch (e) {
      debugPrint('[R11M] live char subscribe on connect warning: $e');
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  /// Subscribes using notifications or indications according to [charInfo].
  /// Returns true when indications were enabled.
  Future<bool> _subscribeChar(
    String deviceId,
    String serviceUuid,
    String charUuid,
    R11mDiscoveredCharacteristic? charInfo,
  ) async {
    final useIndicateFirst =
        charInfo != null && !charInfo.notify && charInfo.indicate;
    if (useIndicateFirst) {
      await _transport.subscribeIndications(deviceId, serviceUuid, charUuid);
      return true;
    }
    try {
      await _transport.subscribeNotifications(deviceId, serviceUuid, charUuid);
      return false;
    } catch (e) {
      if (charInfo?.indicate == true) {
        debugPrint('[R11M] notify subscribe failed on $charUuid ($e), trying indicate');
        await _transport.subscribeIndications(deviceId, serviceUuid, charUuid);
        return true;
      }
      rethrow;
    }
  }

  Future<void> disconnect() async {
    final id = _connectedDeviceId;
    await _cmdSub?.cancel();
    await _liveSub?.cancel();
    await _wechatSub?.cancel();
    await _connSub?.cancel();
    _cmdSub = null;
    _liveSub = null;
    _wechatSub = null;
    _connSub = null;

    if (id != null) {
      try {
        await _transport.unsubscribe(id, _serviceUuid, _cmdCharUuid);
      } catch (_) {}
      if (_liveSubscribed) {
        try {
          await _transport.unsubscribe(id, _serviceUuid, _liveCharUuid);
        } catch (_) {}
        _liveSubscribed = false;
      }
      if (_wechatSubscribed &&
          _wechatServiceUuid != null &&
          _wechatStepCharUuid != null) {
        try {
          await _transport.unsubscribe(
            id,
            _wechatServiceUuid!,
            _wechatStepCharUuid!,
          );
        } catch (_) {}
        _wechatSubscribed = false;
      }
      try {
        await _transport.disconnect(id);
      } catch (_) {}
    }
    _connectedDeviceId = null;
    _isConnected = false;
    if (!_connectionController.isClosed) {
      _connectionController.add(false);
    }
  }

  String _hexPreview(List<int> bytes, [int limit = 24]) => bytes
      .take(limit)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join(' ');

  void _onCommandCharBytes(Uint8List chunk) {
    _cmdRxPackets++;
    _lastCmdRxHex = _hexPreview(chunk);
    if (_cmdRxPackets <= 40) {
      debugPrint('[R11M] RX cmd #$_cmdRxPackets (${chunk.length}B): $_lastCmdRxHex');
    }
    final frames = _cmdAcc.addChunk(chunk);
    for (final frame in frames) {
      debugPrint(
        '[R11M] cmdFrame ${frame.group.toRadixString(16).padLeft(2, '0')}:'
        '${frame.cmd.toRadixString(16).padLeft(2, '0')} '
        '(${frame.payload.length}B crc=${frame.crcValid}): '
        '${_hexPreview(frame.payload, 16)}',
      );
      if (frame.group == R11mOpcodes.groupDeviceEvent &&
          frame.cmd == R11mOpcodes.cmdLiveTestEnded) {
        _ackLiveEnd();
        _liveController.add(const R11mLiveReading(ended: true));
      } else if (frame.group == R11mOpcodes.groupLive) {
        final live = R11mParsers.parseLiveFrame(frame);
        if (live != null && !_liveController.isClosed) {
          _liveController.add(live);
        }
        // Also emit 06:00 LiveSport frames as step updates.
        final sportSteps = R11mParsers.parseLiveSportFrame(frame);
        if (sportSteps != null && !_liveStepsController.isClosed) {
          _liveStepsController.add(sportSteps);
        }
      }
      // Parse 02:0c (NowStep) replies as live step updates.
      if (frame.group == R11mOpcodes.groupInfo &&
          frame.cmd == R11mOpcodes.cmdNowStep) {
        final nowSteps = R11mParsers.parseNowStep(frame);
        if (nowSteps != null && !_liveStepsController.isClosed) {
          _liveStepsController.add(nowSteps);
        }
      }
      if (!_cmdFramesController.isClosed) {
        _cmdFramesController.add(frame);
      }
    }
  }

  void _onLiveCharBytes(Uint8List chunk) {
    _liveRxPackets++;
    if (_liveRxPackets <= 40) {
      debugPrint(
        '[R11M] RX live #$_liveRxPackets (${chunk.length}B): ${_hexPreview(chunk)}',
      );
    }
    final frames = _liveAcc.addChunk(chunk);
    for (final frame in frames) {
      debugPrint(
        '[R11M] liveFrame ${frame.group.toRadixString(16).padLeft(2, '0')}:'
        '${frame.cmd.toRadixString(16).padLeft(2, '0')} '
        '(${frame.payload.length}B crc=${frame.crcValid}): '
        '${_hexPreview(frame.payload, 16)}',
      );
      if (frame.group == R11mOpcodes.groupHistory &&
          !_cmdFramesController.isClosed) {
        _cmdFramesController.add(frame);
        continue;
      }
      final reading = R11mParsers.parseLiveFrame(frame);
      if (reading != null && !_liveController.isClosed) {
        if (reading.ended) {
          _ackLiveEnd();
        }
        _liveController.add(reading);
      }
      // Also emit 06:00 LiveSport frames from be940003 as step updates.
      final sportSteps = R11mParsers.parseLiveSportFrame(frame);
      if (sportSteps != null && !_liveStepsController.isClosed) {
        _liveStepsController.add(sportSteps);
      }
    }
  }

  void _ackLiveEnd() {
    final id = _connectedDeviceId;
    if (id == null) return;
    unawaited(
      _writeCommand(id, R11mCommands.ackLiveTestEnded()).catchError((_) {}),
    );
  }

  Future<void> _writeCommand(
    String deviceId,
    Uint8List packet, {
    bool? withResponse,
  }) async {
    final useWithResp = withResponse ?? _preferWriteWithResponse;
    final hex = packet
        .take(16)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(' ');
    debugPrint('[R11M] TX (${useWithResp ? "W" : "WNR"}) $hex');
    try {
      if (useWithResp) {
        await _transport.writeWithResponse(
          deviceId,
          _serviceUuid,
          _cmdCharUuid,
          packet,
        );
      } else {
        await _transport.writeWithoutResponse(
          deviceId,
          _serviceUuid,
          _cmdCharUuid,
          packet,
        );
      }
    } catch (e) {
      _lastWriteError = '$e';
      debugPrint('[R11M] TX error (${useWithResp ? "W" : "WNR"}): $e');
      rethrow;
    }
  }

  String _requireConnectedDeviceId() {
    final id = _connectedDeviceId;
    if (id == null || !_isConnected) {
      throw StateError('R11M ring is not connected.');
    }
    return id;
  }

  Future<R11mFrame> _sendAndWait(
    Uint8List packet, {
    required int expectedGroup,
    required int expectedCmd,
    Duration timeout = const Duration(seconds: 6),
    bool? withResponse,
  }) async {
    final id = _requireConnectedDeviceId();
    final future = _cmdFramesController.stream
        .firstWhere(
          (f) => f.group == expectedGroup && f.cmd == expectedCmd,
        )
        .timeout(
          timeout,
          onTimeout: () => throw TimeoutException(
            'No reply for ${expectedGroup.toRadixString(16)}:'
            '${expectedCmd.toRadixString(16)} '
            '(cmdRx=$_cmdRxPackets, liveRx=$_liveRxPackets'
            '${_lastCmdRxHex.isNotEmpty ? ', last=$_lastCmdRxHex' : ''}'
            '${_lastWriteError.isNotEmpty ? ', writeErr=$_lastWriteError' : ''})',
            timeout,
          ),
        );
    await _writeCommand(id, packet, withResponse: withResponse);
    return future;
  }

  Future<void> syncTime([DateTime? localNow]) async {
    final reply = await _sendAndWait(
      R11mCommands.setTime(localNow ?? DateTime.now()),
      expectedGroup: R11mOpcodes.groupSetting,
      expectedCmd: R11mOpcodes.cmdSetTime,
    );
    if (reply.statusByte != R11mStatus.ok && reply.payload.isNotEmpty) {
      throw StateError('Set time failed with status 0x${reply.statusByte.toRadixString(16)}');
    }
  }

  Future<void> setAutoMonitor({
    bool enabled = true,
    int intervalMinutes = 15,
  }) async {
    final reply = await _sendAndWait(
      R11mCommands.setAutoMonitor(
        enabled: enabled,
        intervalMinutes: intervalMinutes,
      ),
      expectedGroup: R11mOpcodes.groupSetting,
      expectedCmd: R11mOpcodes.cmdSetAutoMonitor,
    );
    if (reply.statusByte == R11mStatus.unsupported) {
      throw UnsupportedError('Auto-monitor command unsupported on device');
    }
  }

  Future<R11mDeviceInfo> getDeviceInfo() async {
    try {
      final reply = await _sendAndWait(
        R11mCommands.getDeviceInfo(),
        expectedGroup: R11mOpcodes.groupInfo,
        expectedCmd: R11mOpcodes.cmdDeviceInfo,
        timeout: const Duration(seconds: 4),
      );
      return R11mParsers.parseDeviceInfo(reply.payload);
    } on TimeoutException {
      // Retry with the opposite write mode in case Android GATT requires W or WNR.
      final altWithResponse = !_preferWriteWithResponse;
      try {
        final reply = await _sendAndWait(
          R11mCommands.getDeviceInfo(),
          expectedGroup: R11mOpcodes.groupInfo,
          expectedCmd: R11mOpcodes.cmdDeviceInfo,
          timeout: const Duration(seconds: 3),
          withResponse: altWithResponse,
        );
        _preferWriteWithResponse = altWithResponse;
        return R11mParsers.parseDeviceInfo(reply.payload);
      } catch (e) {
        debugPrint('[R11M] getDeviceInfo altWithResponse=$altWithResponse failed: $e');
        if (_cmdRxPackets == 0 &&
            !_subscribedWithIndications &&
            _cmdCharInfo?.indicate == true) {
          final id = _connectedDeviceId;
          if (id != null) {
            try {
              await _transport.subscribeIndications(
                id,
                _serviceUuid,
                _cmdCharUuid,
              );
              _subscribedWithIndications = true;
              await Future<void>.delayed(const Duration(milliseconds: 200));
            } catch (subErr) {
              debugPrint('[R11M] switch to indicate failed: $subErr');
            }
          }
        }
        final reply = await _sendAndWait(
          R11mCommands.getDeviceInfo(),
          expectedGroup: R11mOpcodes.groupInfo,
          expectedCmd: R11mOpcodes.cmdDeviceInfo,
          timeout: const Duration(seconds: 4),
        );
        return R11mParsers.parseDeviceInfo(reply.payload);
      }
    }
  }

  Future<Uint8List> getSupportFunction() async {
    final reply = await _sendAndWait(
      R11mCommands.getSupportFunction(),
      expectedGroup: R11mOpcodes.groupInfo,
      expectedCmd: R11mOpcodes.cmdSupportFunction,
    );
    return reply.payload;
  }

  Future<String> getDeviceName() async {
    final reply = await _sendAndWait(
      R11mCommands.getDeviceName(),
      expectedGroup: R11mOpcodes.groupInfo,
      expectedCmd: R11mOpcodes.cmdDeviceName,
    );
    return R11mParsers.parseDeviceName(reply.payload);
  }

  /// Subscribes to the passive WeChat Sport (`fee7` -> `fea1`) step stream
  /// and performs an initial read so cumulative daily steps appear immediately.
  Future<R11mLiveSteps?> startLiveSteps() async {
    final id = _connectedDeviceId;
    final svc = _wechatServiceUuid;
    final chr = _wechatStepCharUuid;
    if (id == null || !_isConnected || svc == null || chr == null) {
      debugPrint(
        '[R11M] WeChat Sport fee7/fea1 unavailable (connected=$_isConnected, hasStream=$hasWechatStepStream)',
      );
      return null;
    }

    if (!_wechatSubscribed) {
      await _wechatSub?.cancel();
      _wechatSub = _transport.characteristicValueStream(id, chr).listen((bytes) {
        debugPrint('[R11M] RX fea1 (${bytes.length}B): ${_hexPreview(bytes)}');
        final parsed = R11mParsers.parseWechatFea1(bytes);
        if (parsed != null && !_liveStepsController.isClosed) {
          _liveStepsController.add(parsed);
        }
      });
      await _subscribeChar(id, svc, chr, _wechatStepCharInfo);
      _wechatSubscribed = true;
      debugPrint('[R11M] subscribed wechat $chr');
    }

    if (_wechatStepCharInfo?.read != false) {
      try {
        final raw = await _transport.readCharacteristic(id, svc, chr);
        debugPrint('[R11M] READ fea1 (${raw.length}B): ${_hexPreview(raw)}');
        final parsed = R11mParsers.parseWechatFea1(raw);
        if (parsed != null && !_liveStepsController.isClosed) {
          _liveStepsController.add(parsed);
          unawaited(
            _writeCommand(
              id,
              R11mCommands.setRealSportData(enabled: true, intervalSeconds: 3),
            ).catchError((_) {}),
          );
          return parsed;
        }
      } catch (e) {
        debugPrint('[R11M] READ fea1 warning: $e');
      }
    }
    unawaited(
      _writeCommand(
        id,
        R11mCommands.setRealSportData(enabled: true, intervalSeconds: 3),
      ).catchError((_) {}),
    );
    unawaited(
      _writeCommand(id, R11mCommands.getNowStep()).catchError((_) {}),
    );
    return null;
  }

  /// Switches the BLE link back to balanced low-power mode when idle.
  Future<void> setLowPowerMode() async {
    final id = _connectedDeviceId;
    if (id != null && _isConnected) {
      await _transport.requestBalancedPriority(id);
    }
  }

  /// Unsubscribes from the WeChat Sport (`fea1`) stream when leaving foreground.
  Future<void> stopLiveSteps() async {
    await _wechatSub?.cancel();
    _wechatSub = null;
    final id = _connectedDeviceId;
    final svc = _wechatServiceUuid;
    final chr = _wechatStepCharUuid;
    if (id != null && _isConnected) {
      unawaited(
        _writeCommand(
          id,
          R11mCommands.setRealSportData(enabled: false, intervalSeconds: 1),
        ).catchError((_) {}),
      );
    }
    if (_wechatSubscribed && id != null && svc != null && chr != null) {
      try {
        await _transport.unsubscribe(id, svc, chr);
      } catch (_) {}
    }
    _wechatSubscribed = false;
  }

  Future<void> startLiveMeasurement(LiveMeasureType type) async {
    final id = _requireConnectedDeviceId();
    if (!_liveSubscribed) {
      debugPrint(
        '[R11M] enabling live stream ${_liveCharInfo?.describe() ?? _liveCharUuid}',
      );
      try {
        await _subscribeChar(id, _serviceUuid, _liveCharUuid, _liveCharInfo);
        _liveSubscribed = true;
      } catch (e) {
        debugPrint('[R11M] live char subscribe warning: $e');
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
      if (!_isConnected) {
        throw StateError(
          'Ring disconnected while enabling live channel (${_liveCharInfo?.describe() ?? _liveCharUuid})',
        );
      }
    }
    await _writeCommand(
      id,
      R11mCommands.liveMeasurement(start: true, type: type),
    );
    debugPrint('[R11M] started live ${type.name}');
  }

  Future<void> stopLiveMeasurement(LiveMeasureType type) async {
    final id = _requireConnectedDeviceId();
    await _writeCommand(
      id,
      R11mCommands.liveMeasurement(start: false, type: type),
    );
  }

  /// 3-step non-destructive Group `05` history bucket pull:
  /// 1. Send `05 <queryCmd>` and check header length (`<10` => empty).
  /// 2. Concatenate all `05 <dataCmd>` payloads (no per-chunk ACK).
  /// 3. Verify `05 80` CRC-16/CCITT-FALSE and reply `05 80 [0x00]` (or `[0x04]`).
  Future<Uint8List> _syncHistoryBucket({
    required int queryCmd,
    required int dataCmd,
    Duration bucketTimeout = const Duration(seconds: 25),
  }) async {
    final id = _requireConnectedDeviceId();
    final builder = BytesBuilder(copy: false);
    final done = Completer<Uint8List>();
    var headerSeen = false;
    var dataFrameCount = 0;
    R11mHistoryHeader? header;
    final seenFrames = <String>[];

    late StreamSubscription<R11mFrame> sub;
    sub = _cmdFramesController.stream.listen((frame) {
      seenFrames.add(
        '${frame.group.toRadixString(16).padLeft(2, '0')}:'
        '${frame.cmd.toRadixString(16).padLeft(2, '0')}'
        '(${frame.payload.length}B${frame.crcValid ? '' : ',badcrc'})',
      );
      if (frame.group != R11mOpcodes.groupHistory) return;

      if (!headerSeen && frame.cmd == queryCmd) {
        headerSeen = true;
        header = R11mParsers.parseHistoryHeader(frame.payload);
        debugPrint(
          '[R11M] bucket 0x${queryCmd.toRadixString(16)} header: '
          'rec=${header!.recordCount}, pkts=${header!.totalPackets}, bytes=${header!.totalBytes}',
        );
        if (header!.isEmpty) {
          // Allow any immediate trailing 05 80 for this empty bucket to drain.
          Future<void>.delayed(const Duration(milliseconds: 80), () {
            if (!done.isCompleted) done.complete(Uint8List(0));
          });
        }
        return;
      }

      if (!headerSeen) return;

      if (frame.cmd == dataCmd) {
        dataFrameCount++;
        builder.add(frame.payload);
        return;
      }

      if (frame.cmd == R11mOpcodes.cmdHistorySyncEnd) {
        final summary = R11mParsers.parseHistoryEndSummary(frame.payload);
        final assembled = builder.toBytes();
        if (header?.isEmpty == true ||
            (summary.expectedBytes == 0 && assembled.isEmpty)) {
          if (!done.isCompleted) done.complete(Uint8List(0));
          return;
        }
        final actualCrc = crc16CcittFalse(assembled);
        final crcMatched = actualCrc == summary.expectedCrc16;
        debugPrint(
          '[R11M] bucket 0x${queryCmd.toRadixString(16)} end: '
          'pkts=$dataFrameCount/${summary.packetCount} '
          'bytes=${assembled.length}/${summary.expectedBytes} '
          'crc=0x${actualCrc.toRadixString(16)}/0x${summary.expectedCrc16.toRadixString(16)}',
        );

        unawaited(
          _writeCommand(
            id,
            R11mCommands.ackHistorySync(crcMatched: crcMatched),
          ).catchError((_) {}),
        );

        if (!done.isCompleted) {
          if (crcMatched) {
            done.complete(assembled);
          } else {
            final hdrDesc = header == null
                ? 'none'
                : 'rec=${header!.recordCount},pkts=${header!.totalPackets},bytes=${header!.totalBytes}';
            done.completeError(
              StateError(
                'History bucket 0x${queryCmd.toRadixString(16)} CRC mismatch: '
                'expected 0x${summary.expectedCrc16.toRadixString(16)} '
                '(${summary.expectedBytes}B/${summary.packetCount}pkts), '
                'got 0x${actualCrc.toRadixString(16)} (${assembled.length}B). '
                'hdr=[$hdrDesc] frames=${seenFrames.take(12).join(",")}',
              ),
            );
          }
        }
      }
    });

    try {
      await _writeCommand(id, R11mCommands.queryHistory(queryCmd));
      return await done.future.timeout(bucketTimeout);
    } finally {
      await sub.cancel();
    }
  }

  /// Syncs time, device info, and all 4 active Group `05` history buckets
  /// without ever deleting records from the ring.
  Future<R11mSyncResult> syncAll({
    bool syncClock = true,
    int? autoMonitorIntervalMinutes,
    void Function(String stage)? onProgress,
  }) async {
    final connId = _connectedDeviceId;
    if (connId != null) {
      await _transport.requestHighPriority(connId);
    }
    try {
    onProgress?.call('Reading device info...');
    final deviceInfo = await getDeviceInfo();
    final bucketErrors = <String>[];
    Uint8List? supportBytes;
    try {
      supportBytes = await getSupportFunction();
    } catch (e) {
      debugPrint('[R11M] getSupportFunction warning: $e');
    }

    if (syncClock) {
      onProgress?.call('Syncing ring clock...');
      try {
        await syncTime();
      } catch (e) {
        debugPrint('[R11M] syncTime warning: $e');
        bucketErrors.add('Clock: $e');
      }
    }

    if (autoMonitorIntervalMinutes != null) {
      try {
        await setAutoMonitor(
          enabled: true,
          intervalMinutes: autoMonitorIntervalMinutes,
        );
      } catch (e) {
        debugPrint('[R11M] setAutoMonitor warning: $e');
      }
    }

    Future<Uint8List> pullBucket({
      required String label,
      required String stage,
      required int queryCmd,
      required int dataCmd,
    }) async {
      onProgress?.call(stage);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      try {
        return await _syncHistoryBucket(queryCmd: queryCmd, dataCmd: dataCmd);
      } catch (e) {
        debugPrint('[R11M] $label bucket error: $e');
        bucketErrors.add('$label: $e');
        if (!_isConnected) rethrow;
        return Uint8List(0);
      }
    }

    final sportBytes = await pullBucket(
      label: 'Steps',
      stage: 'Syncing steps & sport...',
      queryCmd: R11mOpcodes.cmdQuerySport,
      dataCmd: R11mOpcodes.cmdDataSport,
    );
    final sleepBytes = await pullBucket(
      label: 'Sleep',
      stage: 'Syncing sleep stages...',
      queryCmd: R11mOpcodes.cmdQuerySleep,
      dataCmd: R11mOpcodes.cmdDataSleep,
    );
    final hrBytes = await pullBucket(
      label: 'HR',
      stage: 'Syncing heart rate...',
      queryCmd: R11mOpcodes.cmdQueryHr,
      dataCmd: R11mOpcodes.cmdDataHr,
    );
    final allBytes = await pullBucket(
      label: 'SpO2',
      stage: 'Syncing SpO2 & vitals...',
      queryCmd: R11mOpcodes.cmdQueryHistoryAll,
      dataCmd: R11mOpcodes.cmdDataHistoryAll,
    );

    if (bucketErrors.length >= 4) {
      throw StateError(bucketErrors.join(' | '));
    }

    final sportRecords = R11mParsers.parseSportHistory(sportBytes);
    final sleepSessions = R11mParsers.parseSleepHistory(sleepBytes);
    final hrRecords = R11mParsers.parseHrHistory(hrBytes);
    final historyAllRecords = R11mParsers.parseHistoryAll(allBytes);
    _logDecodedSportAndHistory(sportRecords, historyAllRecords);

    return R11mSyncResult(
      deviceInfo: deviceInfo,
      sportRecords: sportRecords,
      sleepSessions: sleepSessions,
      hrRecords: hrRecords,
      historyAllRecords: historyAllRecords,
      bucketErrors: bucketErrors,
      supportFunction: supportBytes ?? const [],
      rawSportBytes: sportBytes,
      rawSleepBytes: sleepBytes,
      rawHrBytes: hrBytes,
      rawHistoryAllBytes: allBytes,
    );
    } finally {
      if (connId != null && _isConnected) {
        await _transport.requestBalancedPriority(connId);
      }
    }
  }

  void _logDecodedSportAndHistory(
    List<R11mSportRecord> sports,
    List<R11mHistoryAllRecord> historyAll,
  ) {
    for (var i = 0; i < sports.length; i++) {
      final s = sports[i];
      final dt0 = ringSecondsToLocalDateTime(s.startS);
      final dt1 = ringSecondsToLocalDateTime(s.endS);
      debugPrint(
        '[R11M] 05:11 #$i ${dt0.toIso8601String()}..${dt1.toIso8601String()} '
        'steps=${s.steps} dist=${s.distanceM}m cal=${s.calories}',
      );
    }
    final withSteps = historyAll.where((h) => h.steps > 0).toList();
    final startIdx = withSteps.length > 10 ? withSteps.length - 10 : 0;
    for (var i = startIdx; i < withSteps.length; i++) {
      final h = withSteps[i];
      final dt = ringSecondsToLocalDateTime(h.startS);
      debugPrint(
        '[R11M] 05:18 #$i ${dt.toIso8601String()} '
        'steps=${h.steps} hr=${h.hr} spo2=${h.spo2} bp=${h.sbp}/${h.dbp}',
      );
    }
  }

  /// Lightweight non-destructive poll of `05 02` (Steps/Sport) used while
  /// the app is actively open in the foreground.
  Future<R11mSyncResult> syncStepsForeground() async {
    final bucketErrors = <String>[];
    Uint8List sportBytes = Uint8List(0);

    try {
      sportBytes = await _syncHistoryBucket(
        queryCmd: R11mOpcodes.cmdQuerySport,
        dataCmd: R11mOpcodes.cmdDataSport,
        bucketTimeout: const Duration(seconds: 10),
      );
    } catch (e) {
      bucketErrors.add('Steps: $e');
      if (!_isConnected) rethrow;
    }

    final sportRecords = R11mParsers.parseSportHistory(sportBytes);
    _logDecodedSportAndHistory(sportRecords, const []);

    return R11mSyncResult(
      sportRecords: sportRecords,
      sleepSessions: const [],
      hrRecords: const [],
      historyAllRecords: const [],
      bucketErrors: bucketErrors,
      rawSportBytes: sportBytes,
      rawHistoryAllBytes: const [],
    );
  }

  Future<void> dispose() async {
    await disconnect();
    await _cmdFramesController.close();
    await _liveController.close();
    await _liveStepsController.close();
    await _connectionController.close();
  }
}
