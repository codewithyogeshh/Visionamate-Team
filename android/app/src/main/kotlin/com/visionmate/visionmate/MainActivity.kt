package com.visionmate.visionmate

import android.content.Intent
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val appInfoChannelName = "com.visionmate.visionmate/app_info"
    private var appInfoChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // App info channel (existing)
        appInfoChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appInfoChannelName)
        appInfoChannel?.setMethodCallHandler { call, result ->
            if (call.method == "getApkPath") {
                try {
                    val apkPath = applicationContext.applicationInfo.sourceDir
                    result.success(apkPath)
                } catch (e: Exception) {
                    result.error("UNAVAILABLE", "Cannot get APK path", e.message)
                }
            } else {
                result.notImplemented()
            }
        }

        // Wake word channel - use static service reference
        WakeWordService.attachEngine(flutterEngine)
    }
}
