// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A camera on a USB cable (OTG), read only: lib/storage/usb_camera.dart.
//
// Cameras are still-image devices (USB class 6) and speak PTP; Android's android.mtp.MtpDevice speaks it
// too (MTP is built on PTP). The camera's storages are walked as one tree, as its card: DCIM/100CANON/…
// (with more than one storage, each is a folder of its own named after it). Files are listed, read whole
// or in parts (GetPartialObject64, Android 7+) and copied into the app's cache. Nothing is ever written to
// the camera.
//
// Not tried with a camera yet.
package dev.mfilm.mfilm_enlarger

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.mtp.MtpConstants
import android.mtp.MtpDevice
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors

class CameraChannel(private val activity: Activity, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    companion object {
        private const val ACTION_PERMISSION = "dev.mfilm.mfilm_enlarger.USB_CAMERA_PERMISSION"
    }

    private val ctx: Context = activity.applicationContext
    private val usb = ctx.getSystemService(Context.USB_SERVICE) as UsbManager
    private val methods = MethodChannel(messenger, "mfilm/camera")
    private val events = EventChannel(messenger, "mfilm/camera/events")
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var plugReceiver: BroadcastReceiver? = null

    /** The open cameras: device name -> its session and its tree. Touched from the main thread (available,
     *  a camera unplugged, dispose) and from the worker (open, listDir, read): a concurrent map. */
    private val open = ConcurrentHashMap<String, Session>()

    private class Node(val handle: Int, val storage: Int, val name: String, val dir: Boolean, val size: Long, val modified: Long)

    private class Session(val device: MtpDevice) {
        /** "path" -> its children (listed as asked). */
        val children = HashMap<String, List<Node>>()
        val byPath = HashMap<String, Node>()
    }

    init {
        methods.setMethodCallHandler { call, result ->
            val id = call.argument<String>("id")
            when (call.method) {
                "list" -> result.success(cameras().map { mapOf("id" to it.deviceName, "name" to name(it)) })
                "open" -> open(id!!, result)
                "available" -> result.success(id != null && usb.deviceList.containsKey(id) && open.containsKey(id))
                "listDir", "read", "copyToLocal" -> io.execute {
                    try {
                        val s = open[id] ?: throw IllegalStateException("not open")
                        val path = call.argument<String>("path") ?: ""
                        val out: Any? = when (call.method) {
                            "listDir" -> listDir(s, path).map {
                                mapOf("name" to it.name, "dir" to it.dir, "size" to it.size, "modified" to it.modified)
                            }
                            "read" -> read(s, path, (call.argument<Number>("offset") ?: 0).toLong(), (call.argument<Number>("length") ?: -1).toLong())
                            else -> copyToLocal(s, path, call.argument<String>("dest")!!)
                        }
                        main.post { result.success(out) }
                    } catch (e: NoSuchElementException) {
                        main.post { result.error("not_found", e.message, null) }
                    } catch (e: Exception) {
                        main.post { result.error(if (id != null && !usb.deviceList.containsKey(id)) "gone" else "io", e.message, null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
        events.setStreamHandler(this)
    }

    fun dispose() {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        onCancel(null)
        for (s in open.values) runCatching { s.device.close() }
        open.clear()
        io.shutdown()
    }

    private fun cameras(): List<UsbDevice> = usb.deviceList.values.filter { d ->
        (0 until d.interfaceCount).any { d.getInterface(it).interfaceClass == UsbConstants.USB_CLASS_STILL_IMAGE }
    }

    private fun name(d: UsbDevice): String =
        runCatching { listOfNotNull(d.manufacturerName, d.productName).joinToString(" ") }.getOrDefault("").ifBlank { "" }

    // ------------------------------------------------------------ permission and session

    private fun open(id: String, result: MethodChannel.Result) {
        val d = usb.deviceList[id]
        if (d == null) {
            result.success(false)
            return
        }
        if (usb.hasPermission(d)) {
            io.execute { val ok = session(d); main.post { result.success(ok) } }
            return
        }
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                runCatching { ctx.unregisterReceiver(this) }
                val granted = i.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                if (!granted) {
                    result.success(false)
                    return
                }
                io.execute { val ok = session(d); main.post { result.success(ok) } }
            }
        }
        val filter = IntentFilter(ACTION_PERMISSION)
        register(receiver, filter, exported = false)
        val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        val pi = PendingIntent.getBroadcast(ctx, 0, Intent(ACTION_PERMISSION).setPackage(ctx.packageName), flags)
        usb.requestPermission(d, pi)
    }

    private fun session(d: UsbDevice): Boolean {
        open.remove(d.deviceName)?.let { runCatching { it.device.close() } }
        val conn = usb.openDevice(d) ?: return false
        val mtp = MtpDevice(d)
        if (!mtp.open(conn)) {
            conn.close()
            return false
        }
        open[d.deviceName] = Session(mtp)
        return true
    }

    // ------------------------------------------------------------ the tree

    /** The storages at the root: one storage is the root itself; more are folders named after them. */
    private fun roots(s: Session): List<Node> {
        val ids = s.device.storageIds ?: return emptyList()
        if (ids.size == 1) return objects(s, ids[0], -1)
        return ids.map { sid ->
            val info = s.device.getStorageInfo(sid)
            Node(-1, sid, (info?.description ?: "Storage $sid").replace('/', '_'), true, 0, 0)
        }
    }

    /** The objects in a folder of a storage (parent -1: its root; 0xFFFFFFFF in PTP). */
    private fun objects(s: Session, storage: Int, parent: Int): List<Node> {
        val handles = s.device.getObjectHandles(storage, 0, if (parent == -1) -1 else parent) ?: return emptyList()
        return handles.toList().mapNotNull { h ->
            val info = s.device.getObjectInfo(h) ?: return@mapNotNull null
            val dir = info.format == MtpConstants.FORMAT_ASSOCIATION
            val size = if (Build.VERSION.SDK_INT >= 24) info.compressedSizeLong else info.compressedSize.toLong() and 0xFFFFFFFFL
            Node(h, storage, info.name, dir, size, info.dateModified * 1000L)
        }
    }

    private fun listDir(s: Session, path: String): List<Node> {
        s.children[path]?.let { return it }
        val kids = if (path.isEmpty()) {
            roots(s)
        } else {
            val n = node(s, path)
            if (!n.dir) return emptyList()
            if (n.handle == -1) objects(s, n.storage, -1) else objects(s, n.storage, n.handle)
        }
        s.children[path] = kids
        for (k in kids) s.byPath[if (path.isEmpty()) k.name else "$path/${k.name}"] = k
        return kids
    }

    /** The object at [path], its folders listed on the way (names are matched regardless of case). */
    private fun node(s: Session, path: String): Node {
        s.byPath[path]?.let { return it }
        var at = ""
        var found: Node? = null
        for (part in path.split('/')) {
            val kids = listDir(s, at)
            found = kids.firstOrNull { it.name == part } ?: kids.firstOrNull { it.name.equals(part, true) }
                ?: throw NoSuchElementException(path)
            at = if (at.isEmpty()) found.name else "$at/${found.name}"
        }
        return found ?: throw NoSuchElementException(path)
    }

    private fun read(s: Session, path: String, offset: Long, length: Long): ByteArray {
        val n = node(s, path)
        if (n.dir) throw NoSuchElementException(path)
        val end = if (length < 0) n.size else minOf(n.size, offset + length)
        val want = (end - offset).coerceAtLeast(0)
        if (want == 0L) return ByteArray(0)
        if (offset == 0L && want == n.size) return s.device.getObject(n.handle, n.size.toInt()) ?: throw IllegalStateException("read failed")
        if (Build.VERSION.SDK_INT < 24) {
            val all = s.device.getObject(n.handle, n.size.toInt()) ?: throw IllegalStateException("read failed")
            return all.copyOfRange(offset.toInt(), end.toInt())
        }
        val buf = ByteArray(want.toInt())
        val got = s.device.getPartialObject64(n.handle, offset, want, buf)
        return if (got.toInt() == buf.size) buf else buf.copyOf(got.toInt())
    }

    private fun copyToLocal(s: Session, path: String, dest: String): Long {
        val n = node(s, path)
        val out = File(dest)
        out.parentFile?.mkdirs()
        if (!s.device.importFile(n.handle, out.absolutePath)) throw IllegalStateException("copy failed")
        return out.length()
    }

    // ------------------------------------------------------------ plugged in and out

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context, i: Intent) {
                if (i.action == UsbManager.ACTION_USB_DEVICE_DETACHED) {
                    @Suppress("DEPRECATION")
                    val d = i.getParcelableExtra<UsbDevice>(UsbManager.EXTRA_DEVICE)
                    d?.let { open.remove(it.deviceName)?.let { s -> runCatching { s.device.close() } } }
                }
                sink?.success(i.action)
            }
        }
        plugReceiver = receiver
        val filter = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        register(receiver, filter, exported = true)
    }

    private fun register(receiver: BroadcastReceiver, filter: IntentFilter, exported: Boolean) {
        if (Build.VERSION.SDK_INT >= 33) {
            ctx.registerReceiver(receiver, filter, if (exported) Context.RECEIVER_EXPORTED else Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            ctx.registerReceiver(receiver, filter)
        }
    }

    override fun onCancel(arguments: Any?) {
        plugReceiver?.let { runCatching { ctx.unregisterReceiver(it) } }
        plugReceiver = null
        sink = null
    }
}
