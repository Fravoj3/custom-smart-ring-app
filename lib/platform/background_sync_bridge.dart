import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Schedules/cancels OS-level periodic background sync (Ring + LAN Peer)
/// so syncing continues even when the app is closed.
abstract final class BackgroundSyncBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.example.r11m_health/background',
  );

  static Future<void> configure({
    required bool enabled,
    required int intervalMinutes,
  }) async {
    if (kIsWeb) return;
    final mins = intervalMinutes.clamp(15, 240);
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<bool>('configureBackgroundSync', {
          'enabled': enabled,
          'intervalMinutes': mins,
        });
      } catch (e) {
        debugPrint('[R11M] BackgroundSyncBridge Android error: $e');
      }
      return;
    }

    if (Platform.isLinux) {
      await _configureLinuxSystemdTimer(enabled: enabled, intervalMinutes: mins);
    }
  }

  static Future<void> _configureLinuxSystemdTimer({
    required bool enabled,
    required int intervalMinutes,
  }) async {
    try {
      final home = Platform.environment['HOME'];
      if (home == null || home.isEmpty) return;
      final unitDir = Directory('$home/.config/systemd/user');
      final serviceFile = File('${unitDir.path}/r11m_health_sync.service');
      final timerFile = File('${unitDir.path}/r11m_health_sync.timer');
      final lanServiceFile = File('${unitDir.path}/r11m_health_lan.service');

      if (!enabled) {
        await Process.run('systemctl', [
          '--user',
          'disable',
          '--now',
          'r11m_health_sync.timer',
        ]);
        await Process.run('systemctl', [
          '--user',
          'disable',
          '--now',
          'r11m_health_lan.service',
        ]);
        return;
      }

      await unitDir.create(recursive: true);
      final exe = Platform.resolvedExecutable;
      await serviceFile.writeAsString('''
[Unit]
Description=R11M Health Background Sync

[Service]
Type=oneshot
ExecStart="$exe" --background-sync
''');
      await timerFile.writeAsString('''
[Unit]
Description=R11M Health Periodic Sync Timer

[Timer]
OnBootSec=2min
OnActiveSec=1min
OnUnitActiveSec=${intervalMinutes}min
Persistent=true

[Install]
WantedBy=timers.target
''');
      await lanServiceFile.writeAsString('''
[Unit]
Description=R11M Health LAN Sync Listener
After=network-online.target

[Service]
Type=simple
ExecStart="$exe" --lan-server
Restart=on-failure
RestartSec=10

[Install]
WantedBy=default.target
''');
      await Process.run('systemctl', ['--user', 'daemon-reload']);
      await Process.run('systemctl', [
        '--user',
        'enable',
        '--now',
        'r11m_health_sync.timer',
      ]);
      await Process.run('systemctl', [
        '--user',
        'enable',
        '--now',
        'r11m_health_lan.service',
      ]);
    } catch (e) {
      debugPrint('[R11M] BackgroundSyncBridge Linux timer error: $e');
    }
  }
}
