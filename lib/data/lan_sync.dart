import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../ble/r11m_protocol.dart';
import 'app_settings.dart';
import 'local_db.dart';

class DiscoveredLanPeer {
  const DiscoveredLanPeer({
    required this.name,
    required this.url,
    required this.platform,
  });

  final String name;
  final String url;
  final String platform;
}

class LanPairResult {
  const LanPairResult({
    required this.peerUrl,
    required this.peerName,
    required this.authToken,
  });

  final String peerUrl;
  final String peerName;
  final String authToken;
}

class LanSyncResult {
  const LanSyncResult({
    required this.pulledRecords,
    required this.pushedRecords,
    required this.peerName,
  });

  final int pulledRecords;
  final int pushedRecords;
  final String peerName;
}

/// Direct local-Wi-Fi peer-to-peer sync between Computer and Phone apps.
///
/// Pairing is established once from Settings using a 6-digit PIN (`POST /pair`),
/// exchanging a shared bearer token. Subsequent syncs run bidirectionally over
/// the local network using deduplicated JSON payloads (never raw `.sqlite` files).
class LanSyncService {
  LanSyncService({
    required this.db,
    required this.deviceName,
    required this.pairPin,
    required this.authToken,
    this.onDataReceived,
    this.onPeerPaired,
  });

  static const int defaultPort = 48231;
  static const int discoveryUdpPort = 48232;

  final HealthStore db;
  final String deviceName;
  final String pairPin;
  final String authToken;
  final Future<void> Function()? onDataReceived;
  final Future<void> Function(LanPairResult peer)? onPeerPaired;

  HttpServer? _server;
  RawDatagramSocket? _udpResponder;

  int? get boundPort => _server?.port;
  bool get isRunning => _server != null;

  static String generatePin() {
    final rng = math.Random.secure();
    return (100000 + rng.nextInt(900000)).toString();
  }

  static String generateToken() {
    final rng = math.Random.secure();
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return List.generate(32, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  static String defaultDeviceName() {
    try {
      final host = Platform.localHostname;
      if (host.isNotEmpty) return host;
    } catch (_) {}
    return Platform.isAndroid ? 'Android Phone' : 'Linux Computer';
  }

  static Future<List<String>> localIpv4Addresses() async {
    final out = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !out.contains(addr.address)) {
            out.add(addr.address);
          }
        }
      }
    } catch (_) {}
    return out;
  }

  Future<void> start({int port = defaultPort}) async {
    if (_server != null) return;

    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    } catch (_) {
      // Fallback to ephemeral port if default port is already taken.
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }

    _server!.listen((req) => unawaited(_handleHttp(req)));

    // Optional UDP discovery responder so peers on the same LAN find each other.
    try {
      _udpResponder = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryUdpPort,
        reuseAddress: true,
      );
      _udpResponder!.broadcastEnabled = true;
      _udpResponder!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dgram = _udpResponder?.receive();
        if (dgram == null) return;
        final msg = utf8.decode(dgram.data, allowMalformed: true).trim();
        if (msg == 'R11M_DISCOVER_V1') {
          final reply = jsonEncode({
            'type': 'R11M_PEER_V1',
            'name': deviceName,
            'port': _server?.port ?? port,
            'platform': Platform.operatingSystem,
          });
          _udpResponder?.send(
            utf8.encode(reply),
            dgram.address,
            dgram.port,
          );
        }
      });
    } catch (_) {
      // Discovery socket is best-effort; manual IP/port pairing always works.
    }
  }

  Future<void> stop() async {
    _udpResponder?.close();
    _udpResponder = null;
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handleHttp(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && path == '/ping') {
        await _sendJson(req.response, HttpStatus.ok, {
          'ok': true,
          'name': deviceName,
          'platform': Platform.operatingSystem,
        });
        return;
      }

      if (req.method == 'POST' && path == '/pair') {
        final body = await utf8.decoder.bind(req).join();
        final decoded = jsonDecode(body);
        if (decoded is! Map<String, dynamic>) {
          await _sendJson(req.response, HttpStatus.badRequest, {
            'error': 'Invalid pairing payload',
          });
          return;
        }
        final pin = (decoded['pin'] as String? ?? '').trim();
        if (pin != pairPin) {
          await _sendJson(req.response, HttpStatus.forbidden, {
            'error': 'Invalid pairing PIN',
          });
          return;
        }
        final initiatorUrl = (decoded['initiator_url'] as String? ?? '').trim();
        final initiatorToken =
            (decoded['initiator_token'] as String? ?? '').trim();
        final initiatorName =
            (decoded['initiator_name'] as String? ?? 'Peer').trim();
        if (initiatorUrl.isNotEmpty &&
            initiatorToken.isNotEmpty &&
            onPeerPaired != null) {
          await onPeerPaired!(
            LanPairResult(
              peerUrl: normalizePeerUrl(initiatorUrl),
              peerName: initiatorName,
              authToken: initiatorToken,
            ),
          );
        }
        await _sendJson(req.response, HttpStatus.ok, {
          'name': deviceName,
          'token': authToken,
        });
        return;
      }

      // All sync routes require valid shared bearer token from pairing.
      final headerToken = req.headers.value('x-r11m-token');
      if (headerToken != authToken) {
        await _sendJson(req.response, HttpStatus.unauthorized, {
          'error': 'Unauthorized peer token',
        });
        return;
      }

      if (req.method == 'GET' && path == '/sync/export') {
        final bundle = await exportAllAsJsonMap(db);
        await _sendJson(req.response, HttpStatus.ok, {
          'name': deviceName,
          ...bundle,
        });
        return;
      }

      if (req.method == 'POST' && path == '/sync/push') {
        final body = await utf8.decoder.bind(req).join();
        final decoded = jsonDecode(body);
        if (decoded is! Map<String, dynamic>) {
          await _sendJson(req.response, HttpStatus.badRequest, {
            'error': 'Invalid sync bundle',
          });
          return;
        }
        final stats = await importFromJsonMap(db, decoded);
        if (onDataReceived != null) {
          await onDataReceived!();
        }
        await _sendJson(req.response, HttpStatus.ok, {
          'ok': true,
          'imported': stats.total + ((decoded['daily_tags'] as List?)?.length ?? 0),
        });
        return;
      }

      await _sendJson(req.response, HttpStatus.notFound, {'error': 'Not found'});
    } catch (e) {
      try {
        await _sendJson(req.response, HttpStatus.internalServerError, {
          'error': e.toString(),
        });
      } catch (_) {}
    }
  }

  static Future<void> _sendJson(
    HttpResponse response,
    int statusCode,
    Map<String, dynamic> payload,
  ) async {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(payload));
    await response.close();
  }

  /// Discovers R11M desktop/phone peers on the local Wi-Fi subnet via UDP broadcast.
  static Future<List<DiscoveredLanPeer>> discoverPeers({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final peers = <String, DiscoveredLanPeer>{};
    final localIps = await localIpv4Addresses();

    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;

      final sub = sock.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dgram = sock?.receive();
        if (dgram == null) return;
        final ip = dgram.address.address;
        if (localIps.contains(ip)) return;
        try {
          final map = jsonDecode(utf8.decode(dgram.data));
          if (map is Map<String, dynamic> && map['type'] == 'R11M_PEER_V1') {
            final port = (map['port'] as num?)?.toInt() ?? defaultPort;
            final url = 'http://$ip:$port';
            peers[url] = DiscoveredLanPeer(
              name: map['name'] as String? ?? ip,
              url: url,
              platform: map['platform'] as String? ?? 'unknown',
            );
          }
        } catch (_) {}
      });

      final payload = utf8.encode('R11M_DISCOVER_V1');
      sock.send(payload, InternetAddress('255.255.255.255'), discoveryUdpPort);
      for (final ip in localIps) {
        final parts = ip.split('.');
        if (parts.length == 4) {
          sock.send(
            payload,
            InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'),
            discoveryUdpPort,
          );
        }
      }

      await Future<void>.delayed(timeout);
      await sub.cancel();
    } catch (_) {
      // Ignore broadcast errors on restricted networks.
    } finally {
      sock?.close();
    }
    return peers.values.toList();
  }

  static String normalizePeerUrl(String hostOrUrl, {int defaultPort = defaultPort}) {
    var trimmed = hostOrUrl.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    final uri = Uri.parse(trimmed);
    final port = uri.hasPort ? uri.port : defaultPort;
    return 'http://${uri.host}:$port';
  }

  /// Performs first-time pairing with a peer on the same network via its PIN.
  static Future<LanPairResult> pairWithPeer({
    required String hostOrUrl,
    required String pin,
    String? initiatorName,
    String? initiatorUrl,
    String? initiatorToken,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final baseUrl = normalizePeerUrl(hostOrUrl);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.postUrl(Uri.parse('$baseUrl/pair'));
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'pin': pin.trim(),
          'initiator_name': ?initiatorName,
          'initiator_url': ?initiatorUrl,
          'initiator_token': ?initiatorToken,
        }),
      );
      final resp = await req.close().timeout(timeout);
      final body = await utf8.decoder.bind(resp).join();
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      if (resp.statusCode != HttpStatus.ok) {
        throw StateError(decoded['error'] as String? ?? 'Pairing rejected');
      }
      return LanPairResult(
        peerUrl: baseUrl,
        peerName: decoded['name'] as String? ?? baseUrl,
        authToken: decoded['token'] as String,
      );
    } on TimeoutException {
      throw StateError(
        'Timed out reaching $baseUrl. Ensure both devices are on the same Wi-Fi '
        'and port ${Uri.parse(baseUrl).port} is not blocked by a firewall.',
      );
    } on SocketException catch (e) {
      throw StateError(
        'Could not reach $baseUrl (${e.message}). Ensure both devices are on '
        'the same Wi-Fi and port ${Uri.parse(baseUrl).port} is open '
        '(or try pairing in the opposite direction: Write on Phone, Enter on PC).',
      );
    } finally {
      client.close();
    }
  }

  /// Runs a bidirectional pull + push sync with a paired peer on the LAN.
  static Future<LanSyncResult> syncBidirectional({
    required HealthStore db,
    required String peerUrl,
    required String peerToken,
    String peerName = 'Peer',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final baseUrl = normalizePeerUrl(peerUrl);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      // 1. Pull records from peer
      final getReq = await client.getUrl(Uri.parse('$baseUrl/sync/export'));
      getReq.headers.set('x-r11m-token', peerToken);
      final getResp = await getReq.close().timeout(timeout);
      final getBody = await utf8.decoder.bind(getResp).join();
      final pulledMap = jsonDecode(getBody) as Map<String, dynamic>;
      if (getResp.statusCode != HttpStatus.ok) {
        throw StateError(pulledMap['error'] as String? ?? 'LAN pull failed');
      }

      final remoteName = pulledMap['name'] as String? ?? peerName;
      final pullStats = await importFromJsonMap(db, pulledMap);
      final pulledCount = pullStats.total +
          ((pulledMap['daily_tags'] as List?)?.length ?? 0);

      // 2. Push local records to peer
      final localBundle = await exportAllAsJsonMap(db);
      final postReq = await client.postUrl(Uri.parse('$baseUrl/sync/push'));
      postReq.headers.contentType = ContentType.json;
      postReq.headers.set('x-r11m-token', peerToken);
      postReq.write(jsonEncode(localBundle));
      final postResp = await postReq.close().timeout(timeout);
      final postBody = await utf8.decoder.bind(postResp).join();
      final pushMap = jsonDecode(postBody) as Map<String, dynamic>;
      if (postResp.statusCode != HttpStatus.ok) {
        throw StateError(pushMap['error'] as String? ?? 'LAN push failed');
      }

      return LanSyncResult(
        pulledRecords: pulledCount,
        pushedRecords: (pushMap['imported'] as num?)?.toInt() ?? 0,
        peerName: remoteName,
      );
    } finally {
      client.close();
    }
  }

  static Future<Map<String, dynamic>> exportAllAsJsonMap(HealthStore db) async {
    const minTs = 0;
    const maxTs = 0x7FFFFFFF;
    final hrs = await db.getHrSamplesInRange(minTs, maxTs);
    final spo2s = await db.getSpo2SamplesInRange(minTs, maxTs);
    final sports = await db.getSportIntervalsInRange(minTs, maxTs);
    final sleeps = await db.getSleepSessions(limit: 10000);
    final tags = await db.getAllTagRecords();
    final batteries = await db.getBatterySamples(limit: 1000);
    final syncLogs = await db.getSyncLogs(limit: 200);
    final settings = AppSettings.fromJsonString(await db.getPref('app_settings'));
    Map<String, dynamic>? liveDailySteps;
    final rawLiveSteps = await db.getPref('live_daily_steps');
    if (rawLiveSteps != null && rawLiveSteps.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLiveSteps);
        if (decoded is Map<String, dynamic>) {
          liveDailySteps = decoded;
        }
      } catch (_) {}
    }

    return {
      'shared_settings': settings.toSharedJsonMap(),
      'live_daily_steps': ?liveDailySteps,
      'hr': [
        for (final h in hrs)
          {'timestamp_s': h.timestampS, 'type': h.type, 'bpm': h.bpm},
      ],
      'spo2': [
        for (final s in spo2s)
          {
            'timestamp_s': s.timestampS,
            'spo2': s.spo2,
            if (s.sbp != null) 'sbp': s.sbp,
            if (s.dbp != null) 'dbp': s.dbp,
          },
      ],
      'sport': [
        for (final sp in sports)
          {
            'start_s': sp.startS,
            'end_s': sp.endS,
            'steps': sp.steps,
            'distance_m': sp.distanceM,
            'calories': sp.calories,
          },
      ],
      'sleep_sessions': [
        for (final sl in sleeps)
          {
            'start_s': sl.startS,
            'end_s': sl.endS,
            'rem_s': sl.remS,
            'deep_s': sl.deepS,
            'light_s': sl.lightS,
            'stages': [
              for (final st in sl.stages)
                {
                  'stage_type': st.stageType,
                  'start_s': st.startS,
                  'duration_s': st.durationS,
                },
            ],
          },
      ],
      'daily_tags': [
        for (final t in tags)
          {
            'day_key': t.dayKey,
            'tag': t.tag,
            'active': t.active,
            'updated_at_s': t.updatedAtS,
          },
      ],
      'battery': [
        for (final b in batteries)
          {
            'timestamp_s': b.timestampS,
            'battery_pct': b.batteryPct,
            'battery_state': b.batteryState,
            'device_id': b.deviceId,
            'source': b.source,
          },
      ],
      'sync_logs': [
        for (final l in syncLogs)
          {
            'sync_id': l.syncId,
            'timestamp_s': l.timestampS,
            'device_id': l.deviceId,
            'firmware_version': ?l.firmwareVersion,
            'battery_pct': ?l.batteryPct,
            'battery_state': ?l.batteryState,
            'support_hex': ?l.supportHex,
            'sport_b64': l.sportB64,
            'sleep_b64': l.sleepB64,
            'hr_b64': l.hrB64,
            'history_all_b64': l.historyAllB64,
            'summary_json': l.summaryJson,
          },
      ],
    };
  }

  static Future<SyncInsertStats> importFromJsonMap(
    HealthStore db,
    Map<String, dynamic> map,
  ) async {
    final remoteSettings = map['shared_settings'];
    if (remoteSettings is Map<String, dynamic>) {
      final localSettings = AppSettings.fromJsonString(
        await db.getPref('app_settings'),
      );
      final merged = localSettings.mergeShared(remoteSettings);
      if (merged.updatedAtMs != localSettings.updatedAtMs) {
        await db.setPref('app_settings', merged.encode());
      }
    }

    final remoteLiveSteps = map['live_daily_steps'];
    if (remoteLiveSteps is Map<String, dynamic>) {
      final remoteDay = remoteLiveSteps['day_key'] as String? ?? '';
      final remoteSteps = (remoteLiveSteps['steps'] as num?)?.toInt() ?? 0;
      if (remoteDay.isNotEmpty && remoteSteps > 0) {
        var shouldSave = true;
        final rawLocal = await db.getPref('live_daily_steps');
        if (rawLocal != null && rawLocal.isNotEmpty) {
          try {
            final localMap = jsonDecode(rawLocal);
            if (localMap is Map<String, dynamic>) {
              final localDay = localMap['day_key'] as String? ?? '';
              final localSteps = (localMap['steps'] as num?)?.toInt() ?? 0;
              if (localDay.compareTo(remoteDay) > 0 ||
                  (localDay == remoteDay && localSteps >= remoteSteps)) {
                shouldSave = false;
              }
            }
          } catch (_) {}
        }
        if (shouldSave) {
          await db.setPref('live_daily_steps', jsonEncode(remoteLiveSteps));
        }
      }
    }

    final hrs = <R11mHrRecord>[
      for (final item in (map['hr'] as List? ?? const []))
        if (item is Map<String, dynamic>)
          R11mHrRecord(
            timestampS: (item['timestamp_s'] as num).toInt(),
            type: (item['type'] as num? ?? 0).toInt(),
            bpm: (item['bpm'] as num).toInt(),
          ),
    ];

    final spo2s = <Spo2Sample>[
      for (final item in (map['spo2'] as List? ?? const []))
        if (item is Map<String, dynamic>)
          Spo2Sample(
            timestampS: (item['timestamp_s'] as num).toInt(),
            spo2: (item['spo2'] as num).toInt(),
            sbp: (item['sbp'] as num?)?.toInt(),
            dbp: (item['dbp'] as num?)?.toInt(),
          ),
    ];

    final sports = <R11mSportRecord>[
      for (final item in (map['sport'] as List? ?? const []))
        if (item is Map<String, dynamic>)
          R11mSportRecord(
            startS: (item['start_s'] as num).toInt(),
            endS: (item['end_s'] as num).toInt(),
            steps: (item['steps'] as num).toInt(),
            distanceM: (item['distance_m'] as num).toInt(),
            calories: (item['calories'] as num).toInt(),
          ),
    ];

    final sleeps = <R11mSleepSession>[
      for (final item in (map['sleep_sessions'] as List? ?? const []))
        if (item is Map<String, dynamic>)
          R11mSleepSession(
            startS: (item['start_s'] as num).toInt(),
            endS: (item['end_s'] as num).toInt(),
            remS: (item['rem_s'] as num).toInt(),
            deepS: (item['deep_s'] as num).toInt(),
            lightS: (item['light_s'] as num).toInt(),
            stages: [
              for (final st in (item['stages'] as List? ?? const []))
                if (st is Map<String, dynamic>)
                  R11mSleepStage(
                    stageType: (st['stage_type'] as num).toInt(),
                    startS: (st['start_s'] as num).toInt(),
                    durationS: (st['duration_s'] as num).toInt(),
                  ),
            ],
          ),
    ];

    final tags = <DailyTagRecord>[
      for (final item in (map['daily_tags'] as List? ?? const []))
        if (item is Map<String, dynamic>)
          DailyTagRecord(
            dayKey: item['day_key'] as String,
            tag: item['tag'] as String,
            active: item['active'] as bool? ?? true,
            updatedAtS: (item['updated_at_s'] as num).toInt(),
          ),
    ];

    final batteries = <BatterySample>[
      for (final item in (map['battery'] as List? ?? const []))
        if (item is Map<String, dynamic>)
          BatterySample(
            timestampS: (item['timestamp_s'] as num).toInt(),
            batteryPct: (item['battery_pct'] as num).toInt(),
            batteryState: (item['battery_state'] as num? ?? 0).toInt(),
            deviceId: item['device_id'] as String? ?? '',
            source: item['source'] as String? ?? 'sync',
          ),
    ];

    final syncLogs = <SyncLogRecord>[
      for (final item in (map['sync_logs'] as List? ?? const []))
        if (item is Map<String, dynamic>)
          SyncLogRecord(
            syncId: item['sync_id'] as String,
            timestampS: (item['timestamp_s'] as num).toInt(),
            deviceId: item['device_id'] as String? ?? '',
            firmwareVersion: item['firmware_version'] as String?,
            batteryPct: (item['battery_pct'] as num?)?.toInt(),
            batteryState: (item['battery_state'] as num?)?.toInt(),
            supportHex: item['support_hex'] as String?,
            sportB64: item['sport_b64'] as String? ?? '',
            sleepB64: item['sleep_b64'] as String? ?? '',
            hrB64: item['hr_b64'] as String? ?? '',
            historyAllB64: item['history_all_b64'] as String? ?? '',
            summaryJson: item['summary_json'] as String? ?? '{}',
          ),
    ];

    return db.insertSyncBundle(
      hrSamples: hrs,
      spo2Samples: spo2s,
      sportIntervals: sports,
      sleepSessions: sleeps,
      dailyTags: tags,
      batterySamples: batteries,
      syncLogs: syncLogs,
    );
  }
}
