package com.krishna.miniremote

/** New versions of the app: through Google Play in the release build, none in the GitHub one (see makeUpdates). */
interface AppUpdates {
    /** Looks for a newer version and offers it. Call each time the app comes to the front. */
    fun check()
    /** Restarts into the downloaded version. */
    fun install()
    fun close()
}
