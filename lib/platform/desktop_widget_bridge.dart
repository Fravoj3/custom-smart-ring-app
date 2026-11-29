import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../state/app_state.dart';
import 'widget_payload.dart';

abstract final class DesktopWidgetBridge {
  static File _stateFile() {
    final xdg = Platform.environment['XDG_DATA_HOME'];
    final home = Platform.environment['HOME'] ?? '.';
    final baseDir = (xdg != null && xdg.isNotEmpty)
        ? xdg
        : '$home/.local/share';
    return File('$baseDir/r11m_health/widget_state.json');
  }

  static bool _loggedPath = false;

  static Future<void> updateFromState(AppState state) async {
    if (kIsWeb || !Platform.isLinux) return;
    try {
      final file = _stateFile();
      await file.parent.create(recursive: true);
      final payload = buildHealthWidgetPayload(state);
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(payload), flush: true);
      await tmp.rename(file.path);
      if (!_loggedPath) {
        _loggedPath = true;
        debugPrint('[R11M] DesktopWidgetBridge wrote ${file.path}');
      }
    } catch (e) {
      debugPrint('[R11M] DesktopWidgetBridge error: $e');
    }
  }
}
