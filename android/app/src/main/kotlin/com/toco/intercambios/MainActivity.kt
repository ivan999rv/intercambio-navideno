package com.toco.intercambios

import android.content.Intent
import android.net.Uri
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var invitations: MethodChannel? = null
    private var listeningForLinks = false
    private var drawProtection: MethodChannel? = null
    private var biometricRequest: CancellationSignal? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "com.toco.intercambios/notification_settings")
            .setMethodCallHandler { call, result ->
                if (call.method == "openSettings") {
                    val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    } else {
                        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                    }
                    startActivity(intent)
                    result.success(null)
                } else result.notImplemented()
            }
        val preferences = getSharedPreferences("toco_invitations", MODE_PRIVATE)
        invitations = MethodChannel(messenger, "com.toco.intercambios/invitations").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeInitialLink" -> {
                        listeningForLinks = true
                        result.success(takeInvitationLink())
                    }
                    "readPending" -> result.success(preferences.getString("pending", null))
                    "writePending" -> {
                        val saved = preferences.edit().putString("pending", call.arguments as? String).commit()
                        if (saved) result.success(null)
                        else result.error("storage", "No se pudo guardar la invitación.", null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(messenger, "com.toco.intercambios/share")
            .setMethodCallHandler { call, result ->
                val text = call.arguments as? String
                if (call.method != "shareText" || text.isNullOrBlank()) {
                    result.notImplemented()
                } else {
                    val intent = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, text)
                    }
                    startActivity(Intent.createChooser(intent, null))
                    result.success(true)
                }
            }
        drawProtection = MethodChannel(messenger, "com.toco.intercambios/draw_protection").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "confirmReveal") confirmReveal(result)
                else result.notImplemented()
            }
        }
    }

    private fun confirmReveal(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
            result.success("unavailable")
            return
        }
        val strength = BiometricManager.Authenticators.BIOMETRIC_STRONG
        val manager = getSystemService(BiometricManager::class.java)
        if (manager == null || manager.canAuthenticate(strength) != BiometricManager.BIOMETRIC_SUCCESS) {
            result.success("unavailable")
            return
        }
        if (biometricRequest != null) {
            result.success("canceled")
            return
        }
        val signal = CancellationSignal()
        biometricRequest = signal
        fun finish(decision: String) {
            if (biometricRequest !== signal) return
            biometricRequest = null
            result.success(decision)
        }
        try {
            BiometricPrompt.Builder(this)
                .setTitle("Protege la sorpresa")
                .setSubtitle("Confirma tu identidad para seguir al sorteo")
                .setAllowedAuthenticators(strength)
                .setNegativeButton("Cancelar", mainExecutor) { _, _ -> finish("canceled") }
                .build()
                .authenticate(signal, mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(value: BiometricPrompt.AuthenticationResult) {
                        finish("confirmed")
                    }
                    override fun onAuthenticationError(code: Int, message: CharSequence) {
                        finish("canceled")
                    }
                })
        } catch (_: RuntimeException) {
            finish("canceled")
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (listeningForLinks) {
            takeInvitationLink()?.let { invitations?.invokeMethod("openLink", it) }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        biometricRequest?.cancel()
        drawProtection?.setMethodCallHandler(null)
        drawProtection = null
        invitations?.setMethodCallHandler(null)
        invitations = null
        listeningForLinks = false
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun takeInvitationLink(): String? {
        val launch = intent ?: return null
        val uri = launch.data ?: return null
        if (launch.action != Intent.ACTION_VIEW || uri.scheme != "https" ||
            uri.host != "toco-aaae8.web.app" || uri.path != "/"
        ) return null
        launch.data = null
        return uri.toString()
    }
}
