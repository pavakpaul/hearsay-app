package io.github.pavakpaul.hearsay

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/** Joins the parts of the speech into one audio file in the Downloads folder, and finds these files again. */
class AudioSaver(private val context: Context) : MethodChannel.MethodCallHandler {
    /** Each save has its own, so that a new one can't revive one that was cancelled. */
    private var cancelled = AtomicBoolean()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Before Android 10, this would need access to all files.
            "canSave" -> result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
            "cancel" -> {
                cancelled.set(true)
                result.success(null)
            }
            "save" -> {
                val cancelled = AtomicBoolean().also { this.cancelled = it }
                val parts = call.argument<List<String>>("parts")!!
                val name = call.argument<String>("name")!!
                answer(result) { save(parts, name, cancelled) }
            }
            "list" -> answer(result) { list() }
            "rename" -> {
                val file = Uri.parse(call.argument<String>("uri")!!)
                val name = call.argument<String>("name")!!
                answer(result) { rename(file, name) }
            }
            "delete" -> {
                val file = Uri.parse(call.argument<String>("uri")!!)
                answer(result) {
                    context.contentResolver.delete(file, null, null)
                    null
                }
            }
            else -> result.notImplemented()
        }
    }

    /** Does the work on its own thread. */
    private fun answer(result: MethodChannel.Result, work: () -> Any?) {
        thread(name = "Audio files") {
            val answer = runCatching(work)
            Handler(Looper.getMainLooper()).post {
                answer.fold(
                    { result.success(it) },
                    { result.error("files", it.message ?: it.javaClass.simpleName, null) },
                )
            }
        }
    }

    /** The files that this app has saved, the newest first. Without a permission, Android only shows an app its own. */
    private fun list(): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return emptyList()
        val all = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
        val columns = arrayOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.DATE_ADDED,
            MediaStore.MediaColumns.DURATION,
        )
        val own = "${MediaStore.MediaColumns.OWNER_PACKAGE_NAME} = ? AND ${MediaStore.MediaColumns.IS_PENDING} = 0"
        val order = "${MediaStore.MediaColumns.DATE_ADDED} DESC, ${MediaStore.MediaColumns._ID} DESC"
        return context.contentResolver.query(all, columns, own, arrayOf(context.packageName), order)?.use {
            buildList {
                while (it.moveToNext()) {
                    val id = it.getLong(0)
                    add(
                        mapOf(
                            "id" to id,
                            "uri" to ContentUris.withAppendedId(all, id).toString(),
                            "name" to (it.getString(1) ?: ""),
                            "saved" to it.getLong(2),
                            "length" to it.getLong(3), // 0 if it isn't known
                        ),
                    )
                }
            }
        } ?: emptyList()
    }

    /** Returns the new name. Android adds a number if another file has it. */
    private fun rename(file: Uri, name: String): String {
        val files = context.contentResolver
        val values = ContentValues().apply { put(MediaStore.MediaColumns.DISPLAY_NAME, "$name.m4a") }
        if (files.update(file, values, null, null) == 0) throw IOException("The file is gone")
        return files.query(file, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: "$name.m4a"
    }

    /** Returns the name of the file, or null if it was cancelled. */
    private fun save(parts: List<String>, name: String, cancelled: AtomicBoolean): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) throw IOException("Needs Android 10")
        val files = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, "$name.m4a")
            put(MediaStore.Downloads.MIME_TYPE, "audio/mp4")
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.Downloads.IS_PENDING, 1) // hidden until it is complete
        }
        val file = files.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw IOException("Android gave no file")
        try {
            files.openFileDescriptor(file, "rw")!!.use {
                val muxer = MediaMuxer(it.fileDescriptor, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                encode(parts, muxer, cancelled)
            }
            if (cancelled.get()) {
                files.delete(file, null, null)
                return null
            }
            files.update(file, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            files.delete(file, null, null)
            throw e
        }
        // Android adds a number if there was such a file already.
        return files.query(file, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0) else null
        } ?: "$name.m4a"
    }

    private fun encode(parts: List<String>, muxer: MediaMuxer, cancelled: AtomicBoolean) {
        val rate = Wav(parts.first()).use { it.rate }
        val format = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, rate, 1).apply {
            setInteger(MediaFormat.KEY_BIT_RATE, 64_000)
            setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
        }
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
        val info = MediaCodec.BufferInfo()
        var part = 0
        var wav: Wav? = null
        var samples = 0L
        var sent = false // all of the input
        var track = -1
        try {
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            codec.start()
            while (!cancelled.get()) {
                val input = if (sent) -1 else codec.dequeueInputBuffer(0)
                if (input >= 0) {
                    val buffer = codec.getInputBuffer(input)!!
                    var size = -1
                    while (size < 0 && part < parts.size) {
                        val now = wav ?: Wav(parts[part]).also { wav = it }
                        size = now.read(buffer)
                        if (size < 0) {
                            now.close()
                            wav = null
                            part++
                        }
                    }
                    sent = size < 0
                    codec.queueInputBuffer(
                        input, 0, maxOf(size, 0), samples * 1_000_000 / rate,
                        if (sent) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0,
                    )
                    samples += maxOf(size, 0) / 2
                }
                val output = codec.dequeueOutputBuffer(info, if (input >= 0) 0 else 10_000)
                if (output == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    track = muxer.addTrack(codec.outputFormat)
                    muxer.start()
                } else if (output >= 0) {
                    // The settings of the encoder are in the format already.
                    val settings = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                    if (info.size > 0 && !settings) muxer.writeSampleData(track, codec.getOutputBuffer(output)!!, info)
                    codec.releaseOutputBuffer(output, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            if (track >= 0 && !cancelled.get()) muxer.stop()
        } finally {
            wav?.close()
            codec.release()
            // It throws if it was never stopped, after an error or when cancelled.
            runCatching { muxer.release() }
        }
    }

    /** One part, as sherpa-onnx writes it: 16 bits, mono, after 44 bytes about the sound. */
    private class Wav(path: String) : AutoCloseable {
        private val file = RandomAccessFile(File(path), "r")
        val rate: Int

        init {
            val head = ByteArray(44)
            file.readFully(head)
            rate = ByteBuffer.wrap(head).order(ByteOrder.LITTLE_ENDIAN).getInt(24)
        }

        /** Fills [buffer] with whole samples. Returns their size, or -1 at the end. */
        fun read(buffer: ByteBuffer): Int {
            buffer.clear()
            buffer.limit(buffer.capacity() and 1.inv())
            return file.channel.read(buffer)
        }

        override fun close() = file.close()
    }
}
