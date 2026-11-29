import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import 'widget_payload.dart';

abstract final class AndroidWidgetBridge {
  static const MethodChannel _channel =
      MethodChannel('com.example.r11m_health/widgets');

  static Future<void> updateFromState(AppState state) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final payload = buildHealthWidgetPayload(state);
    try {
      await _channel.invokeMethod<bool>('updateWidgets', payload);
    } on MissingPluginException {
      // Safe no-op in unit/widget tests without platform channel.
    } catch (_) {}
  }
}
