package com.example.r11m_health

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onResume() {
        super.onResume()
        R11mBackgroundScheduler.isAppInForeground = true
    }

    override fun onPause() {
        R11mBackgroundScheduler.isAppInForeground = false
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.example.r11m_health/widgets"
        ).setMethodCallHandler { call, result ->
            if (call.method == "updateWidgets") {
                @Suppress("UNCHECKED_CAST")
                val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                R11mWidgetStore.saveAndRefreshAll(applicationContext, args)
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.example.r11m_health/background"
        ).setMethodCallHandler { call, result ->
            if (call.method == "configureBackgroundSync") {
                val enabled = call.argument<Boolean>("enabled") ?: true
                val intervalMinutes = call.argument<Int>("intervalMinutes") ?: 30
                R11mBackgroundScheduler.configure(applicationContext, enabled, intervalMinutes)
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
    }
}
