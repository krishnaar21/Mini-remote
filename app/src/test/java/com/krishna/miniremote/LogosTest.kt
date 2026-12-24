package com.krishna.miniremote

import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LogosTest {
    private val page = "https://www.example.com/in/".toHttpUrl()

    @Test fun touchIconsFirstThenLargeIcons() = assertEquals(
        listOf("https://cdn.example.com/t180.png?a=1&b=2", "https://www.example.com/t.png", "https://www.example.com/in/i192.png"),
        Logos.iconLinks("""
            <link rel="stylesheet" href="/a.css"><link rel="icon" sizes="32x32" href="/i32.png">
            <link rel='icon' sizes='192x192' href='i192.png'/>
            <LINK href=/t.png rel=apple-touch-icon>
            <link rel="apple-touch-icon" sizes="180x180" href="//cdn.example.com/t180.png?a=1&amp;b=2">
        """, page),
    )

    @Test fun neverPlainHttpOrOtherSchemes() = assertEquals(emptyList<String>(), Logos.iconLinks(
        """<link rel="apple-touch-icon" href="http://example.com/t.png"><link rel="apple-touch-icon" href="data:image/png;base64,AA">""", page))

    @Test fun namesOnShortLines() {
        assertEquals(listOf("Prime", "Video"), Logos.nameLines("Prime Video"))
        assertEquals(listOf("Jio", "Hotstar"), Logos.nameLines("JioHotstar"))
        assertEquals(listOf("Sony", "LIV"), Logos.nameLines("SonyLIV"))
        assertEquals(listOf("ZEE5"), Logos.nameLines("ZEE5"))
        assertEquals(listOf("The Roku", "Channel"), Logos.nameLines("The Roku Channel"))
        assertNull(Logos.nameLines("Extraordinarily long"))
        assertNull(Logos.nameLines(" "))
    }
}
