package com.vender.vendervpn

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

class VenderVpnTileService : TileService() {

    override fun onTileAdded() {
        super.onTileAdded()
        refreshTile()
    }

    override fun onStartListening() {
        super.onStartListening()
        refreshTile()
    }

    override fun onClick() {
        super.onClick()
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(EXTRA_TOGGLE_VPN, true)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val pendingIntent = PendingIntent.getActivity(
                this,
                REQUEST_CODE_OPEN_APP,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            startActivityAndCollapse(pendingIntent)
        } else {
            launchLegacy(intent)
        }
    }

    @Suppress("DEPRECATION")
    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun launchLegacy(intent: Intent) {
        startActivityAndCollapse(intent)
    }

    private fun refreshTile() {
        val tile = qsTile ?: return
        val active = isVpnActive()
        tile.state = if (active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.label = getString(R.string.app_name)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = if (active) "Connected" else "Tap to connect"
        }
        tile.updateTile()
    }

    private fun isVpnActive(): Boolean {
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            if (cm != null) {
                val activeNetwork = cm.activeNetwork
                val caps = if (activeNetwork != null) {
                    cm.getNetworkCapabilities(activeNetwork)
                } else {
                    null
                }
                if (caps?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true) {
                    return true
                }
            }
        } catch (_: Exception) {
            // Fall back to cached Flutter state if system connectivity check fails.
        }

        return try {
            val prefs = applicationContext.getSharedPreferences(
                FLUTTER_PREFS_NAME,
                Context.MODE_PRIVATE,
            )
            val savedState = prefs.getString(KEY_VPN_STATE_CACHE, null)
                ?: prefs.getString(KEY_VPN_STATE_LEGACY, null)
            savedState.equals("CONNECTED", ignoreCase = true)
        } catch (_: Exception) {
            false
        }
    }

    companion object {
        const val EXTRA_TOGGLE_VPN = "toggle_vpn"
        private const val REQUEST_CODE_OPEN_APP = 1001
        private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_VPN_STATE_CACHE = "flutter.vpn_state_key"
        private const val KEY_VPN_STATE_LEGACY = "flutter.vpn_state"
    }
}
