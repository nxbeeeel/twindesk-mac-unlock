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
        assertFalse(s.contains("click")) // Start stays the person's
        assertFalse(s.contains("submit"))
    }
}
