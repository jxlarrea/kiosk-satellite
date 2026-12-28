package me.jxl.kiosk_satellite

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.os.Binder
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Parcel
import android.util.Log
import me.jxl.kiosk.rom.RomContract

/**
 * The volume buttons of an Echo Dot on the Kiosk Satellite Edition ROM or any
 * custom ROM implementing [me.jxl.kiosk.rom.IRomButtonService]
 * ([Headless.volumeClaim]).
 *
 * An app can claim the volume buttons with a Binder token of its own: while
 * the claim holds, each press arrives as a `VOLUME_BUTTON` broadcast instead
 * of changing local stream volume, and the claim ends automatically if the
 * token's process exits.
 */
object BiscuitVolumeButtons {
    private const val TAG = "BiscuitVolumeButtons"
    private const val BISCUIT_PACKAGE = "com.amazon.biscuit.service"
    private const val BISCUIT_DESCRIPTOR = "com.amazon.biscuit.service.IBiscuitService"
    private const val BISCUIT_TRANSACTION_CLAIM = 7
    private const val BISCUIT_VOLUME_BUTTON = "com.amazon.biscuit.service.VOLUME_BUTTON"
    private const val ROM_TRANSACTION_CLAIM = IBinder.FIRST_CALL_TRANSACTION + 0

    private val thread by lazy { HandlerThread("biscuit-volume").apply { start() } }
    private val handler by lazy { Handler(thread.looper) }
    private val token = Binder()

    private var context: Context? = null
    private var binder: IBinder? = null
    private var bound = false
    private var activeDescriptor: String = BISCUIT_DESCRIPTOR
    private var activeCode: Int = BISCUIT_TRANSACTION_CLAIM

    /** What Dart last asked for. Read again after the service restarts. */
    @Volatile private var wanted = false

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) {
            handler.post {
                binder = service
                send()
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            handler.post { binder = null }
        }
    }

    /** Listen for the presses; [onPress] gets "up" or "down". */
    fun attach(context: Context, onPress: (String) -> Unit) {
        if (!Headless.volumeClaim || this.context != null) return
        val appCtx = context.applicationContext
        this.context = appCtx
        val filter = IntentFilter().apply {
            addAction(BISCUIT_VOLUME_BUTTON)
            addAction(RomContract.ACTION_VOLUME_BUTTON)
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val direction = intent.getStringExtra("direction")
                if (direction == "up" || direction == "down") onPress(direction)
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            appCtx.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            appCtx.registerReceiver(receiver, filter)
        }
    }

    fun claim(claimed: Boolean) {
        if (context == null) return
        wanted = claimed
        handler.post {
            if (!bound) bind()
            send()
        }
    }

    private fun bind() {
        val ctx = context ?: return
        val isBiscuit = Headless.property("ro.biscuit.volume_claim") == "1"
        val intent = if (isBiscuit) {
            activeDescriptor = BISCUIT_DESCRIPTOR
            activeCode = BISCUIT_TRANSACTION_CLAIM
            Intent(BISCUIT_DESCRIPTOR).setPackage(BISCUIT_PACKAGE)
        } else {
            val cfg = RomProfile.current.buttons
            activeDescriptor = cfg.volumeDescriptor
            activeCode = ROM_TRANSACTION_CLAIM
            val raw = Intent(cfg.volumeDescriptor).apply {
                if (!cfg.volumePackage.isNullOrBlank()) setPackage(cfg.volumePackage)
            }
            val resolved = try {
                ctx.packageManager.resolveService(raw, 0)?.serviceInfo
            } catch (_: Exception) {
                null
            }
            if (resolved != null) {
                Intent(raw).setComponent(ComponentName(resolved.packageName, resolved.name))
            } else {
                raw
            }
        }
        bound = try {
            ctx.bindService(intent, connection, Context.BIND_AUTO_CREATE)
        } catch (e: Exception) {
            Log.w(TAG, "could not bind volume button service: $e")
            false
        }
    }

    private fun send() {
        val service = binder ?: return
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeInterfaceToken(activeDescriptor)
            data.writeStrongBinder(token)
            data.writeInt(if (wanted) 1 else 0)
            service.transact(activeCode, data, reply, 0)
            reply.readException()
        } catch (e: Exception) {
            Log.w(TAG, "volume button claim failed: $e")
        } finally {
            data.recycle()
            reply.recycle()
        }
    }
}
