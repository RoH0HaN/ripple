package com.rohandebnath.ripple

import android.content.ContentUris
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import com.ryanheise.audioservice.AudioServiceActivity
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.media.audiofx.Equalizer
import android.net.Uri
import android.util.Size
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.MessageDigest
import kotlin.math.roundToInt

class MainActivity : AudioServiceActivity() {
    // Reading thousands of songs is slow, so do it off the main thread.
    private val io = Executors.newSingleThreadExecutor()
    private val art = Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())

    // The equalizer is kept outside the activity: the music (and its
    // equalizer) keeps going in the background after the screen is closed.
    companion object {
        private var equalizer: Equalizer? = null
        private var session = 0
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // "ripple/media" is the channel name. Dart uses the same name to call us.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ripple/media")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    // Back on the first screen: Ripple steps aside, like the
                    // Home button. Nothing is closed.
                    "toBackground" -> result.success(moveTaskToBack(true))
                    "querySongs" -> io.execute {
                        try {
                            val minMs = call.argument<Int>("minDurationMs") ?: 30_000
                            val songs = querySongs(minMs)
                            main.post { result.success(songs) }
                        } catch (e: Exception) {
                            main.post { result.error("QUERY_FAILED", e.message, null) }
                        }
                    }
                    "artwork" -> art.execute {
                        val id = call.argument<Number>("id")!!.toLong()
                        val size = call.argument<Int>("size") ?: 256
                        val bytes = try { loadArtwork(id, size) } catch (e: Exception) { null }
                        main.post { result.success(bytes) } // null = no cover
                    }
                    else -> result.notImplemented()
                }
            }

        // The exact place in the song, for playing on several phones at once
        // (lib/features/player/true_position.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ripple/position")
            .setMethodCallHandler { call, result ->
                if (call.method == "now") result.success(truePosition(flutterEngine))
                else result.notImplemented()
            }

        // An update that was downloaded before (lib/core/update/update_file.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ripple/update")
            .setMethodCallHandler { call, result ->
                val name = call.argument<String>("name")
                io.execute {
                    val answer: Any? = try {
                        when (call.method) {
                            "ready" -> updateReady(
                                name, call.argument<Number>("size")?.toLong() ?: 0L,
                                call.argument<String>("sha256"),
                            )
                            "open" -> openInstaller(name)
                            "tidy" -> deleteOldUpdates(keep = name)
                            else -> null
                        }
                    } catch (e: Exception) {
                        null // Dart downloads it again
                    }
                    main.post { result.success(answer) }
                }
            }

        // Ripple's equalizer (lib/features/player/equalizer.dart). It sits on
        // the player's audio session, apart from how songs are loaded.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ripple/equalizer")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "attach" -> {
                            val id = call.argument<Int>("session") ?: 0
                            if (id != session || equalizer == null) {
                                equalizer?.release()
                                equalizer = null
                                session = id
                                if (id != 0) equalizer = Equalizer(0, id)
                            }
                            val eq = equalizer
                            if (eq == null) {
                                result.success(null)
                            } else {
                                val range = eq.bandLevelRange
                                result.success(
                                    mapOf(
                                        "min" to range[0] / 100.0,
                                        "max" to range[1] / 100.0,
                                        "bands" to (0 until eq.numberOfBands.toInt()).map {
                                            eq.getCenterFreq(it.toShort()) / 1000.0
                                        },
                                    )
                                )
                            }
                        }
                        "apply" -> {
                            val eq = equalizer
                            if (eq != null) {
                                val on = call.argument<Boolean>("enabled") ?: false
                                val gains = call.argument<List<Double>>("gains") ?: emptyList()
                                if (on) {
                                    gains.forEachIndexed { i, db ->
                                        if (i < eq.numberOfBands) {
                                            eq.setBandLevel(i.toShort(), (db * 100).roundToInt().toShort())
                                        }
                                    }
                                }
                                eq.enabled = on
                            }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (t: Throwable) {
                    // Some phones refuse an equalizer: tell Dart, keep playing.
                    result.error("equalizer", t.message, null)
                }
            }
    }

    // The folder where the ota_update plugin saves the APKs it downloads.
    private val updates get() = File(filesDir, "ota_update")

    private fun updateFile(name: String?): File? =
        if (name != null && Regex("ripple-[0-9.]+\\.apk").matches(name)) File(updates, name) else null

    /** Is this update here, whole and undamaged? */
    private fun updateReady(name: String?, size: Long, sha256: String?): Boolean {
        val file = updateFile(name) ?: return false
        if (size <= 0 || !file.isFile || file.length() != size) return false
        if (sha256 == null) return true
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(256 * 1024)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                digest.update(buffer, 0, n)
            }
        }
        val found = digest.digest().joinToString("") { "%02x".format(it) }
        return found.equals(sha256, ignoreCase = true)
    }

    /** Opens Android's installer, the same way the plugin does. */
    @Suppress("DEPRECATION")
    private fun openInstaller(name: String?): Boolean {
        val file = updateFile(name) ?: return false
        if (!file.isFile) return false
        // (See res/xml/filepaths.xml for this address.)
        val uri = Uri.parse(
            "content://$packageName.ota_update_provider/internal_apk_storage/${file.name}"
        )
        startActivity(
            Intent(Intent.ACTION_INSTALL_PACKAGE)
                .setData(uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        return true
    }

    /** Deletes the APKs of other versions; returns how many bytes that freed. */
    private fun deleteOldUpdates(keep: String?): Long {
        var freed = 0L
        updates.listFiles()?.forEach { file ->
            if (file.isFile && file.name.endsWith(".apk") && file.name != keep) {
                val size = file.length()
                if (file.delete()) freed += size
            }
        }
        return freed
    }

    /**
     * Where the music really is, straight from the player inside just_audio
     * (the plugin has no call for it). Found by name, so a future version
     * that looks different simply gives null, and Dart uses its own estimate.
     */
    private fun truePosition(engine: FlutterEngine): Map<String, Long>? {
        return try {
            fun field(of: Any, name: String): Any? =
                of.javaClass.getDeclaredField(name).run { isAccessible = true; get(of) }

            @Suppress("UNCHECKED_CAST")
            val type = Class.forName("com.ryanheise.just_audio.JustAudioPlugin")
                as Class<out FlutterPlugin>
            val plugin = engine.plugins.get(type) ?: return null
            val players = field(field(plugin, "methodCallHandler")!!, "players") as Map<*, *>
            val player = field(players.values.first()!!, "player") ?: return null
            val now = Class.forName("androidx.media3.common.Player")
                .getMethod("getCurrentPosition").invoke(player) as Long
            mapOf("pos" to now, "at" to System.currentTimeMillis())
        } catch (e: Throwable) {
            null
        }
    }

    /** Asks Android's MediaStore (its index of all media files) for music. */
    private fun querySongs(minDurationMs: Int): List<Map<String, Any?>> {
        val songs = mutableListOf<Map<String, Any?>>()
        val collection = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI

        @Suppress("DEPRECATION")
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.ALBUM_ID,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.DATE_ADDED,
        )
        // Only music, and skip anything shorter than minDurationMs
        // (voice notes, ringtones). This is the "Hide short audio" setting.
                // Folders where phones save call and voice recordings.
        val excludedFolders = listOf(
            "%/Recordings/%", "%/Call Recordings/%", "%/CallRecordings/%",
            "%/call_rec/%", "%/Call/%",
        )
        @Suppress("DEPRECATION")
        val selection = buildString {
            append("${MediaStore.Audio.Media.IS_MUSIC} != 0")
            append(" AND ${MediaStore.Audio.Media.DURATION} >= ?")
            excludedFolders.forEach { append(" AND ${MediaStore.Audio.Media.DATA} NOT LIKE ?") }
            // Android 12+ marks recordings itself.
            if (Build.VERSION.SDK_INT >= 31) append(" AND ${MediaStore.Audio.Media.IS_RECORDING} = 0")
        }
        val args = arrayOf(minDurationMs.toString()) + excludedFolders
        val sort = "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC"

        contentResolver.query(collection, projection, selection, args, sort)?.use { c ->
            val idCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
            val titleCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.TITLE)
            val artistCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ARTIST)
            val albumCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM)
            val albumIdCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.ALBUM_ID)
            val durCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DURATION)
            @Suppress("DEPRECATION")
            val dataCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DATA)
            val dateCol = c.getColumnIndexOrThrow(MediaStore.Audio.Media.DATE_ADDED)

            while (c.moveToNext()) {
                val id = c.getLong(idCol)
                songs.add(
                    mapOf(
                        "id" to id,
                        "title" to c.getString(titleCol),
                        "artist" to c.getString(artistCol),
                        "album" to c.getString(albumCol),
                        "albumId" to c.getLong(albumIdCol),
                        "durationMs" to c.getLong(durCol),
                        // content:// address that the player can open
                        "uri" to ContentUris.withAppendedId(collection, id).toString(),
                        "path" to c.getString(dataCol),
                        "dateAdded" to c.getLong(dateCol),
                    )
                )
            }
        }
        return songs
    }

    /** The song's cover as JPEG bytes, about size×size, or null if it has none. */
    private fun loadArtwork(id: Long, size: Int): ByteArray? {
        val uri = ContentUris.withAppendedId(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, id)

        // Android 10+: ask the system for a thumbnail (fast, cached by Android).
        val thumb: Bitmap? = if (Build.VERSION.SDK_INT >= 29) {
            try { contentResolver.loadThumbnail(uri, Size(size, size), null) } catch (e: Exception) { null }
        } else null

        // Otherwise (or if that failed): read the picture embedded in the file.
        val bitmap = thumb ?: embeddedPicture(uri, size) ?: return null

        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, 88, out)
        return out.toByteArray()
    }

    private fun embeddedPicture(uri: Uri, size: Int): Bitmap? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(this, uri)
            val data = retriever.embeddedPicture ?: return null
            // Measure first, then decode at a reduced size, so we don't load
            // a 3000×3000 cover into memory just to show it at 256 px.
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= size && bounds.outHeight / (sample * 2) >= size) {
                sample *= 2
            }
            BitmapFactory.decodeByteArray(data, 0, data.size,
                BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (e: Exception) {
            null
        } finally {
            retriever.release()
        }
    }
}
