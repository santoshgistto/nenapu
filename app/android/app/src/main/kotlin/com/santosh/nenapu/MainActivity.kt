package com.santosh.nenapu

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.Debug
import android.os.PowerManager
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // For the test report; see lib/src/report/phone.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nenapu/phone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> result.success(read())
                    "keepAwake" -> {
                        val on = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(on) else window.clearFlags(on)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun read(): Map<String, Any?> {
        val memory = ActivityManager.MemoryInfo()
        (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(memory)
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        // Android keeps the last one; nothing is registered.
        val battery = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        fun battery(name: String): Int? =
            battery?.getIntExtra(name, -1)?.takeIf { it >= 0 }
        val level = battery(BatteryManager.EXTRA_LEVEL)
        val scale = battery(BatteryManager.EXTRA_SCALE)
        return mapOf(
            "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "system" to "Android ${Build.VERSION.RELEASE}",
            "chip" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.SOC_MODEL else null,
            "memoryTotal" to (memory.totalMem / 1_000_000).toInt(),
            "memoryUsed" to (Debug.getPss() / 1000).toInt(),
            "battery" to if (level != null && scale != null && scale > 0) level * 100 / scale else null,
            "charging" to battery(BatteryManager.EXTRA_PLUGGED)?.let { it != 0 },
            "temperature" to battery(BatteryManager.EXTRA_TEMPERATURE)?.let { it / 10.0 },
            "heat" to power.currentThermalStatus,
        )
    }
}
