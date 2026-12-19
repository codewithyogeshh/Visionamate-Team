package com.visionmate.visionmate

import android.content.Intent
import android.net.Uri
import android.provider.ContactsContract
import android.provider.Settings
import android.os.Build
import android.os.Bundle
import android.os.StatFs
import android.telephony.SmsManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import java.io.File
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private fun normalizeContactName(value: String): String =
        value.trim().replace(Regex("\\s+"), " ").lowercase()

    /**
     * Queries the device contacts for contacts whose name equals [name] exactly.
     * The system filter can return partial matches, so each row is checked here.
     */
    private fun findContacts(name: String): List<Map<String, String>> {
        val wanted = normalizeContactName(name)
        val matches = mutableListOf<Map<String, String>>()
        if (wanted.isEmpty()) return matches

        val uri: Uri = Uri.withAppendedPath(
            ContactsContract.CommonDataKinds.Phone.CONTENT_FILTER_URI,
            Uri.encode(name),
        )
        val projection = arrayOf(
            ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
            ContactsContract.CommonDataKinds.Phone.NUMBER,
        )
        val seen = mutableSetOf<String>()
        contentResolver.query(uri, projection, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val displayName = cursor.getString(0)?.trim() ?: ""
                val number = cursor.getString(1)?.trim() ?: ""
                if (displayName.isNotEmpty() && number.isNotEmpty() &&
                    normalizeContactName(displayName) == wanted
                ) {
                    val key = displayName.lowercase() + "|" + number
                    if (seen.add(key)) {
                        matches.add(mapOf("name" to displayName, "number" to number))
                    }
                }
            }
        }
        return matches
    }

    /** Starts a direct phone call using the CALL_PHONE permission. */
    private fun placeCall(phone: String) {
        val intent = Intent(Intent.ACTION_CALL, Uri.parse("tel:" + Uri.encode(phone)))
        startActivity(intent)
    }

    /** Sends an SMS directly using the SEND_SMS permission. */
    private fun sendSms(phone: String, message: String): Boolean {
        val smsManager = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(SmsManager::class.java)
        } else {
            @Suppress("DEPRECATION")
            SmsManager.getDefault()
        }
        if (smsManager == null) return false

        val parts = smsManager.divideMessage(message)
        if (parts.size > 1) {
            smsManager.sendMultipartTextMessage(phone, null, parts, null, null)
        } else {
            smsManager.sendTextMessage(phone, null, message, null, null)
        }
        return true
    }

    /** Opens the SMS app with the number and message already filled in. */
    private fun openSmsApp(phone: String, message: String): Boolean {
        val intent = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + Uri.encode(phone)))
        intent.putExtra("sms_body", message)
        startActivity(intent)
        return true
    }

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
            } else if (call.method == "getVersion") {
                try {
                    val packageInfo = packageManager.getPackageInfo(packageName, 0)
                    val versionName = packageInfo.versionName ?: ""
                    val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        packageInfo.longVersionCode
                    } else {
                        @Suppress("DEPRECATION")
                        packageInfo.versionCode.toLong()
                    }
                    result.success("$versionName+$versionCode")
                } catch (e: Exception) {
                    result.error("VERSION_ERROR", e.message, null)
                }
            } else if (call.method == "installApk") {
                try {
                    val path = call.argument<String>("path")?.trim() ?: ""
                    if (path.isEmpty() || !File(path).exists()) {
                        result.success("failed")
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        !packageManager.canRequestPackageInstalls()
                    ) {
                        val settingsIntent = Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName"),
                        )
                        settingsIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(settingsIntent)
                        result.success("permission_required")
                    } else {
                        val uri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            File(path),
                        )
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(installIntent)
                        result.success("started")
                    }
                } catch (e: Exception) {
                    result.success("failed")
                }
            } else if (call.method == "getFreeSpace") {
                try {
                    val stat = StatFs(filesDir.path)
                    result.success(stat.availableBytes)
                } catch (e: Exception) {
                    result.success(null)
                }
            } else if (call.method == "getAbi") {
                try {
                    val known = listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86")
                    val supported = Build.SUPPORTED_ABIS
                    val abi = supported.firstOrNull { it in known }
                        ?: supported.firstOrNull()
                        ?: ""
                    result.success(abi)
                } catch (e: Exception) {
                    result.error("ABI_ERROR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }

        // Contacts channel - find a contact's phone number by name for voice calling
        val contactsChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.visionmate.visionmate/contacts")
        contactsChannel.setMethodCallHandler { call, result ->
            if (call.method == "findContacts") {
                try {
                    val name = call.argument<String>("name")?.trim() ?: ""
                    if (name.isEmpty()) {
                        result.success(emptyList<Map<String, String>>())
                    } else {
                        result.success(findContacts(name))
                    }
                } catch (e: Exception) {
                    result.error("CONTACTS_ERROR", e.message, null)
                }
            } else if (call.method == "placeCall") {
                try {
                    val phone = call.argument<String>("phone")?.trim() ?: ""
                    if (phone.isEmpty()) {
                        result.success(false)
                    } else {
                        placeCall(phone)
                        result.success(true)
                    }
                } catch (e: Exception) {
                    result.error("CALL_ERROR", e.message, null)
                }
            } else if (call.method == "sendSms") {
                try {
                    val phone = call.argument<String>("phone")?.trim() ?: ""
                    val message = call.argument<String>("message") ?: ""
                    if (phone.isEmpty() || message.isBlank()) {
                        result.success(false)
                    } else {
                        result.success(sendSms(phone, message))
                    }
                } catch (e: Exception) {
                    result.error("SMS_ERROR", e.message, null)
                }
            } else if (call.method == "openSmsApp") {
                try {
                    val phone = call.argument<String>("phone")?.trim() ?: ""
                    val message = call.argument<String>("message") ?: ""
                    if (phone.isEmpty()) {
                        result.success(false)
                    } else {
                        result.success(openSmsApp(phone, message))
                    }
                } catch (e: Exception) {
                    result.success(false)
                }
            } else {
                result.notImplemented()
            }
        }

        // Wake word channel - use static service reference
        WakeWordService.attachEngine(flutterEngine)
    }
}
