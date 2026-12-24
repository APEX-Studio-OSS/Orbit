package com.orbit.apex

import android.app.KeyguardManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import androidx.core.net.toUri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

internal interface EngineObserver {
    fun attach(engine: FlutterEngine)
}

class MainActivity : FlutterActivity() {
    private lateinit var channel: MethodChannel
    private var pending: MethodChannel.Result? = null

    private val mainThread = Handler(Looper.getMainLooper())
    private val decoder = Executors.newSingleThreadExecutor()
    private var reading = false
    private var curtain: View? = null
    private var tileGeneration = 0

    // A new intent can arrive during the final unlock animation. Do not
    // activate the editor until Android reports that both locks have cleared.
    private fun afterTileUnlock(deliver: (Boolean) -> Unit) {
        val id = ++tileGeneration
        val guard = getSystemService(KeyguardManager::class.java)
        val deadline = android.os.SystemClock.elapsedRealtime() + 3000L
        fun check() {
            if (isDestroyed || isFinishing) return
            when {
                id != tileGeneration || guard == null -> deliver(false)
                !guard.isKeyguardLocked && !guard.isDeviceLocked -> deliver(true)
                android.os.SystemClock.elapsedRealtime() >= deadline -> deliver(false)
                else -> mainThread.postDelayed({ check() }, 100L)
            }
        }
        check()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        if (Build.VERSION.SDK_INT >= 33) setRecentsScreenshotEnabled(false)
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= 31) {
            // Transfer the intact native ring to the matching first Flutter
            // frame. Flutter draws the trace and exit animation itself.
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
    }

    override fun onPause() {
        if (Build.VERSION.SDK_INT < 33) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        if (Build.VERSION.SDK_INT < 33) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    // Only Start Chat requests this, after Flutter has attached its text client.
    private var waitingForTileFocus = false
    private var tileImeDeadline = 0L
    private var nextImeRequest = 0L
    private val tileImeCheck = Runnable { showTileKeyboard() }

    private fun cancelTileKeyboard() {
        waitingForTileFocus = false
        tileImeDeadline = 0L
        mainThread.removeCallbacks(tileImeCheck)
    }

    private fun requestTileKeyboard() {
        cancelTileKeyboard()
        // A cold start can deliver the Flutter request before Android has
        // focused the window. Start the short retry budget only after focus.
        waitingForTileFocus = true
        tileImeDeadline = android.os.SystemClock.uptimeMillis() + 4500L
        nextImeRequest = 0L
        if (hasWindowFocus()) mainThread.post(tileImeCheck)
    }

    // On a cold tile launch Android can reject a focused editor until the
    // launcher has released its input connection. Stop as soon as the keyboard
    // appears so a later dismissal cannot trigger another request.
    private fun showTileKeyboard() {
        val now = android.os.SystemClock.uptimeMillis()
        if (now >= tileImeDeadline || !hasWindowFocus() || isFinishing || isDestroyed) {
            cancelTileKeyboard()
            return
        }
        if (waitingForTileFocus) {
            waitingForTileFocus = false
            tileImeDeadline = now + 2400L
        }
        val editor = currentFocus ?: window.decorView.findFocus()
        if (Build.VERSION.SDK_INT >= 30 &&
            editor?.rootWindowInsets?.isVisible(WindowInsets.Type.ime()) == true
        ) {
            cancelTileKeyboard()
            return
        }
        if (editor != null && editor.isAttachedToWindow && now >= nextImeRequest) {
            val ime = getSystemService(InputMethodManager::class.java)
            if (Build.VERSION.SDK_INT >= 30) {
                // InsetsController can schedule presentation while the input
                // connection is attaching. isAcceptingText can still be false.
                if (nextImeRequest != 0L && ime?.isActive(editor) == true && ime.isAcceptingText) {
                    ime.showSoftInput(editor, InputMethodManager.SHOW_IMPLICIT)
                }
                editor.windowInsetsController?.show(WindowInsets.Type.ime())
                nextImeRequest = now + 350L
            } else if (ime?.isActive(editor) == true && ime.isAcceptingText &&
                ime.showSoftInput(editor, InputMethodManager.SHOW_IMPLICIT)
            ) {
                cancelTileKeyboard()
                return
            }
        }
        mainThread.postDelayed(tileImeCheck, 50L)
    }

    override fun onUserInteraction() {
        cancelTileKeyboard()
        super.onUserInteraction()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) {
            if (!waitingForTileFocus) cancelTileKeyboard()
        } else if (tileImeDeadline != 0L) {
            mainThread.removeCallbacks(tileImeCheck)
            mainThread.post(tileImeCheck)
        }
    }

    override fun onStop() {
        tileGeneration++
        cancelTileKeyboard()
        super.onStop()
    }

    private fun uncover() {
        curtain?.let { (it.parent as? android.view.ViewGroup)?.removeView(it) }
        curtain = null
    }

    override fun onDestroy() {
        mainThread.removeCallbacksAndMessages(null)
        decoder.shutdownNow()
        pending = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        (application as? EngineObserver)?.attach(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.orbit.apex/documents")
        channel.setMethodCallHandler { call, reply ->
            when {
                call.method == "privateCopy" -> {
                    try {
                        val text = call.arguments as String
                        val clip = ClipData.newPlainText("Orbit", text)
                        clip.description.extras = PersistableBundle().apply {
                            putBoolean("android.content.extra.IS_SENSITIVE", true)
                        }
                        getSystemService(ClipboardManager::class.java)!!.setPrimaryClip(clip)
                        reply.success(null)
                    } catch (_: Exception) {
                        reply.error("copy", "Could not copy.", null)
                    }
                }
                call.method == "showTileKeyboard" -> {
                    requestTileKeyboard()
                    reply.success(null)
                }
                call.method == "tileReady" -> {
                    uncover()
                    reply.success(null)
                }
                call.method == "takeTile" -> {
                    if (NewChatTile.consume(intent)) {
                        afterTileUnlock { reply.success(it) }
                    } else {
                        reply.success(false)
                    }
                }
                call.method == "root" -> reply.success(noBackupFilesDir.absolutePath)
                call.method == "buildInfo" -> {
                    @Suppress("DEPRECATION")
                    val info = packageManager.getPackageInfo(packageName, 0)
                    @Suppress("DEPRECATION")
                    val code = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                    reply.success(
                        mapOf(
                            "version" to info.versionName,
                            "code" to code,
                            "links" to OrbitDestinations.allowed,
                        )
                    )
                }
                call.method == "website" -> {
                    val key = call.arguments as? String ?: ""
                    val address = OrbitDestinations.allowed[key]
                    if (address == null) {
                        reply.error("unavailable", "This page is unavailable.", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val site = Intent(Intent.ACTION_VIEW, address.toUri())
                        site.addCategory(Intent.CATEGORY_BROWSABLE)
                        startActivity(site)
                        reply.success(null)
                    } catch (_: Exception) {
                        reply.error("website", "No browser was available to open the website.", null)
                    }
                }
                pending != null || reading -> reply.error("busy", "Finish choosing a photo first.", null)
                call.method == "photo" -> {
                    pending = reply
                    val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                        putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                    }
                    try {
                        startActivityForResult(picker, 702)
                    } catch (_: Exception) {
                        finishPhoto(null, "The photo is unavailable. Choose a local file.")
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // No destination, SQL, or filename can be supplied by a launch intent.
        if (NewChatTile.consume(intent)) {
            if (curtain == null) {
                val cover = View(this).apply {
                    setBackgroundColor(getColor(R.color.launch))
                    isClickable = true
                }
                curtain = cover
                addContentView(cover, android.view.ViewGroup.LayoutParams(-1, -1))
                mainThread.postDelayed({ if (curtain === cover) uncover() }, 10000)
            }
            val generation = tileGeneration + 1
            afterTileUnlock { unlocked ->
                if (unlocked) channel.invokeMethod("newChat", null)
                else if (generation == tileGeneration) uncover()
            }
        }
    }

    private fun finishPhoto(value: Any?, error: String? = null) {
        val reply = pending
        pending = null
        if (error != null) reply?.error("photo", error, null)
        else reply?.success(value)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 702) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val uri = data?.data
        if (resultCode != RESULT_OK) {
            finishPhoto(null)
            return
        }
        val owner = pending ?: return
        if (uri == null || uri.scheme != "content" || uri.authority.isNullOrBlank() || uri.userInfo != null || data.clipData?.itemCount?.let { it > 1 } == true) {
            finishPhoto(null, "The photo is unavailable. Choose a local file.")
            return
        }
        reading = true
        val timeout = Runnable { if (pending === owner) finishPhoto(null, "The photo is unavailable. Choose a local file.") }
        mainThread.postDelayed(timeout, 12000)
        decoder.execute {
            var issue = "The photo is unavailable. Choose a local file."
            val result = try {
                issue = "Choose a valid image file."
                require(contentResolver.getType(uri)?.startsWith("image/") == true)
                val buffer = ByteArrayOutputStream()
                issue = "The photo could not be read from this provider."
                requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                    val chunk = ByteArray(8192)
                    while (true) {
                        val size = input.read(chunk)
                        if (size < 0) break
                        require(size > 0 && !Thread.currentThread().isInterrupted)
                        if (buffer.size() + size > 8 * 1024 * 1024) {
                            issue = "This image exceeds 8 MiB. Choose a smaller photo."
                            throw IllegalArgumentException()
                        }
                        buffer.write(chunk, 0, size)
                    }
                }
                issue = "This image is invalid or unsupported."
                AvatarDecoder.decode(buffer.toByteArray())
            } catch (_: AvatarDecoder.TooLarge) {
                issue = "The image exceeds 64 megapixels or 16,000 pixels on one side."
                null
            } catch (_: Exception) {
                null
            }
            runOnUiThread {
                mainThread.removeCallbacks(timeout)
                reading = false
                if (pending === owner) finishPhoto(result, if (result == null) issue else null)
            }
        }
    }
}
