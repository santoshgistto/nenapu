package com.santosh.nenapu

import android.Manifest
import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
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
        // For the test report, see lib/src/report/phone.dart, and for
        // backup, see photo_manager_library.dart in nenapu_media.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nenapu/phone")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> result.success(read())
                    "locationAllowed" -> result.success(
                        // Nothing is kept back before Android 10.
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                            checkSelfPermission(Manifest.permission.ACCESS_MEDIA_LOCATION) ==
                            PackageManager.PERMISSION_GRANTED
                    )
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
        val phone = ActivityManager.MemoryInfo()
        (getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(phone)
        val app = Debug.MemoryInfo()
        Debug.getMemoryInfo(app)
        // In megabytes, by the names Android Studio uses.
        fun memory(name: String): Int? =
            app.getMemoryStat("summary.$name")?.toIntOrNull()?.let { it / 1000 }

        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        // Android keeps the last one; nothing is registered.
        val last = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        fun battery(name: String): Int? =
            last?.getIntExtra(name, -1)?.takeIf { it >= 0 }
        val level = battery(BatteryManager.EXTRA_LEVEL)
        val scale = battery(BatteryManager.EXTRA_SCALE)
        // Microampere-hours left; 0 or less where a phone does not count them.
        val charge = (getSystemService(Context.BATTERY_SERVICE) as BatteryManager)
            .getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER)
            .takeIf { it > 0 }
        return mapOf(
            "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "system" to "Android ${Build.VERSION.RELEASE}",
            "chip" to if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.SOC_MODEL else null,
            "memoryTotal" to (phone.totalMem / 1_000_000).toInt(),
            "memoryFree" to (phone.availMem / 1_000_000).toInt(),
            "memoryUsed" to memory("total-pss"),
            "java" to memory("java-heap"),
            "native" to memory("native-heap"),
            "graphics" to memory("graphics"),
            "code" to memory("code"),
            "swapped" to memory("total-swap"),
            "battery" to if (level != null && scale != null && scale > 0) level * 100 / scale else null,
            "charge" to charge?.let { it / 1000.0 },
            "charging" to battery(BatteryManager.EXTRA_PLUGGED)?.let { it != 0 },
            "saving" to power.isPowerSaveMode,
            "temperature" to battery(BatteryManager.EXTRA_TEMPERATURE)?.let { it / 10.0 },
            "heat" to power.currentThermalStatus,
        )
    }
}
