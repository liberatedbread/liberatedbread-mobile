package ca.pigscanfly.liberatedbread

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * Bluetooth Classic serial sockets for `android_classic_link_service.dart`,
 * which asks for the runtime permission before calling any of this. Each link
 * is known to Dart by a number, never reused.
 *
 * Every socket call blocks, so none is made on the main thread; every answer
 * goes back on it, which is where Flutter wants them.
 */
@SuppressLint("MissingPermission")
class ClassicSerialHandler(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private class Link(val socket: BluetoothSocket) {
        /** One thread, so writes go out whole and in order. */
        val writer: ExecutorService = Executors.newSingleThreadExecutor()
        var listening = false
    }

    private val channel = MethodChannel(messenger, CHANNEL).also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())

    /** Touched only on the main thread. */
    private val links = HashMap<Int, Link>()
    private var lastId = 0
    private var disposed = false

    private val adapter: BluetoothAdapter?
        get() = (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "paired" -> result.success(paired())
                "connect" -> connect(call, result)
                "listen" -> {
                    listen(call.argument<Int>("id")!!)
                    result.success(null)
                }
                "write" -> write(call, result)
                "close" -> {
                    links.remove(call.argument<Int>("id")!!)?.let(::close)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: SecurityException) {
            result.error("denied", "Bluetooth is not allowed", null)
        } catch (e: IllegalArgumentException) {
            result.error("bad_arguments", e.message, null)
        }
    }

    private fun paired(): List<Map<String, Any?>> =
        adapter?.bondedDevices.orEmpty().map { device ->
            mapOf(
                "address" to device.address,
                "name" to device.name,
                "uuids" to device.uuids.orEmpty().map { it.uuid.toString() },
            )
        }

    private fun connect(call: MethodCall, result: MethodChannel.Result) {
        val adapter = adapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("off", "Bluetooth is off", null)
            return
        }
        val device = adapter.getRemoteDevice(call.argument<String>("address")!!.uppercase())
        val uuid = UUID.fromString(call.argument<String>("uuid")!!)
        val secure = call.argument<Boolean>("secure")!!
        val timeoutMs = call.argument<Int>("timeoutMs")!!.toLong()
        val socket = try {
            if (secure) {
                device.createRfcommSocketToServiceRecord(uuid)
            } else {
                device.createInsecureRfcommSocketToServiceRecord(uuid)
            }
        } catch (e: IOException) {
            result.error("connect", e.message, null)
            return
        }
        // connect() takes no deadline and cannot be interrupted; closing the
        // socket under it is the documented way to end it.
        val giveUp = Runnable { closeQuietly(socket) }
        main.postDelayed(giveUp, timeoutMs)
        Thread {
            var failure: String? = null
            try {
                // An inquiry in progress slows a connect enough to fail it.
                // It needs a permission this does not otherwise.
                try {
                    adapter.cancelDiscovery()
                } catch (_: SecurityException) {
                }
                socket.connect()
            } catch (e: IOException) {
                failure = e.message ?: "connect failed"
            } catch (e: SecurityException) {
                failure = "Bluetooth is not allowed"
            }
            main.post {
                main.removeCallbacks(giveUp)
                if (failure != null || disposed) {
                    closeQuietly(socket)
                    result.error("connect", failure ?: "the app is closing", null)
                } else {
                    lastId += 1
                    links[lastId] = Link(socket)
                    result.success(lastId)
                }
            }
        }.start()
    }

    private fun listen(id: Int) {
        val link = links[id] ?: return
        if (link.listening) return
        link.listening = true
        Thread {
            val buffer = ByteArray(4096)
            try {
                val input = link.socket.inputStream
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    val bytes = buffer.copyOf(count)
                    main.post { tell("data", mapOf("id" to id, "bytes" to bytes)) }
                }
            } catch (_: IOException) {
                // The device hung up, or close() did: both end here.
            }
            main.post { tell("closed", mapOf("id" to id)) }
        }.start()
    }

    private fun tell(method: String, arguments: Map<String, Any>) {
        if (!disposed) channel.invokeMethod(method, arguments)
    }

    private fun write(call: MethodCall, result: MethodChannel.Result) {
        val link = links[call.argument<Int>("id")!!]
        val bytes = call.argument<ByteArray>("bytes")!!
        if (link == null) {
            result.error("closed", "the link is closed", null)
            return
        }
        try {
            link.writer.execute {
                val failure = try {
                    link.socket.outputStream.write(bytes)
                    null
                } catch (e: IOException) {
                    e.message ?: "write failed"
                }
                main.post {
                    if (failure == null) result.success(null) else result.error("write", failure, null)
                }
            }
        } catch (_: RejectedExecutionException) {
            result.error("closed", "the link is closed", null)
        }
    }

    private fun close(link: Link) {
        link.writer.shutdown()
        closeQuietly(link.socket)
    }

    private fun closeQuietly(socket: BluetoothSocket) {
        try {
            socket.close()
        } catch (_: IOException) {
        }
    }

    fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        links.values.forEach(::close)
        links.clear()
    }

    private companion object {
        const val CHANNEL = "ca.pigscanfly.liberatedbread/classic_serial"
    }
}
