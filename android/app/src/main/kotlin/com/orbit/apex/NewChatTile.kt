package com.orbit.apex

import android.app.KeyguardManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.core.service.quicksettings.PendingIntentActivityWrapper
import androidx.core.service.quicksettings.TileServiceCompat
import java.util.UUID

class NewChatTile : TileService() {
    companion object {
        private const val ACTION = "com.orbit.apex.NEW_CHAT"
        private var expiry = 0L
        private var token: String? = null

        // Both components use the same process. Consume each native request once.
        fun consume(intent: Intent): Boolean {
            val expected = token ?: return false
            if (android.os.SystemClock.elapsedRealtime() > expiry || intent.action != ACTION ||
                runCatching { intent.getStringExtra("request") }.getOrNull() != expected) return false
            token = null
            return true
        }
    }

    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            label = "Start Chat"
            icon = android.graphics.drawable.Icon.createWithResource(this@NewChatTile, R.mipmap.orbit_tile)
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var request = 0

    override fun onClick() {
        super.onClick()
        val id = ++request
        // The PendingIntent contract lets System UI authenticate and launch in
        // one operation. A second launch after unlockAndRun can be discarded
        // once the shade has closed. MainActivity also waits for keyguard exit.
        if (Build.VERSION.SDK_INT >= 34) {
            launch()
        } else if (isLocked || getSystemService(KeyguardManager::class.java)?.isDeviceLocked == true) {
            unlockAndRun { launchWhenDismissed(id, 30) }
        } else {
            launch()
        }
    }

    // The unlock callback may arrive before System UI has released the keyguard.
    // A second launch during that transition can be discarded by the shade.
    private fun launchWhenDismissed(id: Int, remaining: Int) {
        if (id != request) return
        val guard = getSystemService(KeyguardManager::class.java) ?: return
        if (!guard.isKeyguardLocked && !guard.isDeviceLocked) {
            launch()
        } else if (remaining > 0) {
            main.postDelayed({ launchWhenDismissed(id, remaining - 1) }, 100L)
        }
    }

    override fun onDestroy() {
        request++
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun launch() {
        expiry = android.os.SystemClock.elapsedRealtime() + 30000L
        token = UUID.randomUUID().toString()
        val target = Intent(this, MainActivity::class.java).apply {
            action = ACTION
            putExtra("request", token)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        // AndroidX chooses the API 24 or API 34 tile contract. The wrapper
        // adds the immutable flag and keeps this request private to Orbit.
        val launch = PendingIntentActivityWrapper(
            this, 42, target, PendingIntent.FLAG_UPDATE_CURRENT, false
        )
        TileServiceCompat.startActivityAndCollapse(this, launch)
    }
}
