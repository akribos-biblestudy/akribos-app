package de.akribos.app

import android.content.pm.ApplicationInfo
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.webkit.CookieManager
import android.webkit.WebStorage
import android.webkit.WebView
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.URI

class MainActivity : FlutterActivity() {
    private var focusedReading = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val attributes = window.attributes
            attributes.layoutInDisplayCutoutMode =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                } else {
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                }
            window.attributes = attributes
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && focusedReading) applyReadingSystemUi()
    }

    @Suppress("DEPRECATION")
    private fun applyReadingSystemUi() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val controller = window.insetsController ?: return
            val bars = WindowInsets.Type.statusBars() or WindowInsets.Type.navigationBars()
            if (focusedReading) {
                controller.systemBarsBehavior =
                    WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                controller.hide(bars)
            } else {
                controller.systemBarsBehavior = WindowInsetsController.BEHAVIOR_DEFAULT
                controller.show(bars)
            }
        } else {
            val flags = View.SYSTEM_UI_FLAG_FULLSCREEN or
                View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            val decor = window.decorView
            decor.systemUiVisibility = if (focusedReading) {
                decor.systemUiVisibility or flags
            } else {
                decor.systemUiVisibility and flags.inv()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.akribos.app/reading")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setFocused" -> {
                        focusedReading = call.arguments == true
                        applyReadingSystemUi()
                    }
                    "setKeepScreenOn" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                    }
                    else -> {
                        result.notImplemented()
                        return@setMethodCallHandler
                    }
                }
                result.success(null)
            }
        val storeUpdates = StoreUpdates(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.akribos.app/updates")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "info" -> storeUpdates.info(result)
                    "check" -> storeUpdates.check(result)
                    "openStore" -> result.success(storeUpdates.openStore())
                    else -> result.notImplemented()
                }
            }
        val publicBrowser = PublicBrowser(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.akribos.app/browser")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                result.success(publicBrowser.open(call.argument<String>("url")))
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "de.akribos.app/editor-session")
            .setMethodCallHandler { call, result ->
                if (call.method != "setSession") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val origin = call.argument<String>("origin")
                val session = call.argument<String>("session")
                val uri = try { origin?.let(::URI) } catch (_: Exception) { null }
                val debug = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
                val development = debug && uri?.host?.removeSurrounding("[", "]") in
                    listOf("localhost", "127.0.0.1", "::1", "10.0.2.2")
                if (uri == null || uri.host.isNullOrEmpty() || uri.rawUserInfo != null ||
                    uri.rawQuery != null || uri.rawFragment != null ||
                    (uri.rawPath.isNotEmpty() && uri.rawPath != "/") ||
                    (uri.scheme != "https" && !(development && uri.scheme == "http")) ||
                    (session != null && (session.isEmpty() || session.any {
                        it.code !in 0x21..0x7e || it in "\";,\\"
                    }))
                ) {
                    result.error("invalid_session", "Invalid editor session configuration.", null)
                    return@setMethodCallHandler
                }
                try {
                    val cookies = CookieManager.getInstance()
                    // No Domain or expiry: exact-host, session-only cookie. The
                    // encrypted Dart cookie jar remains the persistent authority.
                    cookies.removeAllCookies {
                        try {
                            WebStorage.getInstance().deleteAllData()
                            val cleaner = WebView(this)
                            cleaner.clearCache(true)
                            cleaner.clearHistory()
                            cleaner.destroy()
                            if (session == null) {
                                cookies.flush()
                                result.success(null)
                            } else {
                                val secure = if (uri.scheme == "https") "; Secure" else ""
                                cookies.setCookie(origin!!, "session=$session; Path=/; HttpOnly; SameSite=Lax$secure") { accepted ->
                                    try {
                                        if (accepted) {
                                            cookies.flush()
                                            result.success(null)
                                        } else {
                                            result.error("session_rejected", "Editor session was not accepted.", null)
                                        }
                                    } catch (_: Exception) {
                                        result.error("session_failed", "Editor session could not be prepared.", null)
                                    }
                                }
                            }
                        } catch (_: Exception) {
                            result.error("session_failed", "Editor session could not be prepared.", null)
                        }
                    }
                } catch (_: Exception) {
                    result.error("session_failed", "Editor session could not be prepared.", null)
                }
            }
    }
}
