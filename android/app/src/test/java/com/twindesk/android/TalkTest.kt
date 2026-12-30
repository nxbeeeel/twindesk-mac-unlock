package com.twindesk.android

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class TalkTest {
    private class Mic(var sound: ByteArray? = byteArrayOf(1, 2), val works: Boolean = true) : PageRecording.Mic {
        var running = false
        var limit: () -> Unit = {}
        override fun start(limit: () -> Unit): Boolean { this.limit = limit; running = works; return works }
        override fun stop(): ByteArray? { running = false; return sound }
    }

    private val sent = mutableListOf<Pair<Int, ByteArray>>()
    private var linked = true
    private fun talk(mic: Mic = Mic()) = Talk(PageRecording(mic), { q, sound -> sent.add(q to sound); linked })
    private val yes: ((Boolean) -> Unit) -> Unit = { it(true) }

    // The Share screen card is redrawn only for what Compose saw it read: plain fields left Stop on screen.
    @Test fun theScreenSeesWhatItShows() {
        val t = talk()
        val read = mutableSetOf<Any>()
        val snapshot = androidx.compose.runtime.snapshots.Snapshot.takeSnapshot { read.add(it) }
        try {
            snapshot.enter {
                for (field in listOf<() -> Any>({ t.ready }, { t.recording }, { t.waiting }, { t.words }, { t.note })) {
                    val before = read.size
                    field()
                    assertEquals(before + 1, read.size)
                }
            }
        } finally { snapshot.dispose() }
    }

    @Test fun speakThenTheWordsWaitForAChoice() {
        val mic = Mic(); val t = talk(mic)
        t.heard(true)
        t.tap(yes)
        assertTrue(t.recording)
        assertTrue(mic.running)
        t.tap(yes) // Stop
        assertFalse(t.recording)
        assertTrue(t.waiting)
        assertArrayEquals(byteArrayOf(1, 2), sent.single().second)
        t.answer(sent[0].first, "open Safari", "")
        assertFalse(t.waiting)
        assertEquals("open Safari", t.words)
        assertEquals("open Safari", t.take())
        assertEquals("", t.words)
        assertNull(t.take()) // once
    }

    @Test fun theLongestRecordingSendsItself() {
        val mic = Mic(); val t = talk(mic)
        t.tap(yes)
        mic.limit()
        assertTrue(t.waiting)
        assertEquals(1, sent.size)
    }

    @Test fun cancelDropsEverything() {
        val mic = Mic(); val t = talk(mic)
        t.tap(yes)
        t.cancel()
        assertFalse(mic.running)
        assertFalse(t.recording)
        assertEquals(0, sent.size)
        assertEquals("", t.note)
        t.tap(yes); t.tap(yes)
        val q = sent.last().first
        t.cancel()
        t.answer(q, "late words", "")
        assertEquals("", t.words)
    }

    @Test fun onlyTheAnswerToTheLastRecordingCounts() {
        val t = talk()
        t.tap(yes); t.tap(yes)
        t.answer(sent.last().first + 7, "someone else's", "")
        assertTrue(t.waiting)
        assertEquals("", t.words)
    }

    @Test fun whatWentWrongIsSaid() {
        val t = talk()
        t.tap { it(false) }
        assertEquals("denied", t.note)
        assertFalse(t.recording)
        talk(Mic(works = false)).let { it.tap(yes); assertEquals("failed", it.note) }
        t.tap(yes)
        assertEquals("", t.note) // a new try starts clean
        t.tap(yes)
        t.answer(sent.last().first, "", "busy")
        assertEquals("busy", t.note)
        t.tap(yes); t.tap(yes)
        t.answer(sent.last().first, "  ", "")
        assertEquals("none", t.note)
        talk(Mic(sound = null)).let { it.tap(yes); it.tap(yes); assertEquals("none", it.note) }
        linked = false
        talk().let { it.tap(yes); it.tap(yes); assertEquals("no link", it.note); assertFalse(it.waiting) }
    }

    @Test fun noAnswerInTimeIsSaid() {
        val t = talk()
        t.tap(yes); t.tap(yes)
        t.timedOut()
        assertFalse(t.waiting)
        assertEquals("no voice", t.note)
        t.answer(sent.last().first, "too late", "")
        assertEquals("", t.words)
    }

    @Test fun aComputerThatGoesTakesTalkWithIt() {
        val mic = Mic(); val t = talk(mic)
        t.heard(true)
        t.tap(yes)
        t.gone()
        assertFalse(t.ready)
        assertFalse(mic.running)
        assertEquals(0, sent.size)
    }

    @Test fun aSecondTapWhileTheMicrophoneIsAskedForStops() {
        var answer: (Boolean) -> Unit = {}
        val mic = Mic(); val t = talk(mic)
        t.tap { answer = it }
        t.tap(yes)
        answer(true)
        assertFalse(mic.running)
        assertFalse(t.recording)
    }
}
