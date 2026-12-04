package com.example.my_first_app

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterFragmentActivity() {
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var notificationChannel: MethodChannel? = null
    private val notifPermissionRequestCode = 1001
    private val notifChannelId = "fincredit_reminders"
    private val keystoreAlias = "fincredit_master_key"
    private val biometricEcAlias = "fincredit_biometric_ec_key"

    private fun generateBiometricEcKeyPair(): String {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (keyStore.containsAlias(biometricEcAlias)) {
            keyStore.deleteEntry(biometricEcAlias)
        }
        val kpg = KeyPairGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_EC,
            "AndroidKeyStore"
        )
        val spec = KeyGenParameterSpec.Builder(
            biometricEcAlias,
            KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY
        )
            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
            .setDigests(KeyProperties.DIGEST_SHA256)
            .build()
        kpg.initialize(spec)
        val keyPair = kpg.generateKeyPair()
        return Base64.encodeToString(keyPair.public.encoded, Base64.NO_WRAP)
    }

    private fun signWithBiometricEcKey(challenge: String): String {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val privateKey = keyStore.getKey(biometricEcAlias, null) as? PrivateKey
            ?: throw IllegalStateException("Chưa khởi tạo khóa sinh trắc học trên thiết bị")
        val signature = Signature.getInstance("SHA256withECDSA")
        signature.initSign(privateKey)
        signature.update(challenge.toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(signature.sign(), Base64.NO_WRAP)
    }

    private fun deleteBiometricEcKeyPair() {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (keyStore.containsAlias(biometricEcAlias)) {
            keyStore.deleteEntry(biometricEcAlias)
        }
    }

    private fun getOrCreateKeystoreKey(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getKey(keystoreAlias, null) as? SecretKey
        if (existing != null) return existing
        val keyGenerator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            "AndroidKeyStore"
        )
        val spec = KeyGenParameterSpec.Builder(
            keystoreAlias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        keyGenerator.init(spec)
        return keyGenerator.generateKey()
    }

    private fun encryptWithKeystore(plain: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKeystoreKey())
        val iv = cipher.iv
        val encrypted = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
        val combined = ByteArray(iv.size + encrypted.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(encrypted, 0, combined, iv.size, encrypted.size)
        return "ks1:" + Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun decryptWithKeystore(payload: String): String {
        require(payload.startsWith("ks1:")) { "Định dạng dữ liệu Keystore không hợp lệ" }
        val combined = Base64.decode(payload.substring(4), Base64.NO_WRAP)
        require(combined.size > 12) { "Dữ liệu mã hóa bị hỏng" }
        val iv = combined.copyOfRange(0, 12)
        val ciphertext = combined.copyOfRange(12, combined.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateKeystoreKey(), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(ciphertext), Charsets.UTF_8)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val payload = extractNotificationPayload(intent)
        if (payload != null) {
            notificationChannel?.invokeMethod("onNotificationTap", payload)
        }
    }

    private fun extractNotificationPayload(intent: Intent?): Map<String, Any>? {
        if (intent == null || !intent.getBooleanExtra("fromNotification", false)) {
            return null
        }
        val map = mutableMapOf<String, Any>(
            "tabIndex" to intent.getIntExtra("tabIndex", 2)
        )
        val scheduleId = intent.getIntExtra("scheduleId", -1)
        if (scheduleId > 0) {
            map["scheduleId"] = scheduleId
        }
        intent.removeExtra("fromNotification")
        return map
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == notifPermissionRequestCode) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
        }
    }

    private fun ensureNotificationChannel(manager: NotificationManager) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                notifChannelId,
                "Nhắc nợ & Cảnh báo FinCredit",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Thông báo kỳ thanh toán quá hạn, nhắc nợ và biến động tín dụng"
            }
            manager.createNotificationChannel(channel)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensureNotificationChannel(getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
        notificationChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fincredit/notifications")
        notificationChannel?.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialNotificationLaunch" -> {
                        result.success(extractNotificationPayload(intent))
                    }
                    "requestPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            val granted = ContextCompat.checkSelfPermission(
                                this,
                                Manifest.permission.POST_NOTIFICATIONS
                            ) == PackageManager.PERMISSION_GRANTED
                            if (granted) {
                                result.success(true)
                            } else {
                                pendingPermissionResult = result
                                ActivityCompat.requestPermissions(
                                    this,
                                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                    notifPermissionRequestCode
                                )
                            }
                        } else {
                            result.success(true)
                        }
                    }
                    "showNotification" -> {
                        val id = call.argument<Int>("id") ?: 1
                        val title = call.argument<String>("title") ?: "FinCredit"
                        val body = call.argument<String>("body") ?: ""
                        val dedupeKey = call.argument<String>("dedupeKey")
                        val scheduleId = call.argument<Int>("scheduleId") ?: -1
                        val tabIndex = call.argument<Int>("tabIndex") ?: 2
                        try {
                            if (!dedupeKey.isNullOrBlank()) {
                                val prefs = getSharedPreferences("fincredit_notifs", Context.MODE_PRIVATE)
                                if (prefs.getBoolean(dedupeKey, false)) {
                                    result.success(false)
                                    return@setMethodCallHandler
                                }
                                prefs.edit().putBoolean(dedupeKey, true).apply()
                            }

                            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            ensureNotificationChannel(manager)
                            val launchIntent = Intent(this, MainActivity::class.java).apply {
                                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                                putExtra("fromNotification", true)
                                putExtra("tabIndex", tabIndex)
                                if (scheduleId > 0) {
                                    putExtra("scheduleId", scheduleId)
                                }
                            }
                            val pendingIntent = PendingIntent.getActivity(
                                this,
                                id,
                                launchIntent,
                                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                            )
                            val largeIcon = BitmapFactory.decodeResource(resources, R.mipmap.ic_launcher)
                            val notification = NotificationCompat.Builder(this, notifChannelId)
                                .setSmallIcon(R.drawable.ic_notification)
                                .setLargeIcon(largeIcon)
                                .setColor(0xFF0D47A1.toInt())
                                .setSubText("Cảnh báo tín dụng")
                                .setContentTitle(title)
                                .setContentText(body)
                                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                                .setPriority(NotificationCompat.PRIORITY_HIGH)
                                .setOnlyAlertOnce(true)
                                .setAutoCancel(true)
                                .setContentIntent(pendingIntent)
                                .build()
                            manager.notify(id, notification)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("NOTIF_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fincredit/secure_storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "encrypt" -> {
                        val plain = call.argument<String>("plain")
                        if (plain == null) {
                            result.error("INVALID_INPUT", "Thiếu dữ liệu cần mã hóa", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(encryptWithKeystore(plain))
                        } catch (e: Exception) {
                            result.error("ENCRYPT_FAILED", e.message, null)
                        }
                    }
                    "decrypt" -> {
                        val cipher = call.argument<String>("cipher")
                        if (cipher == null) {
                            result.error("INVALID_INPUT", "Thiếu dữ liệu cần giải mã", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(decryptWithKeystore(cipher))
                        } catch (e: Exception) {
                            result.error("DECRYPT_FAILED", e.message, null)
                        }
                    }
                    "generateBiometricKeyPair" -> {
                        try {
                            result.success(generateBiometricEcKeyPair())
                        } catch (e: Exception) {
                            result.error("KEYGEN_FAILED", e.message, null)
                        }
                    }
                    "signBiometricChallenge" -> {
                        val challenge = call.argument<String>("challenge")
                        if (challenge.isNullOrBlank()) {
                            result.error("INVALID_INPUT", "Thiếu challenge cần ký", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(signWithBiometricEcKey(challenge))
                        } catch (e: Exception) {
                            result.error("SIGN_FAILED", e.message, null)
                        }
                    }
                    "deleteBiometricKeyPair" -> {
                        try {
                            deleteBiometricEcKeyPair()
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("DELETE_KEY_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fincredit/launcher")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.error("INVALID_URL", "URL trống", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val parsedUri = Uri.parse(url.trim())
                            val scheme = parsedUri.scheme?.lowercase()
                            if (scheme !in listOf("https", "http", "mailto", "tel")) {
                                result.error("UNSAFE_URL", "Scheme URL không được phép: $scheme", null)
                                return@setMethodCallHandler
                            }
                            val intent = Intent(Intent.ACTION_VIEW, parsedUri)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_FAILED", e.message, null)
                        }
                    }
                    "saveAndOpenPdf" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val fileName = call.argument<String>("fileName") ?: "HoSoNangLuc_FinCredit.pdf"
                        if (bytes == null || bytes.isEmpty()) {
                            result.error("INVALID_DATA", "Dữ liệu PDF trống", null)
                            return@setMethodCallHandler
                        }
                        try {
                            var openUri: Uri? = null
                            var savedPath = fileName
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                val values = ContentValues().apply {
                                    put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                                    put(MediaStore.Downloads.MIME_TYPE, "application/pdf")
                                    put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                                    put(MediaStore.Downloads.IS_PENDING, 1)
                                }
                                val resolver = contentResolver
                                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                                if (uri != null) {
                                    resolver.openOutputStream(uri)?.use { it.write(bytes) }
                                    values.clear()
                                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                                    resolver.update(uri, values, null, null)
                                    openUri = uri
                                    savedPath = "Download/$fileName"
                                }
                            } else {
                                @Suppress("DEPRECATION")
                                val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                                if (!dir.exists()) dir.mkdirs()
                                val outFile = File(dir, fileName)
                                FileOutputStream(outFile).use { it.write(bytes) }
                                openUri = Uri.fromFile(outFile)
                                savedPath = outFile.absolutePath
                            }

                            if (openUri != null) {
                                try {
                                    val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                                        setDataAndType(openUri, "application/pdf")
                                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    }
                                    startActivity(viewIntent)
                                } catch (_: Exception) {
                                    // Thiết bị chưa cài app đọc PDF vẫn lưu file vào Download thành công
                                }
                            }
                            result.success(savedPath)
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fincredit/image_utils")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "compressToJpeg" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val maxWidth = call.argument<Int>("maxWidth") ?: 1600
                        val maxHeight = call.argument<Int>("maxHeight") ?: 1600
                        val quality = call.argument<Int>("quality") ?: 82
                        if (bytes == null || bytes.isEmpty()) {
                            result.error("INVALID_INPUT", "Dữ liệu ảnh trống", null)
                            return@setMethodCallHandler
                        }
                        try {
                            result.success(compressBitmapToJpeg(bytes, maxWidth, maxHeight, quality))
                        } catch (e: Exception) {
                            result.error("COMPRESS_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun compressBitmapToJpeg(
        bytes: ByteArray,
        maxWidth: Int,
        maxHeight: Int,
        quality: Int
    ): ByteArray {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        var sampleSize = 1
        while (bounds.outWidth / sampleSize > maxWidth * 2 || bounds.outHeight / sampleSize > maxHeight * 2) {
            sampleSize *= 2
        }
        val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOpts)
            ?: throw IllegalStateException("Không thể giải mã dữ liệu ảnh")
        val ratio = minOf(
            maxWidth.toFloat() / decoded.width.toFloat(),
            maxHeight.toFloat() / decoded.height.toFloat(),
            1.0f
        )
        val target = if (ratio < 1.0f) {
            val w = (decoded.width * ratio).toInt().coerceAtLeast(1)
            val h = (decoded.height * ratio).toInt().coerceAtLeast(1)
            Bitmap.createScaledBitmap(decoded, w, h, true).also {
                if (it != decoded) decoded.recycle()
            }
        } else {
            decoded
        }
        val out = ByteArrayOutputStream()
        target.compress(Bitmap.CompressFormat.JPEG, quality.coerceIn(10, 100), out)
        target.recycle()
        return out.toByteArray()
    }
}
