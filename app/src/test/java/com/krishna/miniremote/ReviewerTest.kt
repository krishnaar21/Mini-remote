package com.krishna.miniremote

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class ReviewerTest {
    // The same sum done outside the app, so a code made for the store opens this build too.
    @Test fun hashMatchesTheOneMadeOutside() = assertEquals("a425a8e5364ce72ef721fac910658141619b4ce506fa96f279c5cc2b4178d891", Reviewer.hash("test-12 34"))

    @Test fun otherCodesAreRefused() = listOf("", " ", "test-1234", "AAAA-AAAA-AAAA-AAAA-AAAA").forEach { assertFalse(Reviewer.accepts(it)) }
}
