package com.krishna.miniremote

/**
 * Decides when a failed connection is worth a message. The remote already shows "Can't reach …"
 * where the dial is, so a toast is only for someone who is waiting for the TV:
 * - they asked for it (picked the TV, Try again): always;
 * - they pressed a key while it was away: once a minute at most;
 * - the app tried by itself (opened, came back, link dropped): never, unless the user has to do
 *   something about it (pair again, allow it on the TV), and then once until it connects.
 */
class ConnectNotices {
    private var keyWaiting = false
    private var said: String? = null
    private var saidAt = 0L

    /** A key was pressed that couldn't be sent. */
    fun keyPressed() { keyWaiting = true }

    fun connected() { keyWaiting = false; said = null }

    fun shouldShow(tvId: String, msg: String, byUser: Boolean, needsUser: Boolean, now: Long): Boolean {
        val waiting = keyWaiting
        keyWaiting = false
        val what = "$tvId|$msg"
        val repeat = said == what
        val show = byUser || (waiting && (!repeat || now - saidAt >= REPEAT_MS)) || (needsUser && !repeat)
        if (show) { said = what; saidAt = now }
        return show
    }

    companion object { const val REPEAT_MS = 60_000L }
}
