package me.jxl.kiosk_satellite.plugins

import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.provider.Settings
import me.jxl.kiosk_satellite.KioskAdminReceiver

/**
 * Android settings for plugins that declare device.owner. Writes go through DevicePolicyManager with KS's own
 * admin, so they work only while KS is the device owner, and Android decides which keys a device owner may change.
 */
internal class PluginDeviceOwner(private val context: Context) {
    companion object {
        private val NAMESPACES = setOf("global", "secure", "system")
        private val KEY = Regex("[A-Za-z0-9_.]{1,100}")
        const val MAX_VALUE = 1000

        /** Throws IllegalArgumentException for an unknown namespace or a key Android could never hold. */
        fun validate(namespace: String, key: String) {
            require(namespace in NAMESPACES) { "Namespace must be global, secure or system" }
            require(KEY.matches(key)) { "Invalid setting key" }
        }
    }

    private val dpm get() = context.getSystemService(DevicePolicyManager::class.java)

    fun owner() = dpm?.isDeviceOwnerApp(context.packageName) == true

    fun read(namespace: String, key: String): String? {
        validate(namespace, key)
        val resolver = context.contentResolver
        return when (namespace) {
            "global" -> Settings.Global.getString(resolver, key)
            "secure" -> Settings.Secure.getString(resolver, key)
            else -> Settings.System.getString(resolver, key)
        }
    }

    fun write(namespace: String, key: String, value: String) {
        validate(namespace, key)
        require(value.length <= MAX_VALUE) { "Setting value is too long" }
        val dpm = dpm
        check(dpm != null && dpm.isDeviceOwnerApp(context.packageName)) { "Kiosk Satellite is not the device owner" }
        val admin = ComponentName(context, KioskAdminReceiver::class.java)
        when (namespace) {
            "global" -> dpm.setGlobalSetting(admin, key, value)
            "secure" -> dpm.setSecureSetting(admin, key, value)
            else -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                dpm.setSystemSetting(admin, key, value)
            } else {
                throw UnsupportedOperationException("System settings need Android 9 or newer")
            }
        }
    }
}
