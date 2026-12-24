package com.krishna.miniremote

import org.junit.Assert.assertEquals
import org.junit.Test

class TrialTest {
    private val t0 = 1_800_000_000_000L

    @Test fun fullLengthAtTheStart() = assertEquals(Trial.LENGTH, Trial.left(t0, t0, t0))

    @Test fun runsOutAfterThreeDays() {
        assertEquals(1L, Trial.left(t0, t0 + Trial.LENGTH - 1, t0))
        assertEquals(0L, Trial.left(t0, t0 + Trial.LENGTH, t0))
        assertEquals(0L, Trial.left(t0, t0 + 400 * Trial.DAY, t0))
    }

    @Test fun settingTheClockBackAddsNothing() {
        // Two days in, then the clock goes back a week: still one day left.
        assertEquals(Trial.DAY, Trial.left(t0, t0 - 7 * Trial.DAY, t0 + 2 * Trial.DAY))
        // Ended, then the clock goes back: still ended.
        assertEquals(0L, Trial.left(t0, t0, t0 + Trial.LENGTH))
    }

    @Test fun neverMoreThanTheTrial() = assertEquals(Trial.LENGTH, Trial.left(t0, 0L, 0L))

    @Test fun labels() {
        assertEquals("3 days left", Trial.label(Trial.LENGTH))
        assertEquals("3 days left", Trial.label(2 * Trial.DAY + 1))
        assertEquals("2 days left", Trial.label(2 * Trial.DAY))
        assertEquals("1 day left", Trial.label(Trial.DAY))
        assertEquals("23 hours left", Trial.label(23 * Trial.HOUR))
        assertEquals("2 hours left", Trial.label(Trial.HOUR + 1))
        assertEquals("Ends within the hour", Trial.label(Trial.HOUR))
        assertEquals("Ended", Trial.label(0))
    }
}
