package com.krishna.miniremote

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager

/**
 * The launcher icon is always Pebble. Earlier builds let you pick one of six; that choice is gone,
 * but the old launcher entries stay in the manifest (disabled, drawn with Pebble) so a phone that
 * still has one switched on never loses its home-screen icon before the app first opens.
 */
object AppIcon {
    private const val PEBBLE = "pebble"
    private val old = listOf("dial", "paper", "midnight", "red", "mono")

    /** Run at start: Pebble on, every older entry off. */
    fun reconcile(ctx: Context) = runCatching {
        val pm = ctx.packageManager
        if (pm.getComponentEnabledSetting(component(ctx, PEBBLE)) == PackageManager.COMPONENT_ENABLED_STATE_DISABLED)
            pm.setComponentEnabledSetting(component(ctx, PEBBLE), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
        old.forEach { k ->
            if (pm.getComponentEnabledSetting(component(ctx, k)) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED)
                pm.setComponentEnabledSetting(component(ctx, k), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
        }
    }

    /** Written into backups so older builds reading the file still find a value. */
    fun current(@Suppress("UNUSED_PARAMETER") ctx: Context): String = PEBBLE

    private fun component(ctx: Context, key: String) = ComponentName(ctx, "${ctx.packageName}.Icon${key.replaceFirstChar { it.uppercase() }}")
}
