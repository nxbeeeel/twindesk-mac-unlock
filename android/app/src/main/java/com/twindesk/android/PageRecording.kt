// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// The sound a plugin's page asks for (phone.uses "record"): one at a time, handed to the page once, never kept here.
package com.twindesk.android

import android.content.Context
import android.media.MediaRecorder
import android.os.Build
import java.io.File

class PageRecording(private val mic: Mic, private val changed: (Boolean) -> Unit = {}) {
    interface Mic {
        fun start(limit: () -> Unit): Boolean // limit: the longest it may be was reached
        fun stop(): ByteArray? // what was said, or null; either way the file is gone
        fun soFar(): ByteArray? = null // while running, only for a format that can be read as it grows
    }

    private var waiting: ((String, ByteArray?) -> Unit)? = null
    private var running = false

    // permission: asks if it must, then says whether the microphone may be used. done gets ("", sound) or (why not, null).
    fun start(permission: ((Boolean) -> Unit) -> Unit, done: (String, ByteArray?) -> Unit) {
        if (waiting != null) return done("busy", null)
        waiting = done
        permission { yes ->
            if (waiting === done) { // not stopped while it was asked
                when {
                    !yes -> end("denied", null)
                    !mic.start { if (waiting === done) stop() } -> end("failed", null)
                    else -> { running = true; changed(true) }
                }
            }
        }
    }

    fun soFar(): ByteArray? = if (running) mic.soFar() else null
    fun stop() = finish(true)
    fun cancel() = finish(false) // the page went: nothing is handed over

    private fun finish(keep: Boolean) {
        if (waiting == null) return
        val sound = if (running) mic.stop() else null
        end("", sound.takeIf { keep })
    }

    private fun end(why: String, sound: ByteArray?) {
        val done = waiting ?: return
        waiting = null
        if (running) { running = false; changed(false) }
        done(why, sound)
    }
}

// The phone's microphone, to AAC small enough for one message to the computer: mono, 16 kHz, 45 seconds at most.
// m4a, or ADTS when growing is set (Talk, for a computer that takes it): that one can be read while it records.
class PageMic(private val ctx: Context, private val name: String = PAGE) : PageRecording.Mic {
    companion object {
        private const val SECONDS = 45
        private const val MOST = 170_000 // bytes: base64 of it still fits a plugin message (256 KB)
        private const val PAGE = "page-recording.m4a"
        fun file(ctx: Context, name: String = PAGE) = File(ctx.cacheDir, name)
    }

    private var recorder: MediaRecorder? = null
    private var full = false
    var growing = false // for the next recording
    private var adts = false // the one running

    override fun start(limit: () -> Unit): Boolean {
        file(ctx, name).delete()
        full = false
        adts = growing
        @Suppress("DEPRECATION")
        val r = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(ctx) else MediaRecorder()
        return runCatching {
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(if (adts) MediaRecorder.OutputFormat.AAC_ADTS else MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioChannels(1)
            r.setAudioSamplingRate(16_000)
            r.setAudioEncodingBitRate(24_000)
            r.setMaxDuration(SECONDS * 1000)
            r.setMaxFileSize(MOST.toLong())
            r.setOutputFile(file(ctx, name).path)
            r.setOnInfoListener { _, what, _ ->
                if (what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_DURATION_REACHED || what == MediaRecorder.MEDIA_RECORDER_INFO_MAX_FILESIZE_REACHED) { full = true; limit() }
            }
            r.prepare()
            r.start()
            recorder = r
        }.onFailure { r.release(); file(ctx, name).delete() }.isSuccess
    }

    private fun read() = runCatching { file(ctx, name).readBytes() }.getOrNull()?.takeIf { it.size in 1..MOST + 10_000 }

    override fun soFar(): ByteArray? = if (adts && recorder != null) read() else null

    override fun stop(): ByteArray? {
        val r = recorder ?: return null
        recorder = null
        // At the limit it has stopped by itself, and saying so again throws: the file is whole all the same.
        val whole = runCatching { r.stop() }.isSuccess || full
        r.release()
        val sound = if (whole) read() else null
        file(ctx, name).delete()
        return sound
    }
}
