// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What the app asks of the system beyond storage: lib/ui/platform/system.dart.
//   * appVersion: the installed version;
//   * jpeg: a PNG (the contact sheet drawn by Flutter) encoded as JPEG;
//   * shareImage: the system's share sheet for a picture in the gallery (its MediaStore URI);
//   * usbDevices: what is on the USB port (“What does the phone see?”);
//   * memory: the memory free now (an own LUT's table against it);
//   * pickFile: the system's file picker (an own LUT's .cube), copied into the cache.
package dev.mfilm.mfilm_enlarger

import android.app.Activity
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

class SystemChannel(private val activity: Activity, messenger: BinaryMessenger) {
    companion object {
        const val REQ_PICK_FILE = 4730
    }

    private val ctx: Context = activity.applicationContext
    private val channel = MethodChannel(messenger, "mfilm/system")
    private val io = Executors.newSingleThreadExecutor()

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "appVersion" -> result.success(appVersion())
                "jpeg" -> {
                    val png = call.argument<ByteArray>("png")!!
                    val quality = call.argument<Int>("quality") ?: 90
                    io.execute {
                        val out = try {
                            jpeg(png, quality)
                        } catch (_: Exception) {
                            null
                        }
                        activity.runOnUiThread { result.success(out) }
                    }
                }
                "shareImage" -> result.success(shareImage(call.argument<String>("path")!!, call.argument<String>("title")))
                "usbDevices" -> result.success(usbDevices())
                "memory" -> result.success(memory())
                "pickFile" -> pickFile(result)
                else -> result.notImplemented()
            }
        }
    }

    private var picked: MethodChannel.Result? = null

    /** The system's file picker (an own LUT's .cube); the file is copied into the cache. */
    private fun pickFile(result: MethodChannel.Result) {
        picked?.success(null)
        picked = result
        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            activity.startActivityForResult(i, REQ_PICK_FILE)
        } catch (e: Exception) {
            picked = null
            result.success(null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ_PICK_FILE) return false
        val r = picked ?: return true
        picked = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            r.success(null)
            return true
        }
        io.execute {
            val out = try {
                var name = "picked"
                ctx.contentResolver.query(uri, arrayOf(android.provider.OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                    if (it.moveToFirst()) name = it.getString(0) ?: name
                }
                val dir = File(ctx.cacheDir, "picked").apply { mkdirs() }
                val dst = File(dir, name.replace(Regex("[^A-Za-z0-9._ -]"), "_"))
                ctx.contentResolver.openInputStream(uri)!!.use { inp -> dst.outputStream().use { inp.copyTo(it) } }
                dst.absolutePath
            } catch (_: Exception) {
                null
            }
            activity.runOnUiThread { r.success(out) }
        }
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        io.shutdown()
    }

    private fun appVersion(): String? = try {
        @Suppress("DEPRECATION")
        ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionName
    } catch (_: Exception) {
        null
    }

    private fun jpeg(png: ByteArray, quality: Int): ByteArray? {
        val bmp = BitmapFactory.decodeByteArray(png, 0, png.size) ?: return null
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.JPEG, quality.coerceIn(50, 100), out)
        bmp.recycle()
        return out.toByteArray()
    }

    /** The MediaStore URI of a picture the library published (an absolute path under the shared storage). */
    private fun mediaUri(path: String): Uri? {
        val file = File(path)
        val coll = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        if (Build.VERSION.SDK_INT >= 29) {
            val root = Environment.getExternalStorageDirectory().absolutePath.trimEnd('/') + "/"
            if (!path.startsWith(root)) return null
            val rel = file.parent!!.removePrefix(root).trimEnd('/') + "/"
            ctx.contentResolver.query(coll, arrayOf(MediaStore.MediaColumns._ID),
                "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.DISPLAY_NAME}=?",
                arrayOf(rel, file.name), null)?.use { if (it.moveToFirst()) return ContentUris.withAppendedId(coll, it.getLong(0)) }
            return null
        }
        @Suppress("DEPRECATION")
        ctx.contentResolver.query(coll, arrayOf(MediaStore.MediaColumns._ID), "${MediaStore.MediaColumns.DATA}=?", arrayOf(path), null)?.use {
            if (it.moveToFirst()) return ContentUris.withAppendedId(coll, it.getLong(0))
        }
        return null
    }

    private fun shareImage(path: String, title: String?): Boolean {
        val uri = mediaUri(path) ?: return false
        val send = Intent(Intent.ACTION_SEND).apply {
            type = if (path.endsWith(".png", true)) "image/png" else "image/jpeg"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return try {
            activity.startActivity(Intent.createChooser(send, title))
            true
        } catch (_: Exception) {
            false
        }
    }

    /** The memory free now and in all (ActivityManager.MemoryInfo): whether an own LUT's table fits. */
    private fun memory(): Map<String, Any> {
        val am = ctx.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
        val mi = android.app.ActivityManager.MemoryInfo()
        am.getMemoryInfo(mi)
        return mapOf("available" to mi.availMem, "total" to mi.totalMem, "low" to mi.lowMemory)
    }

    private fun usbDevices(): List<String> {
        val usb = ctx.getSystemService(Context.USB_SERVICE) as? UsbManager ?: return emptyList()
        return usb.deviceList.values.map { d ->
            val classes = (0 until d.interfaceCount).map { d.getInterface(it).interfaceClass }.distinct()
            val kind = when {
                UsbConstants.USB_CLASS_STILL_IMAGE in classes -> "PTP"
                UsbConstants.USB_CLASS_MASS_STORAGE in classes -> "mass storage"
                else -> classes.joinToString(",") { "class $it" }
            }
            val name = runCatching { listOfNotNull(d.manufacturerName, d.productName).joinToString(" ") }.getOrDefault("").ifBlank { d.deviceName }
            "%s · %04x:%04x · %s".format(name, d.vendorId, d.productId, kind)
        }
    }
}
