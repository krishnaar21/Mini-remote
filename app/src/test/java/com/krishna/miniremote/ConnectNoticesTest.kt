package com.krishna.miniremote

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ConnectNoticesTest {
    private val n = ConnectNotices()
    private fun fail(at: Long, tv: String = "a", msg: String = "off", byUser: Boolean = false, needsUser: Boolean = false) =
        n.shouldShow(tv, msg, byUser, needsUser, at)

    @Test fun automaticChecksStayQuiet() { repeat(5) { assertFalse(fail(it * 100_000L)) } }

    @Test fun askingAlwaysAnswers() { repeat(3) { assertTrue(fail(it.toLong(), byUser = true)) } }

    @Test fun keyPressesTellOnceAMinute() {
        n.keyPressed(); assertTrue(fail(0))
        n.keyPressed(); assertFalse(fail(5_000))
        n.keyPressed(); assertTrue(fail(60_000))
    }

    @Test fun aKeyPressCountsForOneFailureOnly() {
        n.keyPressed(); assertTrue(fail(0))
        assertFalse(fail(120_000))
    }

    @Test fun anotherTvOrANewOutageIsNews() {
        n.keyPressed(); assertTrue(fail(0))
        n.keyPressed(); assertTrue(fail(1_000, tv = "b"))
        n.connected()
        n.keyPressed(); assertTrue(fail(2_000, tv = "b"))
    }

    @Test fun somethingToFixShowsOnceUntilConnected() {
        assertTrue(fail(0, msg = "pair", needsUser = true))
        assertFalse(fail(200_000, msg = "pair", needsUser = true))
        n.connected()
        assertTrue(fail(300_000, msg = "pair", needsUser = true))
    }
}
