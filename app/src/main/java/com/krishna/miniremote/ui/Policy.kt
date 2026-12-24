package com.krishna.miniremote.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** The privacy policy (PRIVACY.md, put inside the app by the build), read without internet. */
internal object Policy {
    enum class Kind { HEAD, POINT, TEXT, NOTE }
    /** [parts]: the words, and whether they're bold. */
    class Block(val kind: Kind, val parts: List<Pair<String, Boolean>>)

    /** Only what PRIVACY.md uses: headings, "- " points, a whole line in _italics_, **bold** and `code`. */
    fun parse(md: String): List<Block> = md.lines().map { it.trim() }
        .filter { it.isNotEmpty() && !it.startsWith("# ") } // the page has its own title
        .map { l ->
            when {
                l.startsWith("## ") -> Block(Kind.HEAD, words(l.drop(3)))
                l.startsWith("- ") -> Block(Kind.POINT, words(l.drop(2)))
                l.length > 2 && l.startsWith("_") && l.endsWith("_") -> Block(Kind.NOTE, words(l.substring(1, l.length - 1)))
                else -> Block(Kind.TEXT, words(l))
            }
        }

    private fun words(s: String) = s.replace("`", "").split("**").mapIndexed { i, t -> t to (i % 2 == 1) }.filter { it.first.isNotEmpty() }
}

@Composable
internal fun PolicyPage() {
    val ctx = LocalContext.current
    val blocks = remember { Policy.parse(ctx.assets.open("privacy.md").bufferedReader().use { it.readText() }) }
    SelectionContainer {
        Column(Modifier.fillMaxWidth()) {
            blocks.forEach { b ->
                val text = buildAnnotatedString {
                    b.parts.forEach { (t, bold) -> if (bold) withStyle(SpanStyle(color = T.Ink, fontWeight = FontWeight.SemiBold)) { append(t) } else append(t) }
                }
                when (b.kind) {
                    Policy.Kind.HEAD -> Text(text, color = T.Ink, fontSize = 17.sp, lineHeight = 23.sp, fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.padding(top = 18.dp, bottom = 8.dp).semantics { heading() })
                    Policy.Kind.NOTE -> Text(text, color = Muted, fontSize = 13.sp, modifier = Modifier.padding(bottom = 14.dp))
                    Policy.Kind.TEXT -> Text(text, color = LeadInk, fontSize = 14.5.sp, lineHeight = 22.sp, modifier = Modifier.padding(bottom = 10.dp))
                    Policy.Kind.POINT -> Row(Modifier.padding(bottom = 8.dp)) {
                        Text("•", color = Muted, fontSize = 14.5.sp, lineHeight = 22.sp, modifier = Modifier.padding(end = 10.dp))
                        Text(text, color = LeadInk, fontSize = 14.5.sp, lineHeight = 22.sp, modifier = Modifier.weight(1f))
                    }
                }
            }
        }
    }
}
