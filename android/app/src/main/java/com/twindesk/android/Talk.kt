// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// Talk in Share screen: record here (PageRecording.kt), the words from FluidVoice on the computer
// (shared/voice-words.js), shown before anything is done with them. ready: the computer said it can.
package com.twindesk.android

import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject

// One recording and its words. send(q, sound) → whether it went. Main thread only.
class Talk(private val record: PageRecording, private val send: (Int, ByteArray) -> Boolean, private val changed: () -> Unit = {}) {
    var ready by mutableStateOf(false); private set
    var recording by mutableStateOf(false); private set // from the tap, the microphone's question included
    var waiting by mutableStateOf(false); private set
    var words by mutableStateOf(""); private set
    var note by mutableStateOf(""); private set // why there are no words: denied, failed, none, no link, busy, not allowed, bad, no voice
    private var q = 0

    fun heard(yes: Boolean) { if (ready != yes) { ready = yes; changed() } }

    // The first tap records, the next one stops and sends.
    fun tap(permission: ((Boolean) -> Unit) -> Unit) {
        if (recording) return record.stop()
        if (waiting) return
        words = ""; note = ""; recording = true
        changed()
        record.start(permission) { why, sound ->
            recording = false
            if (why.isNotEmpty()) note = why
            else if (sound == null) note = "none"
            else {
                waiting = true
                if (!send(++q, sound)) { waiting = false; note = "no link" }
            }
            changed()
        }
    }

    fun answer(n: Int, text: String, error: String) {
        if (!waiting || n != q) return
        waiting = false
        if (error.isNotEmpty()) note = error else if (text.isBlank()) note = "none" else words = text.trim()
        changed()
    }

    fun timedOut() {
        if (!waiting) return
        waiting = false; q++; note = "no voice"
        changed()
    }

    // The words, once.
    fun take(): String? {
        val w = words.ifEmpty { return null }
        words = ""
        changed()
        return w
    }

    fun cancel() {
        record.cancel() // nothing is handed over
        q++; waiting = false; words = ""; note = ""
        changed()
    }

    fun gone() { cancel(); heard(false) }
}

// Its messages to and from the computer. A computer that can't never answers voice.ask.
class Voice(core: Core) : Feature(core) {
    val talk = Talk(PageRecording(PageMic(core.ctx, "talk-recording.m4a")), { q, sound ->
        core.send(msg("voice.hear", "q" to q, "audio" to Base64.encodeToString(sound, Base64.NO_WRAP)))
    }) { core.changed() }

    fun ask() { if (core.host?.os == "mac") core.send(msg("voice.ask")) }

    override fun onMessage(t: String, m: JSONObject): Boolean {
        when (t) {
            "voice.state" -> talk.heard(m.optBoolean("ready"))
            "voice.words" -> talk.answer(m.optInt("q"), m.optString("text"), m.optString("e"))
            else -> return false
        }
        return true
    }

    override fun onClosed() = talk.gone()
}
