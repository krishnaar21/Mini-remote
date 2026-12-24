package com.krishna.miniremote

/** The free trial's clock. Kept apart from the app so it can be tested on its own. */
object Trial {
    const val HOUR = 3_600_000L
    const val DAY = 24 * HOUR
    const val LENGTH = 3 * DAY

    /**
     * Milliseconds left of a trial begun at [start]. [seen] is the latest time the app has ever
     * noticed, so setting the phone's clock back doesn't add days.
     */
    fun left(start: Long, now: Long, seen: Long): Long = (start + LENGTH - maxOf(now, seen, start)).coerceIn(0L, LENGTH)

    /** "3 days left", "1 day left", "5 hours left", "Ends within the hour". */
    fun label(left: Long): String {
        val hours = (left + HOUR - 1) / HOUR
        val days = (left + DAY - 1) / DAY
        return when {
            left <= 0 -> "Ended"
            left <= HOUR -> "Ends within the hour"
            hours < 24 -> "$hours hours left"
            days == 1L -> "1 day left"
            else -> "$days days left"
        }
    }
}
