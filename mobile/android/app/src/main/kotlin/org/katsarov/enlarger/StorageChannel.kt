// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The app's storage channel (lib/storage/android_storage.dart):
//   * the card, or any folder with DCIM on a USB drive or SD card, through the Storage Access Framework:
//     the user picks the drive's root once (ACTION_OPEN_DOCUMENT_TREE), the permission is persisted;
//     files are then listed, read, written, deleted and copied by paths relative to the picked folder;
//   * storage volume / USB events (a drive put in or taken out) on an event channel;
//   * prints published into Pictures/M-Film through MediaStore (seen by the gallery), and trashed there.
package org.katsarov.enlarger

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.IntentSender
import android.content.pm.PackageManager
import android.database.Cursor
import android.hardware.usb.UsbManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.os.StatFs
import android.os.storage.StorageManager
import android.os.storage.StorageVolume
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileNotFoundException
import java.io.FileOutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class StorageChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val REQ_PICK = 4701
        const val REQ_TRASH = 4702
        const val REQ_PERM = 4703
        const val REQ_WRITE = 4704
        private const val OCTET = "application/octet-stream"
        // how long a worker waits for the user's answer to the system's question before taking it as no
        private const val ASK_MS = 10 * 60 * 1000L
    }

    /** A question the system puts to the user for a worker thread (MediaStore's write or trash request): the
     *  worker waits for its answer, at most ASK_MS; the activity going away (dispose) answers no. */
    private class Ask {
        private val answered = CountDownLatch(1)
        @Volatile private var answer = false

        fun give(ok: Boolean) = synchronized(this) {
            if (answered.count > 0) {
                answer = ok
                answered.countDown()
            }
        }

        /** The answer; no answer in [ms] is no (and a later one is not taken). */
        fun await(ms: Long): Boolean {
            if (!answered.await(ms, TimeUnit.MILLISECONDS)) give(false)
            return answer
        }
    }

    private val ctx: Context = activity.applicationContext
    private val resolver = ctx.contentResolver
    private val io: ExecutorService = Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())
    private val methods = MethodChannel(messenger, "mfilm/storage")
    private val events = EventChannel(messenger, "mfilm/storage/events")

    private var pickResult: MethodChannel.Result? = null
    private var permResult: MethodChannel.Result? = null
    // the system's questions waiting for the user, by their request code (REQ_TRASH, REQ_WRITE): each its own
    private val asks = HashMap<Int, Ask>()

    // "tree|path" -> document id; children are cached as their folder is listed
    private val ids = HashMap<String, String>()

    init {
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }

    fun dispose() {
        // a question still open is answered no: the activity that would hear the answer is gone (recreated or
        // closed), and its worker must not wait for it
        synchronized(asks) {
            asks.values.forEach { it.give(false) }
            asks.clear()
        }
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        onCancel(null)
        io.shutdown()
    }

    // ------------------------------------------------------------ calls

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "paths" -> result.success(paths())
            "pickTree" -> pickTree(call.argument<String>("volume"), result)
            "persistedTrees" -> result.success(
                resolver.persistedUriPermissions.filter { it.isReadPermission && it.isWritePermission }.map { it.uri.toString() })
            "releaseTree" -> {
                val uri = Uri.parse(call.argument<String>("uri"))
                try {
                    resolver.releasePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                } catch (_: SecurityException) {
                }
                forget(uri)
                result.success(null)
            }
            "volumes" -> result.success(volumes())
            "mediaPermission" -> mediaPermission(call.argument<Boolean>("request") == true, result)
            else -> background(result) { work(call) }
        }
    }

    /** The calls that touch storage, on a worker thread. */
    private fun work(call: MethodCall): Any? {
        fun tree() = Uri.parse(call.argument<String>("uri")!!)
        fun path() = call.argument<String>("path") ?: ""
        return when (call.method) {
            "treeInfo" -> treeInfo(tree())
            "list" -> list(tree(), path())
            "read" -> read(tree(), path(), (call.argument<Number>("offset") ?: 0).toLong(), (call.argument<Number>("length") ?: -1).toLong())
            "write" -> { write(tree(), path(), call.argument<ByteArray>("bytes")!!, call.argument<Boolean>("append") == true); null }
            "replace" -> { replace(tree(), path(), call.argument<ByteArray>("bytes")!!); null }
            "delete" -> { delete(tree(), path()); null }
            "removeEmptyDir" -> removeEmptyDir(tree(), path())
            "copyToLocal" -> copyToLocal(tree(), path(), call.argument<String>("dest")!!)
            "freeBytes" -> try { StatFs(call.argument<String>("path")!!).availableBytes } catch (_: Exception) { null }
            "publishImage" -> publishImage(call.argument<String>("dir")!!, call.argument<String>("name")!!, call.argument<String>("src")!!)
            "trashImages" -> trashImages(call.argument<String>("dir")!!, call.argument<Boolean>("deep") == true)
            "legacyRolls" -> legacyRolls(call.argument<String>("from")!!)
            "askToMove" -> askToMove(call.argument<String>("from")!!)
            "moveRoll" -> moveRoll(call.argument<String>("from")!!, call.argument<String>("to")!!, call.argument<String>("dir")!!)
            else -> throw NotImplementedError(call.method)
        }
    }

    private class Fail(val code: String, message: String) : Exception(message)

    private fun background(result: MethodChannel.Result, f: () -> Any?) {
        io.execute {
            try {
                val v = f()
                main.post { result.success(v) }
            } catch (e: NotImplementedError) {
                main.post { result.notImplemented() }
            } catch (e: Fail) {
                main.post { result.error(e.code, e.message, null) }
            } catch (e: FileNotFoundException) {
                main.post { result.error("not_found", e.message, null) }
            } catch (e: SecurityException) {
                main.post { result.error("denied", e.message, null) }
            } catch (e: IllegalArgumentException) {
                // a tree whose drive is gone answers so on some phones
                main.post { result.error("gone", e.message, null) }
            } catch (e: Exception) {
                main.post { result.error("io", e.message ?: e.toString(), null) }
            }
        }
    }

    private fun paths(): Map<String, Any?> = mapOf(
        "files" to ctx.filesDir.absolutePath,
        "cache" to ctx.cacheDir.absolutePath,
        "externalFiles" to ctx.getExternalFilesDir(null)?.absolutePath,
        "pictures" to Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES).absolutePath,
        "sdk" to Build.VERSION.SDK_INT,
    )

    // ------------------------------------------------------------ picking the card

    private fun pickTree(volume: String?, result: MethodChannel.Result) {
        if (pickResult != null) {
            result.error("busy", "a picker is open", null)
            return
        }
        var intent: Intent? = null
        if (Build.VERSION.SDK_INT >= 29) {
            val sm = ctx.getSystemService(StorageManager::class.java)
            val v = sm.storageVolumes.firstOrNull { volume != null && it.uuid == volume }
                ?: sm.storageVolumes.firstOrNull { it.isRemovable && it.state == Environment.MEDIA_MOUNTED }
            intent = v?.createOpenDocumentTreeIntent()
        }
        if (intent == null) intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
            Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
        pickResult = result
        try {
            activity.startActivityForResult(intent, REQ_PICK)
        } catch (e: Exception) {
            pickResult = null
            result.error("io", e.message, null)
        }
    }

    /** From MainActivity.onActivityResult; true if it was ours. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        when (requestCode) {
            REQ_PICK -> {
                val r = pickResult ?: return true
                pickResult = null
                val uri = data?.data
                if (resultCode != Activity.RESULT_OK || uri == null) {
                    r.success(null)
                    return true
                }
                try {
                    resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                } catch (e: SecurityException) {
                    r.error("denied", e.message, null)
                    return true
                }
                forget(uri)
                r.success(mapOf("uri" to uri.toString(), "name" to treeName(uri)))
                return true
            }
            REQ_TRASH, REQ_WRITE -> {
                synchronized(asks) { asks.remove(requestCode) }?.give(resultCode == Activity.RESULT_OK)
                return true
            }
        }
        return false
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQ_PERM) return false
        val r = permResult
        permResult = null
        r?.success(grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED })
        return true
    }

    private fun volumes(): List<Map<String, Any?>> {
        val sm = ctx.getSystemService(StorageManager::class.java)
        return sm.storageVolumes.map { v: StorageVolume ->
            mapOf(
                "uuid" to v.uuid,
                "description" to v.getDescription(ctx),
                "removable" to v.isRemovable,
                "primary" to v.isPrimary,
                "state" to v.state,
            )
        }
    }

    /** The picked folder's name: a subfolder's own name, else its drive's description ("USB drive"). */
    private fun treeName(tree: Uri): String {
        val docId = DocumentsContract.getTreeDocumentId(tree)
        val volume = docId.substringBefore(':', "")
        val sub = docId.substringAfter(':', "")
        if (sub.isNotEmpty()) return sub.substringAfterLast('/')
        val sm = ctx.getSystemService(StorageManager::class.java)
        val v = sm.storageVolumes.firstOrNull { it.uuid != null && it.uuid.equals(volume, ignoreCase = true) }
        return v?.getDescription(ctx) ?: volume
    }

    private fun mediaPermission(request: Boolean, result: MethodChannel.Result) {
        val perm = when {
            Build.VERSION.SDK_INT >= 33 -> Manifest.permission.READ_MEDIA_IMAGES
            Build.VERSION.SDK_INT >= 29 -> Manifest.permission.READ_EXTERNAL_STORAGE
            else -> Manifest.permission.WRITE_EXTERNAL_STORAGE
        }
        if (activity.checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED) {
            result.success(true)
            return
        }
        if (!request || permResult != null) {
            result.success(false)
            return
        }
        permResult = result
        activity.requestPermissions(arrayOf(perm), REQ_PERM)
    }

    // ------------------------------------------------------------ events: drives in and out

    private var sink: EventChannel.EventSink? = null
    private var receiver: BroadcastReceiver? = null
    private var volumeCallback: Any? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        val r = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                // the drive's tree may answer differently now: look its folders up again
                synchronized(ids) { ids.clear() }
                sink?.success(intent?.action ?: "change")
            }
        }
        val media = IntentFilter().apply {
            addAction(Intent.ACTION_MEDIA_MOUNTED)
            addAction(Intent.ACTION_MEDIA_UNMOUNTED)
            addAction(Intent.ACTION_MEDIA_REMOVED)
            addAction(Intent.ACTION_MEDIA_EJECT)
            addAction(Intent.ACTION_MEDIA_BAD_REMOVAL)
            addAction(Intent.ACTION_MEDIA_CHECKING)
            addDataScheme("file")
        }
        val usb = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            ctx.registerReceiver(r, media, Context.RECEIVER_EXPORTED)
            ctx.registerReceiver(r, usb, Context.RECEIVER_EXPORTED)
        } else {
            ctx.registerReceiver(r, media)
            ctx.registerReceiver(r, usb)
        }
        receiver = r
        if (Build.VERSION.SDK_INT >= 30) {
            val sm = ctx.getSystemService(StorageManager::class.java)
            val cb = object : StorageManager.StorageVolumeCallback() {
                override fun onStateChanged(volume: StorageVolume) {
                    synchronized(ids) { ids.clear() }
                    main.post { sink?.success("volume:${volume.state}") }
                }
            }
            sm.registerStorageVolumeCallback(ctx.mainExecutor, cb)
            volumeCallback = cb
        }
    }

    override fun onCancel(arguments: Any?) {
        receiver?.let { try { ctx.unregisterReceiver(it) } catch (_: Exception) {} }
        receiver = null
        if (Build.VERSION.SDK_INT >= 30) {
            (volumeCallback as? StorageManager.StorageVolumeCallback)?.let {
                ctx.getSystemService(StorageManager::class.java).unregisterStorageVolumeCallback(it)
            }
        }
        volumeCallback = null
        sink = null
    }

    // ------------------------------------------------------------ the tree's files

    private class Doc(val id: String, val name: String, val dir: Boolean, val size: Long, val mtime: Long)

    private fun forget(tree: Uri) = synchronized(ids) { ids.keys.removeAll { it.startsWith("$tree|") } }

    private fun key(tree: Uri, path: String) = "$tree|$path"

    private fun parentOf(path: String) = if (path.contains('/')) path.substringBeforeLast('/') else ""

    private fun docUri(tree: Uri, id: String): Uri = DocumentsContract.buildDocumentUriUsingTree(tree, id)

    private fun children(tree: Uri, dirId: String, dirPath: String): List<Doc> {
        val uri = DocumentsContract.buildChildDocumentsUriUsingTree(tree, dirId)
        val cols = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED)
        val out = ArrayList<Doc>()
        val c: Cursor = resolver.query(uri, cols, null, null, null) ?: throw Fail("gone", "the drive does not answer")
        c.use {
            while (it.moveToNext()) {
                val d = Doc(it.getString(0), it.getString(1) ?: "", it.getString(2) == Document.MIME_TYPE_DIR,
                    if (it.isNull(3)) 0 else it.getLong(3), if (it.isNull(4)) 0 else it.getLong(4))
                out.add(d)
            }
        }
        synchronized(ids) {
            for (d in out) ids[key(tree, if (dirPath.isEmpty()) d.name else "$dirPath/${d.name}")] = d.id
        }
        return out
    }

    /** The document id at a path (names looked up regardless of case, as FAT does), or null. */
    private fun resolve(tree: Uri, path: String): String? {
        if (path.isEmpty()) return DocumentsContract.getTreeDocumentId(tree)
        if (path.split('/').any { it.isEmpty() || it == "." || it == ".." }) throw Fail("denied", "bad path")
        synchronized(ids) { ids[key(tree, path)] }?.let { return it }
        val parent = parentOf(path)
        val parentId = resolve(tree, parent) ?: return null
        val name = path.substringAfterLast('/')
        val kids = children(tree, parentId, parent)
        val d = kids.firstOrNull { it.name == name } ?: kids.firstOrNull { it.name.equals(name, ignoreCase = true) }
        return d?.id
    }

    /** Resolve, and once more from scratch if the cached id went stale. */
    private fun <T> withDoc(tree: Uri, path: String, f: (String) -> T): T {
        val id = resolve(tree, path) ?: throw Fail("not_found", path)
        return try {
            f(id)
        } catch (e: FileNotFoundException) {
            forget(tree)
            val again = resolve(tree, path) ?: throw Fail("not_found", path)
            if (again == id) throw e
            f(again)
        }
    }

    private fun mime(tree: Uri, id: String): String? {
        resolver.query(docUri(tree, id), arrayOf(Document.COLUMN_MIME_TYPE), null, null, null)?.use {
            if (it.moveToFirst()) return it.getString(0)
        }
        return null
    }

    private fun treeInfo(tree: Uri): Map<String, Any?> {
        val held = resolver.persistedUriPermissions.any { it.uri == tree && it.isReadPermission }
        if (!held) return mapOf("available" to false, "name" to "", "hasDcim" to false)
        return try {
            val root = DocumentsContract.getTreeDocumentId(tree)
            val m = mime(tree, root)
            if (m == null) {
                forget(tree)
                mapOf("available" to false, "name" to treeName(tree), "hasDcim" to false)
            } else {
                val dcim = resolve(tree, "DCIM")
                val isDir = dcim != null && mime(tree, dcim) == Document.MIME_TYPE_DIR
                mapOf("available" to true, "name" to treeName(tree), "hasDcim" to isDir)
            }
        } catch (e: Exception) {
            forget(tree)
            mapOf("available" to false, "name" to "", "hasDcim" to false)
        }
    }

    private fun list(tree: Uri, path: String): List<Map<String, Any?>> {
        val id = resolve(tree, path) ?: return emptyList()
        return children(tree, id, path).map {
            mapOf("name" to it.name, "dir" to it.dir, "size" to it.size, "mtime" to it.mtime)
        }
    }

    private fun read(tree: Uri, path: String, offset: Long, length: Long): ByteArray = withDoc(tree, path) { id ->
        val pfd = resolver.openFileDescriptor(docUri(tree, id), "r") ?: throw Fail("io", "cannot open $path")
        pfd.use {
            FileInputStream(it.fileDescriptor).use { s ->
                val ch = s.channel
                val size = ch.size()
                if (offset > 0) ch.position(offset)
                val n = if (length < 0) size - offset else minOf(length, size - offset)
                if (n <= 0) return@withDoc ByteArray(0)
                val buf = ByteArray(n.toInt())
                var got = 0
                while (got < buf.size) {
                    val k = s.read(buf, got, buf.size - got)
                    if (k < 0) break
                    got += k
                }
                if (got == buf.size) buf else buf.copyOf(got)
            }
        }
    }

    /** A file at path: found, or made in its (existing) folder. */
    private fun fileFor(tree: Uri, path: String): String {
        resolve(tree, path)?.let { return it }
        val parent = parentOf(path)
        val parentId = resolve(tree, parent) ?: throw Fail("not_found", parent)
        val uri = DocumentsContract.createDocument(resolver, docUri(tree, parentId), OCTET, path.substringAfterLast('/'))
            ?: throw Fail("io", "cannot create $path")
        val id = DocumentsContract.getDocumentId(uri)
        synchronized(ids) { ids[key(tree, path)] = id }
        return id
    }

    private fun writeMode(tree: Uri, id: String, mode: String, bytes: ByteArray) {
        val pfd = resolver.openFileDescriptor(docUri(tree, id), mode) ?: throw Fail("io", "cannot open for writing")
        pfd.use {
            FileOutputStream(it.fileDescriptor).use { s ->
                s.write(bytes)
                s.flush()
                try { s.fd.sync() } catch (_: Exception) {}
            }
        }
    }

    private fun write(tree: Uri, path: String, bytes: ByteArray, append: Boolean) {
        val id = fileFor(tree, path)
        if (!append) {
            writeMode(tree, id, "wt", bytes)
            return
        }
        try {
            writeMode(tree, id, "wa", bytes)
        } catch (e: Exception) {
            // a provider without append: the whole file again, with the new bytes at its end
            val old = read(tree, path, 0, -1)
            writeMode(tree, id, "wt", old + bytes)
        }
    }

    /**
     * A file's new content. SAF cannot rename over a file, so: the new content is first written beside it
     * (NAME.tmp, a backup should the next step be cut short), then over the file itself, checked by
     * reading it back, and the backup removed.
     */
    private fun replace(tree: Uri, path: String, bytes: ByteArray) {
        val tmpPath = "$path.tmp"
        val tmpId = fileFor(tree, tmpPath)
        writeMode(tree, tmpId, "wt", bytes)
        val id = resolve(tree, path) ?: throw Fail("not_found", path)
        writeMode(tree, id, "wt", bytes)
        if (!read(tree, path, 0, -1).contentEquals(bytes)) throw Fail("io", "$path did not take the new content (backup in $tmpPath)")
        try {
            DocumentsContract.deleteDocument(resolver, docUri(tree, tmpId))
        } catch (_: Exception) {
        }
        synchronized(ids) { ids.remove(key(tree, tmpPath)) }
    }

    private fun delete(tree: Uri, path: String) {
        val id = resolve(tree, path) ?: throw Fail("not_found", path)
        if (mime(tree, id) == Document.MIME_TYPE_DIR) throw Fail("denied", "$path is a folder")
        if (!DocumentsContract.deleteDocument(resolver, docUri(tree, id))) throw Fail("io", "cannot delete $path")
        synchronized(ids) { ids.remove(key(tree, path)) }
    }

    private fun removeEmptyDir(tree: Uri, path: String): Boolean {
        if (path.isEmpty()) return false
        val id = resolve(tree, path) ?: return false
        if (mime(tree, id) != Document.MIME_TYPE_DIR) return false
        if (children(tree, id, path).isNotEmpty()) return false
        val ok = try { DocumentsContract.deleteDocument(resolver, docUri(tree, id)) } catch (_: Exception) { false }
        if (ok) forget(tree)
        return ok
    }

    private fun copyToLocal(tree: Uri, path: String, dest: String): Long = withDoc(tree, path) { id ->
        val uri = docUri(tree, id)
        val out = File(dest)
        out.parentFile?.mkdirs()
        var n = 0L
        (resolver.openInputStream(uri) ?: throw Fail("io", "cannot open $path")).use { input ->
            FileOutputStream(out).use { o ->
                val buf = ByteArray(1 shl 20)
                while (true) {
                    val k = input.read(buf)
                    if (k < 0) break
                    o.write(buf, 0, k)
                    n += k
                }
                o.flush()
            }
        }
        // the RAW's own time, as shutil.copy2 keeps it
        resolver.query(uri, arrayOf(Document.COLUMN_LAST_MODIFIED), null, null, null)?.use {
            if (it.moveToFirst() && !it.isNull(0) && it.getLong(0) > 0) out.setLastModified(it.getLong(0))
        }
        n
    }

    // ------------------------------------------------------------ prints in the gallery

    private fun picturesCollection(): Uri =
        if (Build.VERSION.SDK_INT >= 29) MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        else MediaStore.Images.Media.EXTERNAL_CONTENT_URI

    private fun copyInto(uri: Uri, src: File) {
        (resolver.openOutputStream(uri, "wt") ?: throw Fail("io", "cannot write $uri")).use { o ->
            src.inputStream().use { it.copyTo(o, 1 shl 20) }
        }
    }

    /** Pictures/... (relative dir) + name, from a local file; pending until whole. Returns the file's path. */
    private fun publishImage(dir: String, name: String, src: String): String {
        val source = File(src)
        if (!source.isFile) throw Fail("not_found", src)
        val rel = dir.trimEnd('/') + "/"
        if (Build.VERSION.SDK_INT < 29) {
            val folder = File(Environment.getExternalStorageDirectory(), rel)
            folder.mkdirs()
            val dst = File(folder, name)
            val tmp = File(folder, name.substringBeforeLast('.') + ".part")
            source.copyTo(tmp, overwrite = true)
            if (!tmp.renameTo(dst)) {
                dst.delete()
                if (!tmp.renameTo(dst)) throw Fail("io", "cannot rename into $dst")
            }
            MediaScannerConnection.scanFile(ctx, arrayOf(dst.absolutePath), arrayOf("image/jpeg"), null)
            return dst.absolutePath
        }
        val coll = picturesCollection()
        var existing: Uri? = null
        resolver.query(coll, arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns.RELATIVE_PATH}=? AND ${MediaStore.MediaColumns.DISPLAY_NAME}=?", arrayOf(rel, name), null)?.use {
            if (it.moveToFirst()) existing = ContentUris.withAppendedId(coll, it.getLong(0))
        }
        val old = existing
        if (old != null) {
            // developed again: the print the app made is rewritten in place, hidden while it is
            try {
                resolver.update(old, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 1) }, null, null)
                copyInto(old, source)
                resolver.update(old, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
                return File(Environment.getExternalStorageDirectory(), rel + name).absolutePath
            } catch (_: SecurityException) {
                // not the app's own (made before a reinstall): a new one goes beside it
            }
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "image/jpeg")
            put(MediaStore.MediaColumns.RELATIVE_PATH, rel)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val uri = resolver.insert(coll, values) ?: throw Fail("io", "MediaStore refused $rel$name")
        try {
            copyInto(uri, source)
            resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        var finalName = name
        resolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) finalName = it.getString(0) ?: name
        }
        return File(Environment.getExternalStorageDirectory(), rel + finalName).absolutePath
    }

    // ------------------------------------------------------------ moving the prints to another folder

    private val rollDir = Regex("^\\d{3}-\\d{4}-\\d{2}-\\d{2}$")

    /** The roll folders (NNN-YYYY-MM-DD) with pictures in [from] (Pictures/M-Film, the old folder). */
    private fun legacyRolls(from: String): List<String> {
        val base = from.trimEnd('/') + "/"
        val out = sortedSetOf<String>()
        if (Build.VERSION.SDK_INT < 29) {
            File(Environment.getExternalStorageDirectory(), base).listFiles()?.forEach { d ->
                if (d.isDirectory && rollDir.matches(d.name) && (d.listFiles()?.any { it.isFile } == true)) out.add(d.name)
            }
            return out.toList()
        }
        val coll = picturesCollection()
        resolver.query(coll, arrayOf(MediaStore.MediaColumns.RELATIVE_PATH), "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?",
            arrayOf("$base%"), null)?.use {
            while (it.moveToNext()) {
                val rest = (it.getString(0) ?: continue).removePrefix(base).trimEnd('/')
                if (rollDir.matches(rest)) out.add(rest)
            }
        }
        return out.toList()
    }

    /** The pictures under [base] (a RELATIVE_PATH prefix) this install did not make: they need the user's yes. */
    private fun notOurs(base: String): List<Uri> {
        val coll = picturesCollection()
        val out = ArrayList<Uri>()
        resolver.query(coll, arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.OWNER_PACKAGE_NAME),
            "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?", arrayOf("$base%"), null)?.use {
            while (it.moveToNext()) if (it.getString(1) != ctx.packageName) out.add(ContentUris.withAppendedId(coll, it.getLong(0)))
        }
        return out
    }

    /** The system's question [req] (its intent from [sender], made on the main thread), asked from a worker
     *  thread: true if the user said yes; no answer in ASK_MS, or the activity gone, is no. */
    private fun askSystem(req: Int, sender: () -> IntentSender): Boolean {
        val ask = Ask()
        synchronized(asks) {
            asks.remove(req)?.give(false)            // one question of a kind at a time: an older one is over
            asks[req] = ask
        }
        main.post {
            try {
                activity.startIntentSenderForResult(sender(), req, null, 0, 0, 0)
            } catch (e: Exception) {
                ask.give(false)
            }
        }
        val ok = ask.await(ASK_MS)
        synchronized(asks) { if (asks[req] === ask) asks.remove(req) }
        return ok
    }

    /** Android 11+: one question for all the old folder's pictures the app did not make itself (made before it
     *  was installed again). True when there is nothing to ask or the user said yes. */
    private fun askToMove(from: String): Boolean {
        if (Build.VERSION.SDK_INT < 30) return true
        val uris = notOurs(from.trimEnd('/') + "/")
        if (uris.isEmpty()) return true
        return askSystem(REQ_WRITE) { MediaStore.createWriteRequest(resolver, uris).intentSender }
    }

    /** Moves one roll's pictures from [from]/[dir] to [to]/[dir] without copying them where the system allows
     *  (MediaStore: a new RELATIVE_PATH; Android 7-9: a rename). A picture whose name is taken in the new
     *  folder, or that may not be moved, stays where it is (counted in "left"): nothing is lost. */
    private fun moveRoll(from: String, to: String, dir: String): Map<String, Any> {
        val src = from.trimEnd('/') + "/" + dir + "/"
        val dst = to.trimEnd('/') + "/" + dir + "/"
        var moved = 0
        var left = 0
        if (Build.VERSION.SDK_INT < 29) {
            val a = File(Environment.getExternalStorageDirectory(), src)
            val b = File(Environment.getExternalStorageDirectory(), dst)
            b.mkdirs()
            a.listFiles()?.filter { it.isFile }?.forEach { f ->
                val t = File(b, f.name)
                if (!t.exists() && f.renameTo(t)) {
                    moved++
                    MediaScannerConnection.scanFile(ctx, arrayOf(f.absolutePath, t.absolutePath), null, null)
                } else {
                    left++
                }
            }
            if (a.listFiles()?.isEmpty() == true) a.delete()
            return mapOf("moved" to moved, "left" to left)
        }
        val coll = picturesCollection()
        val taken = HashSet<String>()
        resolver.query(coll, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), "${MediaStore.MediaColumns.RELATIVE_PATH}=?", arrayOf(dst), null)?.use {
            while (it.moveToNext()) it.getString(0)?.let { n -> taken.add(n) }
        }
        val items = ArrayList<Pair<Uri, String>>()
        resolver.query(coll, arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME),
            "${MediaStore.MediaColumns.RELATIVE_PATH}=?", arrayOf(src), null)?.use {
            while (it.moveToNext()) items.add(ContentUris.withAppendedId(coll, it.getLong(0)) to (it.getString(1) ?: ""))
        }
        for ((u, name) in items) {
            if (name in taken) {
                left++
                continue
            }
            try {
                if (resolver.update(u, ContentValues().apply { put(MediaStore.MediaColumns.RELATIVE_PATH, dst) }, null, null) > 0) moved++ else left++
            } catch (_: SecurityException) {
                left++
            }
        }
        return mapOf("moved" to moved, "left" to left)
    }

    /** The images of a Pictures/... folder ([deep]: and of the folders in it, a roll's films) into the gallery's trash
     *  (Android 11+), or deleted. */
    private fun trashImages(dir: String, deep: Boolean): Map<String, Any?> {
        val rel = dir.trimEnd('/') + "/"
        if (Build.VERSION.SDK_INT < 29) {
            val folder = File(Environment.getExternalStorageDirectory(), rel)
            var deleted = 0
            folder.walkTopDown().maxDepth(if (deep) Int.MAX_VALUE else 1)
                .filter { it.isFile && it.name.lowercase().endsWith(".jpg") }.toList().forEach {
                if (it.delete()) {
                    deleted++
                    MediaScannerConnection.scanFile(ctx, arrayOf(it.absolutePath), null, null)
                }
            }
            return mapOf("trashed" to 0, "deleted" to deleted, "declined" to false)
        }
        val coll = picturesCollection()
        val uris = ArrayList<Uri>()
        // LIKE takes the "_" of a profile's folder for any letter: what it finds is checked again
        resolver.query(coll, arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.RELATIVE_PATH),
            "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?", arrayOf(if (deep) "$rel%" else rel), null)?.use {
            while (it.moveToNext()) {
                val at = it.getString(1) ?: continue
                val here = if (deep) at.startsWith(rel) else at == rel
                if (here) uris.add(ContentUris.withAppendedId(coll, it.getLong(0)))
            }
        }
        var trashed = 0
        var deleted = 0
        val notOurs = ArrayList<Uri>()
        for (u in uris) {
            try {
                if (Build.VERSION.SDK_INT >= 30) {
                    if (resolver.update(u, ContentValues().apply { put(MediaStore.MediaColumns.IS_TRASHED, 1) }, null, null) > 0) trashed++
                } else {
                    if (resolver.delete(u, null, null) > 0) deleted++
                }
            } catch (_: SecurityException) {
                notOurs.add(u)
            }
        }
        var declined = false
        if (notOurs.isNotEmpty() && Build.VERSION.SDK_INT >= 30) {
            // the system asks the user about files the app did not make
            if (askSystem(REQ_TRASH) { MediaStore.createTrashRequest(resolver, notOurs, true).intentSender }) {
                trashed += notOurs.size
            } else {
                declined = true
            }
        } else if (notOurs.isNotEmpty()) {
            declined = true
        }
        return mapOf("trashed" to trashed, "deleted" to deleted, "declined" to declined)
    }
}
