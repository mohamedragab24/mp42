package com.fahemt

import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import java.io.File
import java.nio.ByteBuffer
import android.view.WindowManager
import android.app.Activity
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.os.Build
import android.app.Application
import com.google.firebase.FirebaseApp
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        /** مسار الـ APK الجاهز للتثبيت (يُمرَّر من إشعار اكتمال التنزيل). */
        const val EXTRA_INSTALL_PATH = "install_apk_path"
        private const val UPDATE_CHANNEL = "fahmt/update_download"
    }

    private val channelName = "masar_app/screen_protection"
    private val firebaseChannelName = "masar_app/firebase"
    private val audioProtectionChannelName = "masar_app/audio_protection"

    /** A-05: تغليف مفتاح خزنة التحميلات بمفتاح AES جوه AndroidKeyStore. */
    private val vaultChannelName = "fahmt/vault_key"
    private val vaultKeyAlias = "fahmt_media_vault_wrap_v1"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // حماية الشاشة: لا لقطات ولا تسجيل شاشة من أي تطبيق آخر. الاستثناء الوحيد: تسجيل جلسات فهمت نفسه
        // (يُرفع الحجب مؤقتًا أثناء التسجيل الذي يبدأه المستخدم داخل التطبيق ثم يعود فور انتهائه).
        applyProtection()
        blockAudioCapture()
        // فتح شاشة التثبيت مباشرة لو جاء من إشعار «اكتمل تنزيل التحديث» والتطبيق كان مقفولًا
        handleInstallIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        applyProtection()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleInstallIntent(intent)
    }

    /** لو الإشعار جاب مسار APK جاهز، نفتح مثبّت أندرويد (أو شاشة السماح بالتثبيت) فورًا. */
    private fun handleInstallIntent(intent: Intent?) {
        val path = intent?.getStringExtra(EXTRA_INSTALL_PATH)
        if (path.isNullOrEmpty()) return
        intent.removeExtra(EXTRA_INSTALL_PATH)
        window.decorView.post { openInstaller(path) }
    }

    /** يفتح مثبّت الحزمة؛ يرجّع needPermission لو المستخدم لم يسمح بالتثبيت من مصادر غير معروفة. */
    private fun openInstaller(path: String): String {
        val f = File(path)
        if (!f.exists()) return "missing"
        if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
            val i = Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, android.net.Uri.parse("package:" + packageName))
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(i)
            return "needPermission"
        }
        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.updates", f)
        val i = Intent(Intent.ACTION_VIEW)
        i.setDataAndType(uri, "application/vnd.android.package-archive")
        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(i)
        return "started"
    }

    // ===== نافذة مصغرة (Picture-in-Picture) =====
    @Volatile private var pipAllowed = false
    private var pipChannel: MethodChannel? = null

    private fun enterPip(): Boolean {
        if (Build.VERSION.SDK_INT < 26) return false
        return try {
            val params = android.app.PictureInPictureParams.Builder()
                .setAspectRatio(android.util.Rational(9, 16))
                .build()
            enterPictureInPictureMode(params)
        } catch (_: Throwable) { false }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (pipAllowed) enterPip()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("pipChanged", isInPictureInPictureMode)
    }

    /** يضع FLAG_SECURE دايمًا: مفيش تسجيل شاشة من التطبيق على أندرويد (A-01). */
    private fun applyProtection() {
        enableScreenProtection()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        ensurePlugins(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            firebaseChannelName
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "ensureInitialized" -> {
                    try {
                        result.success(ensureNativeFirebase())
                    } catch (e: Exception) {
                        result.error("FIREBASE_NATIVE_INIT", e.message, null)
                    }
                }
                "diagnostics" -> result.success(pluginReport)
                else -> result.notImplemented()
            }
        }

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fahmt/pip").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "allow" -> { pipAllowed = call.argument<Boolean>("on") == true; result.success(true) }
                    "enter" -> result.success(enterPip())
                    else -> result.notImplemented()
                }
            }
        }

        // تثبيت تحديث APK تم تنزيله داخل التطبيق (بدون مكتبات خارجية)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fahmt/installer").setMethodCallHandler { call, result ->
            when (call.method) {
                "install" -> {
                    try {
                        val path = call.argument<String>("path") ?: ""
                        val f = File(path)
                        if (!f.exists()) { result.success("missing"); return@setMethodCallHandler }
                        if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                            val i = Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, android.net.Uri.parse("package:" + packageName))
                            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(i)
                            result.success("needPermission")
                            return@setMethodCallHandler
                        }
                        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.updates", f)
                        val i = Intent(Intent.ACTION_VIEW)
                        i.setDataAndType(uri, "application/vnd.android.package-archive")
                        i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success("started")
                    } catch (e: Throwable) {
                        result.error("INSTALL_FAILED", e.message, null)
                    }
                }
                "canInstall" -> result.success(Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls())
                else -> result.notImplemented()
            }
        }

        // تنزيل التحديث في الخلفية: إيقاف/استكمال من نفس البايت + إشعار تقدم دائم
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "start" -> {
                        val url = call.argument<String>("url") ?: ""
                        if (url.isEmpty()) { result.error("NO_URL", "رابط التنزيل فارغ", null); return@setMethodCallHandler }
                        val i = UpdateDownloadService.startIntent(
                            this,
                            url,
                            call.argument<Int>("versionCode") ?: 0,
                            call.argument<String>("versionName") ?: "",
                            (call.argument<Number>("total") ?: 0).toLong()
                        )
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(UpdateDownloadService.snapshot(this))
                    }
                    "resume" -> {
                        val i = Intent(this, UpdateDownloadService::class.java).apply { action = UpdateDownloadService.ACTION_RESUME }
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(UpdateDownloadService.snapshot(this))
                    }
                    "pause" -> {
                        startService(Intent(this, UpdateDownloadService::class.java).apply { action = UpdateDownloadService.ACTION_PAUSE })
                        result.success(UpdateDownloadService.snapshot(this))
                    }
                    "cancel" -> {
                        startService(Intent(this, UpdateDownloadService::class.java).apply { action = UpdateDownloadService.ACTION_CANCEL })
                        result.success(UpdateDownloadService.snapshot(this))
                    }
                    "status" -> result.success(UpdateDownloadService.snapshot(this))
                    "install" -> result.success(openInstaller(call.argument<String>("path") ?: ""))
                    "canInstall" -> result.success(Build.VERSION.SDK_INT < 26 || packageManager.canRequestPackageInstalls())
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                result.error("UPDATE_FAILED", e.message, null)
            }
        }

        // A-05: مفتاح خزنة التحميلات — كل ملف له مفتاح عشوائي، والمفتاح ده بيتغلّف
        // بمفتاح AES-256 جوه AndroidKeyStore (مش بيتخرج من الـKeystore أبدًا).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, vaultChannelName).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "available" -> result.success(true)
                    "wrap" -> result.success(vaultWrap(call.argument<ByteArray>("data") ?: ByteArray(0)))
                    "unwrap" -> result.success(vaultUnwrap(call.argument<ByteArray>("data") ?: ByteArray(0)))
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                result.error("VAULT_KEY_FAILED", e.message, null)
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, audioProtectionChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "disableMicrophoneCapture", "blockAudioCapture" -> result.success(blockAudioCapture())
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            channelName
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "enable" -> {
                    applyProtection()
                    result.success(true)
                }

                "disable" -> {
                    disableScreenProtection()
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }
    }


    @Volatile
    private var pluginReport: String = "not-run"

    /**
     * Guarantees that the FlutterFire plugins are attached to this engine.
     * The automatic registration can silently fail (it only logs), which makes
     * every plugin channel fail with "channel-error". Registration is
     * idempotent (already-registered plugins are skipped), so it is safe to
     * repeat here. Reflection is used so this can never break compilation, and
     * the outcome is reported to Dart to make any remaining failure visible.
     */
    @Suppress("UNCHECKED_CAST")
    private fun ensurePlugins(engine: FlutterEngine) {
        val notes = StringBuilder()

        try {
            Class.forName("io.flutter.plugins.GeneratedPluginRegistrant")
                .getMethod("registerWith", FlutterEngine::class.java)
                .invoke(null, engine)
            notes.append("registrant=ok; ")
        } catch (t: Throwable) {
            val cause = t.cause ?: t
            notes.append("registrant=${cause.javaClass.simpleName}:${cause.message}; ")
        }

        try {
            val cls = Class.forName("io.flutter.plugins.firebase.core.FlutterFirebaseCorePlugin")
                as Class<out io.flutter.embedding.engine.plugins.FlutterPlugin>
            notes.append(
                if (engine.plugins.has(cls)) "firebase_core=registered; "
                else "firebase_core=missing; "
            )
            repairFirebaseCore(engine, cls, notes)
        } catch (t: Throwable) {
            notes.append("firebase_core=${describe(t)}; ")
        }

        pluginReport = notes.toString()
    }

    private fun describe(t: Throwable): String {
        val c = t.cause ?: t
        return "${c.javaClass.simpleName}:${c.message}@${c.stackTrace.firstOrNull()}"
    }

    /**
     * A plugin is stored in the engine's registry BEFORE its onAttachedToEngine
     * runs, so "registered" does not prove that its Pigeon channel handlers were
     * installed (an exception during attach is only logged). Re-attach the
     * plugin, capture any exception, and install the Pigeon handlers directly.
     */
    @Suppress("UNCHECKED_CAST")
    private fun repairFirebaseCore(
        engine: FlutterEngine,
        cls: Class<out io.flutter.embedding.engine.plugins.FlutterPlugin>,
        notes: StringBuilder,
    ) {
        try {
            engine.plugins.remove(cls)
            notes.append("core-detached; ")
        } catch (t: Throwable) {
            notes.append("core-detach=${describe(t)}; ")
        }
        try {
            engine.plugins.add(cls.getDeclaredConstructor().newInstance())
            notes.append("core-attached; ")
        } catch (t: Throwable) {
            notes.append("core-attach=${describe(t)}; ")
        }

        val plugin = engine.plugins.get(cls)
        for (api in listOf("FirebaseCoreHostApi", "FirebaseAppHostApi")) {
            try {
                val apiCls = Class.forName(
                    "io.flutter.plugins.firebase.core.GeneratedAndroidFirebaseCore\$$api"
                )
                val setUp = apiCls.declaredMethods.first {
                    it.name == "setUp" && it.parameterTypes.size == 2
                }
                setUp.invoke(null, engine.dartExecutor.binaryMessenger, plugin)
                notes.append("$api.setUp=ok; ")
            } catch (t: Throwable) {
                notes.append("$api.setUp=${describe(t)}; ")
            }
        }
    }

    /**
     * Ensure the Android Firebase default app exists.
     * google-services.json + FirebaseInitProvider normally initialize it before
     * the Flutter engine; the explicit check also makes startup deterministic.
     */
    private fun ensureNativeFirebase(): Boolean {
        return FirebaseApp.getApps(this).any {
            it.name == FirebaseApp.DEFAULT_APP_NAME
        }
    }

    /**
     * Blocks recording of the app's own audio by other apps / system screen
     * recorders (Android 10+). Combined with allowAudioPlaybackCapture="false"
     * in the manifest. It cannot stop a physical microphone recording speakers.
     */
    private fun blockAudioCapture(): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val am = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                am.setAllowedCapturePolicy(AudioAttributes.ALLOW_CAPTURE_BY_NONE)
            }
            true
        } catch (_: Throwable) { false }
    }

    private fun enableScreenProtection() {
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE
        )
    }

    private fun disableScreenProtection() {
        window.clearFlags(
            WindowManager.LayoutParams.FLAG_SECURE
        )
    }

    // ===== A-05: مفتاح خزنة التحميلات (AndroidKeyStore) =====
    /** مفتاح اللف في الـKeystore — بيتولد أول مرة وبيفضل مربوط بالجهاز والتطبيق. */
    private fun vaultKeystoreKey(): javax.crypto.SecretKey {
        val ks = java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = ks.getEntry(vaultKeyAlias, null) as? java.security.KeyStore.SecretKeyEntry
        if (existing != null) return existing.secretKey
        val gen = javax.crypto.KeyGenerator.getInstance("AES", "AndroidKeyStore")
        gen.init(
            android.security.keystore.KeyGenParameterSpec.Builder(
                vaultKeyAlias,
                android.security.keystore.KeyProperties.PURPOSE_ENCRYPT or android.security.keystore.KeyProperties.PURPOSE_DECRYPT
            )
                .setBlockModes(android.security.keystore.KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(android.security.keystore.KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build()
        )
        return gen.generateKey()
    }

    /** الناتج: [طول الـIV][IV][نص مشفّر + MAC]. */
    private fun vaultWrap(plain: ByteArray): ByteArray {
        if (plain.isEmpty()) throw IllegalArgumentException("empty key")
        val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(javax.crypto.Cipher.ENCRYPT_MODE, vaultKeystoreKey())
        val iv = cipher.iv
        val ct = cipher.doFinal(plain)
        return byteArrayOf(iv.size.toByte()) + iv + ct
    }

    private fun vaultUnwrap(wrapped: ByteArray): ByteArray {
        if (wrapped.size < 3) throw IllegalArgumentException("bad wrapped key")
        val ivLen = wrapped[0].toInt() and 0xFF
        if (ivLen <= 0 || wrapped.size <= 1 + ivLen) throw IllegalArgumentException("bad wrapped key")
        val iv = wrapped.copyOfRange(1, 1 + ivLen)
        val ct = wrapped.copyOfRange(1 + ivLen, wrapped.size)
        val cipher = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            javax.crypto.Cipher.DECRYPT_MODE,
            vaultKeystoreKey(),
            javax.crypto.spec.GCMParameterSpec(128, iv)
        )
        return cipher.doFinal(ct)
    }
}
