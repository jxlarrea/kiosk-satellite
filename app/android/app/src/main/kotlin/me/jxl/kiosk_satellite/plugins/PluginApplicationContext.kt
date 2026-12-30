package me.jxl.kiosk_satellite.plugins

import android.content.BroadcastReceiver
import android.content.ComponentCallbacks
import android.content.ComponentName
import android.content.Context
import android.content.ContextParams
import android.content.ContextWrapper
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.content.SharedPreferences
import android.content.pm.PackageInfo
import android.content.res.Configuration
import android.database.DatabaseErrorHandler
import android.database.sqlite.SQLiteDatabase
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.UserHandle
import android.view.Display
import android.view.WindowManager
import android.webkit.WebView
import androidx.annotation.RequiresApi
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Proxy
import java.util.concurrent.Executor

internal interface PluginAttributedThrowable {
    val pluginId: String
}

internal class PluginContextUnsupportedException(
    override val pluginId: String,
    message: String,
) : UnsupportedOperationException(message), PluginAttributedThrowable

internal class PluginContextStateException(
    override val pluginId: String,
    message: String,
) : IllegalStateException(message), PluginAttributedThrowable

/**
 * Application [Context] handed to a plugin session by [PluginHost.applicationContext].
 *
 * Plugins can stop, update or disable without restarting Kiosk Satellite, so
 * this wrapper scopes storage and SharedPreferences to the plugin, blocks UI
 * windows, activity launches and DevicePolicyManager on the application
 * context and releases any BroadcastReceiver or ServiceConnection the plugin
 * leaves behind when the session ends.
 */
internal open class PluginApplicationContext protected constructor(
    base: Context,
    protected val state: SessionState,
) : ContextWrapper(base) {

    internal class Registration<T : Any>(val owner: Context, val target: T) {
        override fun equals(other: Any?): Boolean =
            other is Registration<*> && owner === other.owner && target === other.target

        override fun hashCode(): Int =
            31 * System.identityHashCode(owner) + System.identityHashCode(target)
    }

    internal class SessionState(
        val hostContext: Context,
        val pluginId: String,
        val pluginRoot: File,
        val isAlive: () -> Boolean,
        val isStopping: () -> Boolean,
        val webViewPackage: () -> String? = ::systemWebViewPackage,
    ) {
        private val lock = Any()
        private var closed = false
        private val receivers = LinkedHashSet<Registration<BroadcastReceiver>>()
        private val connections = LinkedHashSet<Registration<ServiceConnection>>()
        private val componentCallbacks = LinkedHashSet<Registration<ComponentCallbacks>>()

        fun isClosed(): Boolean = synchronized(lock) { closed }

        /** Active during start, configure, execute and onEvent. */
        fun checkActive() {
            if (isClosed() || !isAlive()) {
                throw PluginContextStateException(pluginId, "Plugin session has ended")
            }
        }

        /** Open while active and while stop() runs so teardown calls succeed. */
        fun checkOpen() {
            if (isClosed() || (!isAlive() && !isStopping())) {
                throw PluginContextStateException(pluginId, "Plugin session has ended")
            }
        }

        /**
         * Open during normal execution and stop(), plus deferred Chromium/WebView
         * main-looper native cleanup (AwContents.destroyNatives on Android 8 to 10)
         * that runs after WebView.destroy() and session close have already returned.
         */
        fun checkOpenOrWebViewTeardown() {
            if (!isClosed() && (isAlive() || isStopping())) return
            if (isWebViewTeardownStack()) return
            throw PluginContextStateException(pluginId, "Plugin session has ended")
        }

        fun recordReceiver(owner: Context, receiver: BroadcastReceiver): Boolean = synchronized(lock) {
            if (closed || !isAlive()) false else {
                receivers.add(Registration(owner, receiver))
                true
            }
        }

        fun forgetReceiver(owner: Context, receiver: BroadcastReceiver) = synchronized(lock) {
            receivers.remove(Registration(owner, receiver))
        }

        fun recordConnection(owner: Context, conn: ServiceConnection): Boolean = synchronized(lock) {
            if (closed || !isAlive()) false else {
                connections.add(Registration(owner, conn))
                true
            }
        }

        fun forgetConnection(owner: Context, conn: ServiceConnection) = synchronized(lock) {
            connections.remove(Registration(owner, conn))
        }

        fun recordComponentCallbacks(owner: Context, callbacks: ComponentCallbacks): Boolean = synchronized(lock) {
            if (closed || (!isAlive() && !isStopping())) false else {
                componentCallbacks.add(Registration(owner, callbacks))
                true
            }
        }

        fun forgetComponentCallbacks(owner: Context, callbacks: ComponentCallbacks) = synchronized(lock) {
            componentCallbacks.remove(Registration(owner, callbacks))
        }

        fun close() {
            val remainingReceivers: List<Registration<BroadcastReceiver>>
            val remainingConnections: List<Registration<ServiceConnection>>
            val remainingCallbacks: List<Registration<ComponentCallbacks>>
            synchronized(lock) {
                if (closed) return
                closed = true
                remainingReceivers = receivers.toList()
                remainingConnections = connections.toList()
                remainingCallbacks = componentCallbacks.toList()
                receivers.clear()
                connections.clear()
                componentCallbacks.clear()
            }
            for (entry in remainingReceivers) {
                try {
                    entry.owner.unregisterReceiver(entry.target)
                } catch (_: IllegalArgumentException) {
                    // Already unregistered.
                }
            }
            for (entry in remainingConnections) {
                try {
                    entry.owner.unbindService(entry.target)
                } catch (_: IllegalArgumentException) {
                    // Already unbound or never connected.
                }
            }
            for (entry in remainingCallbacks) {
                try {
                    entry.owner.unregisterComponentCallbacks(entry.target)
                } catch (_: Exception) {
                    // Already unregistered.
                }
            }
        }
    }

    companion object {
        private const val PREFS_PREFIX = "plugin."
        private val STORAGE_SUBDIRS = listOf("files", "cache", "code_cache", "no_backup", "databases", "dirs")

        fun create(
            base: Context,
            pluginId: String,
            pluginRoot: File,
            isAlive: () -> Boolean,
            isStopping: () -> Boolean,
            webViewPackage: () -> String? = ::systemWebViewPackage,
        ): PluginApplicationContext {
            var root = base
            while (root is PluginApplicationContext) root = root.baseContext
            val host = root.applicationContext ?: root
            return wrap(
                base,
                SessionState(host, pluginId, pluginRoot, isAlive, isStopping, webViewPackage),
            )
        }

        internal fun systemWebViewPackage(): String? {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                runCatching { WebView.getCurrentWebViewPackage()?.packageName }
                    .getOrNull()
                    ?.takeIf { it.isNotEmpty() }
                    ?.let { return it }
            }
            return runCatching {
                val info = Class.forName("android.webkit.WebViewFactory")
                    .getMethod("getLoadedPackageInfo")
                    .invoke(null) as? PackageInfo
                info?.packageName?.takeIf { it.isNotEmpty() }
            }.getOrNull()
        }

        internal fun isWebViewTeardownStack(
            frames: Array<StackTraceElement> = Throwable().stackTrace,
        ): Boolean = frames.any { frame ->
            val name = frame.className
            name.startsWith("org.chromium.") ||
                name.startsWith("android.webkit.") ||
                name.startsWith("com.android.webview.") ||
                name.startsWith("com.google.android.webview.")
        }

        internal fun wrap(base: Context, state: SessionState): PluginApplicationContext = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> Api34(base, state)
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> Api31(base, state)
            else -> PluginApplicationContext(base, state)
        }

        /** Directories under plugin-data/<id> that hold files counted and cleared as plugin storage. */
        fun storageDirs(pluginRoot: File): List<File> = STORAGE_SUBDIRS.map { File(pluginRoot, it) }

        fun sharedPreferencesPrefix(pluginId: String): String = "$PREFS_PREFIX$pluginId."

        fun deletePluginSharedPreferences(context: Context, pluginId: String) {
            val dir = sharedPrefsDir(context) ?: return
            val prefix = sharedPreferencesPrefix(pluginId)
            dir.listFiles()?.forEach { file ->
                if (file.name.startsWith(prefix)) deletePrefFile(context, file)
            }
        }

        fun deleteOrphanSharedPreferences(context: Context, installedIds: Set<String>) {
            val dir = sharedPrefsDir(context) ?: return
            dir.listFiles()?.forEach { file ->
                if (!file.name.startsWith(PREFS_PREFIX)) return@forEach
                val id = file.name.removePrefix(PREFS_PREFIX).substringBefore('.', "")
                if (id.isNotEmpty() && id !in installedIds) deletePrefFile(context, file)
            }
        }

        private fun sharedPrefsDir(context: Context): File? {
            val root = context.applicationInfo?.dataDir?.let(::File) ?: context.filesDir?.parentFile ?: return null
            return File(root, "shared_prefs").takeIf { it.isDirectory }
        }

        private fun deletePrefFile(context: Context, file: File) {
            val baseName = file.name.removeSuffix(".bak").removeSuffix(".xml")
            if (baseName != file.name && baseName.isNotEmpty()) {
                try {
                    context.deleteSharedPreferences(baseName)
                } catch (_: Throwable) {
                }
            }
            file.delete()
        }
    }

    protected fun unsupported(message: String): Nothing =
        throw PluginContextUnsupportedException(state.pluginId, message)

    protected fun ended(): Nothing =
        throw PluginContextStateException(state.pluginId, "Plugin session has ended")

    fun close() = state.close()

    override fun getApplicationContext(): Context {
        state.checkOpenOrWebViewTeardown()
        return this
    }

    /**
     * Prior to Android 13 (API 33), [ContextWrapper] did not override
     * [registerComponentCallbacks], so [Context.registerComponentCallbacks]
     * called `getApplicationContext().registerComponentCallbacks(...)` and
     * recursed infinitely when [getApplicationContext] returned `this`.
     */
    override fun registerComponentCallbacks(callback: ComponentCallbacks?) {
        state.checkOpen()
        if (callback == null) return
        val owner = state.hostContext
        owner.registerComponentCallbacks(callback)
        if (!state.recordComponentCallbacks(owner, callback)) {
            owner.unregisterComponentCallbacks(callback)
            ended()
        }
    }

    override fun unregisterComponentCallbacks(callback: ComponentCallbacks?) {
        if (callback == null) return
        val owner = state.hostContext
        if (state.isClosed()) return
        state.forgetComponentCallbacks(owner, callback)
        owner.unregisterComponentCallbacks(callback)
    }

    override fun getSystemService(name: String): Any? {
        state.checkOpenOrWebViewTeardown()
        return when (name) {
            WINDOW_SERVICE -> (super.getSystemService(name) as? WindowManager)?.let(::restrictedWindowManager)
            DEVICE_POLICY_SERVICE -> unsupported(
                "Use PluginHost device.owner methods instead of DevicePolicyManager"
            )
            else -> super.getSystemService(name)
        }
    }

    /**
     * Allows views such as Android's WebView to query display and window metrics
     * during layout and inset traversal while blocking direct window attachment.
     */
    private fun restrictedWindowManager(delegate: WindowManager): WindowManager =
        Proxy.newProxyInstance(
            WindowManager::class.java.classLoader,
            arrayOf(WindowManager::class.java),
        ) { proxy, method, args ->
            when (method.name) {
                "equals" -> proxy === args?.firstOrNull()
                "hashCode" -> System.identityHashCode(proxy)
                "toString" -> "PluginWindowManager(${state.pluginId})"
                "addView", "updateViewLayout", "removeView", "removeViewImmediate" ->
                    unsupported("Use PluginHost overlays, views or screensavers instead of WindowManager")
                else -> {
                    state.checkOpenOrWebViewTeardown()
                    try {
                        if (args == null) method.invoke(delegate) else method.invoke(delegate, *args)
                    } catch (e: InvocationTargetException) {
                        val target = e.targetException
                        if (method.name == "getCurrentWindowMetrics" &&
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                            (target is UnsupportedOperationException || target is IllegalArgumentException)
                        ) {
                            delegate.maximumWindowMetrics
                        } else {
                            throw target
                        }
                    }
                }
            }
        } as WindowManager

    override fun startActivity(intent: Intent?) {
        unsupported("Use PluginHost.runAction or executeCommand to launch apps")
    }

    override fun startActivity(intent: Intent?, options: Bundle?) {
        unsupported("Use PluginHost.runAction or executeCommand to launch apps")
    }

    override fun startActivities(intents: Array<out Intent>?) {
        unsupported("Use PluginHost.runAction or executeCommand to launch apps")
    }

    override fun startActivities(intents: Array<out Intent>?, options: Bundle?) {
        unsupported("Use PluginHost.runAction or executeCommand to launch apps")
    }

    override fun startService(service: Intent?): ComponentName? {
        state.checkActive()
        return super.startService(service)
    }

    @RequiresApi(Build.VERSION_CODES.O)
    override fun startForegroundService(service: Intent?): ComponentName? {
        state.checkActive()
        return super.startForegroundService(service)
    }

    override fun stopService(name: Intent?): Boolean {
        state.checkOpen()
        return super.stopService(name)
    }

    override fun sendBroadcast(intent: Intent?) {
        state.checkOpen()
        super.sendBroadcast(intent)
    }

    override fun sendBroadcast(intent: Intent?, receiverPermission: String?) {
        state.checkOpen()
        super.sendBroadcast(intent, receiverPermission)
    }

    override fun sendOrderedBroadcast(intent: Intent?, receiverPermission: String?) {
        state.checkOpen()
        super.sendOrderedBroadcast(intent, receiverPermission)
    }

    override fun sendOrderedBroadcast(
        intent: Intent,
        receiverPermission: String?,
        resultReceiver: BroadcastReceiver?,
        scheduler: Handler?,
        initialCode: Int,
        initialData: String?,
        initialExtras: Bundle?,
    ) {
        state.checkOpen()
        super.sendOrderedBroadcast(
            intent,
            receiverPermission,
            resultReceiver,
            scheduler,
            initialCode,
            initialData,
            initialExtras,
        )
    }

    protected fun registerTracked(receiver: BroadcastReceiver?, call: () -> Intent?): Intent? {
        if (receiver == null) {
            state.checkOpen()
            return call()
        }
        state.checkActive()
        val sticky = call()
        if (!state.recordReceiver(baseContext, receiver)) {
            try {
                baseContext.unregisterReceiver(receiver)
            } catch (_: IllegalArgumentException) {
            }
            ended()
        }
        return sticky
    }

    override fun registerReceiver(receiver: BroadcastReceiver?, filter: IntentFilter?): Intent? =
        registerTracked(receiver) { super.registerReceiver(receiver, filter) }

    @RequiresApi(Build.VERSION_CODES.O)
    override fun registerReceiver(receiver: BroadcastReceiver?, filter: IntentFilter?, flags: Int): Intent? =
        registerTracked(receiver) { super.registerReceiver(receiver, filter, flags) }

    override fun registerReceiver(
        receiver: BroadcastReceiver?,
        filter: IntentFilter?,
        broadcastPermission: String?,
        scheduler: Handler?,
    ): Intent? = registerTracked(receiver) {
        super.registerReceiver(receiver, filter, broadcastPermission, scheduler)
    }

    @RequiresApi(Build.VERSION_CODES.O)
    override fun registerReceiver(
        receiver: BroadcastReceiver?,
        filter: IntentFilter?,
        broadcastPermission: String?,
        scheduler: Handler?,
        flags: Int,
    ): Intent? = registerTracked(receiver) {
        super.registerReceiver(receiver, filter, broadcastPermission, scheduler, flags)
    }

    override fun unregisterReceiver(receiver: BroadcastReceiver?) {
        if (state.isClosed() && receiver != null) return
        if (receiver != null) state.forgetReceiver(baseContext, receiver)
        super.unregisterReceiver(receiver)
    }

    protected fun bindTracked(conn: ServiceConnection, call: () -> Boolean): Boolean {
        state.checkActive()
        val bound = call()
        if (!state.recordConnection(baseContext, conn)) {
            try {
                baseContext.unbindService(conn)
            } catch (_: IllegalArgumentException) {
            }
            ended()
        }
        return bound
    }

    override fun bindService(service: Intent, conn: ServiceConnection, flags: Int): Boolean =
        bindTracked(conn) { super.bindService(service, conn, flags) }

    @RequiresApi(Build.VERSION_CODES.Q)
    override fun bindService(service: Intent, flags: Int, executor: Executor, conn: ServiceConnection): Boolean =
        bindTracked(conn) { super.bindService(service, flags, executor, conn) }

    @RequiresApi(Build.VERSION_CODES.Q)
    override fun bindIsolatedService(
        service: Intent,
        flags: Int,
        instanceName: String,
        executor: Executor,
        conn: ServiceConnection,
    ): Boolean = bindTracked(conn) {
        super.bindIsolatedService(service, flags, instanceName, executor, conn)
    }

    @RequiresApi(Build.VERSION_CODES.R)
    override fun bindServiceAsUser(
        service: Intent,
        conn: ServiceConnection,
        flags: Int,
        user: UserHandle,
    ): Boolean = bindTracked(conn) {
        super.bindServiceAsUser(service, conn, flags, user)
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    override fun updateServiceGroup(conn: ServiceConnection, group: Int, importance: Int) {
        state.checkOpen()
        super.updateServiceGroup(conn, group, importance)
    }

    override fun unbindService(conn: ServiceConnection) {
        if (state.isClosed()) return
        state.forgetConnection(baseContext, conn)
        super.unbindService(conn)
    }

    override fun getDataDir(): File {
        state.checkOpen()
        return ensureDir(state.pluginRoot)
    }

    override fun getFilesDir(): File {
        state.checkOpen()
        return ensureDir(File(state.pluginRoot, "files"))
    }

    override fun getCacheDir(): File {
        state.checkOpen()
        return ensureDir(File(state.pluginRoot, "cache"))
    }

    override fun getCodeCacheDir(): File {
        state.checkOpen()
        return ensureDir(File(state.pluginRoot, "code_cache"))
    }

    override fun getNoBackupFilesDir(): File {
        state.checkOpen()
        return ensureDir(File(state.pluginRoot, "no_backup"))
    }

    override fun getExternalFilesDir(type: String?): File {
        state.checkOpen()
        val base = File(filesDir, "external")
        if (type.isNullOrEmpty()) return ensureDir(base)
        require(type.length <= 240 && type.split('/').all {
            it.isNotEmpty() && it != "." && it != ".." && '\\' !in it && '\u0000' !in it
        }) { "Invalid directory type" }
        return ensureDir(File(base, type))
    }

    override fun getExternalFilesDirs(type: String?): Array<File> = arrayOf(getExternalFilesDir(type))

    override fun getExternalCacheDir(): File = ensureDir(File(cacheDir, "external"))

    override fun getExternalCacheDirs(): Array<File> = arrayOf(getExternalCacheDir())

    @Suppress("DEPRECATION")
    @Deprecated("Deprecated in Android Context")
    override fun getExternalMediaDirs(): Array<File> {
        state.checkOpen()
        return emptyArray()
    }

    override fun getObbDir(): File = ensureDir(File(filesDir, "obb"))

    override fun getObbDirs(): Array<File> = arrayOf(getObbDir())

    override fun getDir(name: String, mode: Int): File {
        state.checkOpen()
        return ensureDir(File(ensureDir(File(state.pluginRoot, "dirs")), "app_${safeName(name, "directory")}"))
    }

    override fun getFileStreamPath(name: String): File {
        state.checkOpen()
        return File(filesDir, safeName(name, "file"))
    }

    override fun openFileInput(name: String): FileInputStream = FileInputStream(getFileStreamPath(name))

    override fun openFileOutput(name: String, mode: Int): FileOutputStream {
        require((mode and (MODE_PRIVATE or MODE_APPEND).inv()) == 0) { "Unsupported file mode" }
        return FileOutputStream(getFileStreamPath(name), (mode and MODE_APPEND) != 0)
    }

    override fun deleteFile(name: String): Boolean {
        val file = getFileStreamPath(name)
        return (PluginPackage.isLink(file) || file.isFile) && file.delete()
    }

    override fun fileList(): Array<String> {
        state.checkOpen()
        return File(state.pluginRoot, "files").list() ?: emptyArray()
    }

    override fun getDatabasePath(name: String): File {
        state.checkOpen()
        return File(ensureDir(File(state.pluginRoot, "databases")), safeName(name, "database"))
    }

    override fun openOrCreateDatabase(
        name: String,
        mode: Int,
        factory: SQLiteDatabase.CursorFactory?,
    ): SQLiteDatabase = openOrCreateDatabase(name, mode, factory, null)

    override fun openOrCreateDatabase(
        name: String,
        mode: Int,
        factory: SQLiteDatabase.CursorFactory?,
        errorHandler: DatabaseErrorHandler?,
    ): SQLiteDatabase {
        val path = getDatabasePath(name)
        var flags = SQLiteDatabase.CREATE_IF_NECESSARY
        if ((mode and MODE_ENABLE_WRITE_AHEAD_LOGGING) != 0) {
            flags = flags or SQLiteDatabase.ENABLE_WRITE_AHEAD_LOGGING
        }
        return SQLiteDatabase.openDatabase(path.path, factory, flags, errorHandler)
    }

    override fun deleteDatabase(name: String): Boolean = SQLiteDatabase.deleteDatabase(getDatabasePath(name))

    override fun databaseList(): Array<String> {
        state.checkOpen()
        return File(state.pluginRoot, "databases").list()
            ?.filter { !it.endsWith("-journal") && !it.endsWith("-wal") && !it.endsWith("-shm") }
            ?.toTypedArray() ?: emptyArray()
    }

    override fun getSharedPreferences(name: String, mode: Int): SharedPreferences {
        state.checkOpen()
        return super.getSharedPreferences(scopedPrefsName(name), MODE_PRIVATE)
    }

    override fun deleteSharedPreferences(name: String): Boolean {
        state.checkOpen()
        return super.deleteSharedPreferences(scopedPrefsName(name))
    }

    override fun moveSharedPreferencesFrom(sourceContext: Context?, name: String?): Boolean {
        unsupported("Moving SharedPreferences across contexts is unavailable to plugins")
    }

    override fun moveDatabaseFrom(sourceContext: Context?, name: String?): Boolean {
        unsupported("Moving databases across contexts is unavailable to plugins")
    }

    @RequiresApi(Build.VERSION_CODES.R)
    override fun createAttributionContext(attributionTag: String?): Context {
        state.checkOpen()
        return wrap(super.createAttributionContext(attributionTag), state)
    }

    override fun createConfigurationContext(overrideConfiguration: Configuration): Context {
        state.checkOpen()
        return wrap(super.createConfigurationContext(overrideConfiguration), state)
    }

    override fun createDisplayContext(display: Display): Context {
        state.checkOpen()
        return wrap(super.createDisplayContext(display), state)
    }

    override fun createWindowContext(type: Int, options: Bundle?): Context {
        unsupported("Use PluginHost overlays, views or screensavers instead of window contexts")
    }

    override fun createWindowContext(display: Display, type: Int, options: Bundle?): Context {
        unsupported("Use PluginHost overlays, views or screensavers instead of window contexts")
    }

    override fun createDeviceProtectedStorageContext(): Context {
        unsupported("Device-protected storage is unavailable to plugins")
    }

    override fun createPackageContext(packageName: String?, flags: Int): Context {
        state.checkOpen()
        if (!packageName.isNullOrEmpty() &&
            packageName != baseContext.packageName &&
            packageName == state.webViewPackage()
        ) {
            return wrap(super.createPackageContext(packageName, flags), state)
        }
        unsupported("Package contexts are unavailable to plugins")
    }

    override fun createContextForSplit(splitName: String?): Context {
        unsupported("Split contexts are unavailable to plugins")
    }

    private fun scopedPrefsName(name: String): String =
        sharedPreferencesPrefix(state.pluginId) + safeName(name, "SharedPreferences")

    private fun safeName(name: String, label: String): String {
        require(
            name.isNotEmpty() && name.length <= 120 && name != "." && name != ".." &&
                '/' !in name && '\\' !in name && '\u0000' !in name
        ) { "Invalid $label name" }
        return name
    }

    private fun ensureDir(dir: File): File {
        check(dir.isDirectory || dir.mkdirs()) { "Cannot create the plugin's storage" }
        return dir
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private open class Api31(base: Context, state: SessionState) : PluginApplicationContext(base, state) {
        override fun createContext(contextParams: ContextParams): Context {
            state.checkOpen()
            return wrap(super.createContext(contextParams), state)
        }
    }

    @RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private class Api34(base: Context, state: SessionState) : Api31(base, state) {
        override fun bindService(service: Intent, conn: ServiceConnection, flags: BindServiceFlags): Boolean =
            bindTracked(conn) { super.bindService(service, conn, flags) }

        override fun bindService(
            service: Intent,
            flags: BindServiceFlags,
            executor: Executor,
            conn: ServiceConnection,
        ): Boolean = bindTracked(conn) { super.bindService(service, flags, executor, conn) }

        override fun bindIsolatedService(
            service: Intent,
            flags: BindServiceFlags,
            instanceName: String,
            executor: Executor,
            conn: ServiceConnection,
        ): Boolean = bindTracked(conn) {
            baseContext.bindIsolatedService(service, flags, instanceName, executor, conn)
        }

        override fun bindServiceAsUser(
            service: Intent,
            conn: ServiceConnection,
            flags: BindServiceFlags,
            user: UserHandle,
        ): Boolean = bindTracked(conn) { super.bindServiceAsUser(service, conn, flags, user) }

        override fun createDeviceContext(deviceId: Int): Context {
            state.checkOpen()
            return wrap(super.createDeviceContext(deviceId), state)
        }
    }
}
