package com.twindesk.android

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PageRecordingTest {
    private class Mic(val works: Boolean = true) : PageRecording.Mic {
        var running = false
        var starts = 0
        var limit: () -> Unit = {}
        override fun start(limit: () -> Unit): Boolean { starts++; this.limit = limit; running = works; return works }
        override fun stop(): ByteArray { running = false; return byteArrayOf(1, 2) }
    }

    private val results = mutableListOf<Pair<String, ByteArray?>>()
    private val heard: (String, ByteArray?) -> Unit = { e, b -> results.add(e to b) }

    @Test fun stopGivesTheSoundOnce() {
        val mic = Mic(); val r = PageRecording(mic)
        r.start({ it(true) }, heard)
        assertTrue(mic.running)
        r.stop(); r.stop(); r.cancel()
        assertFalse(mic.running)
        assertEquals(1, results.size)
        assertArrayEquals(byteArrayOf(1, 2), results[0].second)
    }

    @Test fun cancelKeepsNothing() {
        val mic = Mic(); val r = PageRecording(mic)
        r.start({ it(true) }, heard)
        r.cancel()
        assertFalse(mic.running)
        assertNull(results.single().second)
    }

    @Test fun stoppedWhileThePermissionIsAskedNeverStarts() {
        val mic = Mic(); val r = PageRecording(mic)
        var answer: (Boolean) -> Unit = {}
        r.start({ answer = it }, heard)
        r.stop()
        answer(true)
        assertEquals(0, mic.starts)
        assertEquals(1, results.size)
    }

    @Test fun refusedPermissionSaysSo() {
        val mic = Mic(); val r = PageRecording(mic)
        r.start({ it(false) }, heard)
        assertEquals("denied", results.single().first)
        assertEquals(0, mic.starts)
    }

    @Test fun theLimitEndsItWithTheSound() {
        val mic = Mic(); val r = PageRecording(mic)
        r.start({ it(true) }, heard)
        mic.limit()
        assertFalse(mic.running)
        assertArrayEquals(byteArrayOf(1, 2), results.single().second)
    }

    @Test fun oneAtATime() {
        val mic = Mic(); val r = PageRecording(mic)
        r.start({ it(true) }, heard)
        r.start({ it(true) }, heard)
        assertEquals("busy", results.single().first)
        assertEquals(1, mic.starts)
    }

    @Test fun noMicrophone() {
        val r = PageRecording(Mic(works = false))
        r.start({ it(true) }, heard)
        assertEquals("failed", results.single().first)
    }
}
