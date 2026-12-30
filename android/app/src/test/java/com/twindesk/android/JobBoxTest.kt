package com.twindesk.android

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class JobBoxTest {
    @Test fun theWordsStayText() {
        val s = jobBox("say \"hi\"'); alert(1)//\nthen </script>")
        assertFalse(s.contains("\n")) // the quoted words can't break out of their string
        assertTrue(s.contains("say \\\"hi\\\""))
        assertTrue(s.contains("getElementById('task')"))
        assertTrue(s.contains("dispatchEvent(new Event('doit'))")) // the page is told these came from "Do it"
        assertFalse(s.contains("click")) // whether it starts is the page's and the computer's to decide
        assertFalse(s.contains("submit"))
    }
}
