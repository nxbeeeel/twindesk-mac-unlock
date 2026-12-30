// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// Talk in Share screen: record here (PageRecording.kt), the words from FluidVoice on the computer
// (shared/voice-words.js), shown before anything is done with them. ready: the computer said it can.
// soFar: the words while still speaking, to read only; words: the final ones, to type or hand on.
package com.twindesk.android

import android.util.Base64
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject

// One recording and its words. send(q, sound, live) → whether it went. Main thread only.
class Talk(private val record: PageRecording, private val send: (Int, ByteArray, Boolean) -> Boolean, private val changed: () -> Unit = {}) {
    var ready by mutableStateOf(false); private set
    var recording by mutableStateOf(false); private set // from the tap, the microphone's question included
    var waiting by mutableStateOf(false); private set
    var words by mutableStateOf(""); private set
    var soFar by mutableStateOf(""); private set
    var note by mutableStateOf(""); private set // why there are no words: denied, failed, none, no link, busy, not allowed, bad, no voice
    private var q = 0
    private var liveQ = 0 // the live one still out, or 0
    private var liveAge = 0 // ticks it has been out

    fun heard(yes: Boolean) { if (ready != yes) { ready = yes; changed() } }

    // The first tap records, the next one stops and sends.
    fun tap(permission: ((Boolean) -> Unit) -> Unit) {
        if (recording) return record.stop()
        if (waiting) return
        words = ""; soFar = ""; liveQ = 0; note = ""; recording = true
        changed()
        record.start(permission) { why, sound ->
            recording = false
            liveQ = 0
            if (why.isNotEmpty()) note = why
            else if (sound == null) note = "none"
            else {
                waiting = true
                if (!send(++q, sound, false)) { waiting = false; note = "no link" }
            }
            if (!waiting) soFar = ""
            changed()
        }
    }

    // About every two seconds while recording: what is there so far goes to be read, one at a time.
    fun tick() {
        if (!recording) return
        if (liveQ != 0 && ++liveAge < 5) return // an answer that never comes is given up on
        val sound = record.soFar() ?: return
        liveQ = ++q; liveAge = 0
        if (!send(liveQ, sound, true)) liveQ = 0
    }

    fun answer(n: Int, text: String, error: String) {
        if (n != 0 && n == liveQ) {
            liveQ = 0
            if ((recording || waiting) && error.isEmpty() && text.isNotBlank()) { soFar = text.trim(); changed() }
            return
        }
        if (!waiting || n != q) return
        waiting = false; soFar = ""; liveQ = 0
        if (error.isNotEmpty()) note = error else if (text.isBlank()) note = "none" else words = text.trim()
        changed()
    }

    fun timedOut() {
        if (!waiting) return
        waiting = false; q++; liveQ = 0; soFar = ""; note = "no voice"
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
        q++; liveQ = 0; waiting = false; words = ""; soFar = ""; note = ""
        changed()
    }

    fun gone() { cancel(); heard(false) }
}

// Its messages to and from the computer. A computer that can't never answers voice.ask.
class Voice(core: Core) : Feature(core) {
    private val mic = PageMic(core.ctx, "talk-recording")
    val talk = Talk(PageRecording(mic), { q, sound, live ->
        core.send(msg("voice.hear", "q" to q, "audio" to Base64.encodeToString(sound, Base64.NO_WRAP), "live" to live))
    }) { core.changed() }

    fun ask() { if (core.host?.os == "mac") core.send(msg("voice.ask")) }

    override fun onMessage(t: String, m: JSONObject): Boolean {
        when (t) {
            "voice.state" -> { mic.growing = m.optBoolean("live"); talk.heard(m.optBoolean("ready")) }
            "voice.words" -> talk.answer(m.optInt("q"), m.optString("text"), m.optString("e"))
            else -> return false
        }
        return true
    }

    override fun onClosed() = talk.gone()
}
