package com.toco.intercambios

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var invitations: MethodChannel? = null
    private var listeningForLinks = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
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
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (listeningForLinks) {
            takeInvitationLink()?.let { invitations?.invokeMethod("openLink", it) }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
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
