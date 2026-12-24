package com.krishna.miniremote

import java.security.MessageDigest

/**
 * Lets Google's reviewers see the paid features without paying (Play asks for access that works at
 * any time). Only a hash of the code is here, since the source is public; the code is 20 random
 * characters, far too many to guess. If it leaks, make a new code and replace [HASH].
 */
object Reviewer {
    private const val SALT = "mini-remote reviewer 1"
    private const val HASH = "a4463b9894184b03210acb49fd78abdfeca0ea044c03b48822cdd73582bd8fa5"

    fun accepts(code: String) = MessageDigest.isEqual(hash(code).toByteArray(), HASH.toByteArray())

    /** Spaces, dashes and small letters don't matter. */
    internal fun hash(code: String): String {
        val c = code.uppercase(java.util.Locale.ROOT).filter { it in 'A'..'Z' || it in '0'..'9' }
        return MessageDigest.getInstance("SHA-256").digest("$SALT:$c".toByteArray()).joinToString("") { "%02x".format(it) }
    }
}
