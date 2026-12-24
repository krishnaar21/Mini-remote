package com.krishna.miniremote

import com.krishna.miniremote.ui.Policy
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** The real PRIVACY.md must read as plain text in the app, with no Markdown left showing. */
class PolicyTest {
    private val md = File("../PRIVACY.md").readText()
    private val blocks = Policy.parse(md)
    private fun text(b: Policy.Block) = b.parts.joinToString("") { it.first }

    @Test fun nothingIsLost() = assertEquals(md.lines().count { it.isNotBlank() } - 1, blocks.size)

    @Test fun noMarksLeft() = blocks.forEach { b ->
        assertTrue(text(b), listOf("**", "`", "](", "#", "|").none { it in text(b) } && !text(b).startsWith("_"))
    }

    @Test fun shapes() {
        assertEquals(Policy.Kind.NOTE, blocks.first().kind)
        assertEquals(md.lines().count { it.startsWith("## ") }, blocks.count { it.kind == Policy.Kind.HEAD })
        assertEquals(listOf("Microphone:" to true, " voice search, only while listening." to false),
            blocks.first { text(it).startsWith("Microphone:") }.parts)
    }
}
