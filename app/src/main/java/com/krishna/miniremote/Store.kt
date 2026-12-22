package com.krishna.miniremote

import android.content.Context

/** App-private storage (backup disabled in the manifest). Tokens only ever live here. */
class Store(ctx: Context) {
    private val p = ctx.getSharedPreferences("mini_remote", Context.MODE_PRIVATE)

    /** Saved TVs (with their pairing tokens and pins), encrypted with [Vault]. Older plain copies are moved over. */
    fun loadDevices(): List<Device> {
        p.getString("devices_v", null)?.let { sealed -> Vault.open(sealed)?.let { return Device.listFromJson(it) } }
        val legacy = p.getString("devices", null) ?: return emptyList()
        val l = Device.listFromJson(legacy)
        saveDevices(l)
        return l
    }
    fun saveDevices(l: List<Device>) {
        val e = p.edit().remove("devices")
        // The Keystore can fail for a moment on some phones, so try twice.
        val sealed = runCatching { Vault.seal(Device.listToJson(l)) }.recoverCatching { Vault.seal(Device.listToJson(l)) }
        sealed.onSuccess { e.putString("devices_v", it) }
            // No working Keystore: keep the TVs but never write a pairing token unencrypted (the TV asks
            // to allow this phone again). The pin stays: it's a public fingerprint, and dropping it
            // would stop the app noticing an impostor.
            .onFailure { e.remove("devices_v").putString("devices", Device.listToJson(l.map { d -> d.copy(token = null) })) }
        e.apply()
    }

    /** Erase everything this app stored. */
    fun clearAll() = p.edit().clear().commit()
    fun activeId(): String? = p.getString("active", null)
    fun saveActive(id: String?) = p.edit().putString("active", id).apply()

    fun loadSettings(): Settings {
        val d = Settings()
        val hex = p.getString("accent", d.accentHex) ?: d.accentHex
        fun pick(v: Float, opts: List<Pair<Float, String>>, def: Float) = opts.map { it.first }.firstOrNull { it == v } ?: def
        return Settings(
            haptics = p.getBoolean("haptics", d.haptics),
            hapticStrength = pick(p.getFloat("strength", d.hapticStrength), HAPTIC_STRENGTHS, d.hapticStrength),
            sound = p.getBoolean("sound", d.sound),
            soundLevel = pick(p.getFloat("soundLevel", d.soundLevel), SOUND_LEVELS, d.soundLevel),
            // Only colours from the palette; anything else (or an old removed colour) falls back to the default.
            accentHex = ACCENTS.firstOrNull { it.second.equals(hex, true) }?.second ?: d.accentHex,
            scrubStepDp = p.getFloat("step", d.scrubStepDp).coerceIn(24f, 60f),
            gyro = p.getBoolean("gyro", d.gyro),
            keepAwake = p.getBoolean("awake", d.keepAwake),
            autoUpdate = p.getBoolean("autoupdate", d.autoUpdate),
            controlStyle = p.getString("control", d.controlStyle)?.takeIf { it == "dial" || it == "trackpad" || it == "touch" } ?: d.controlStyle,
            profileName = p.getString("profileName", d.profileName) ?: d.profileName,
            profileEmail = p.getString("profileEmail", d.profileEmail) ?: d.profileEmail,
            volumeKeys = p.getBoolean("volumeKeys", d.volumeKeys),
            logos = p.getBoolean("logos", d.logos),
            autoKeyboard = p.getBoolean("autoKeyboard", d.autoKeyboard),
            notifRemote = p.getBoolean("notifRemote", d.notifRemote),
            theme = p.getString("theme", d.theme)?.takeIf { it in setOf("auto", "dark", "light", "navy") } ?: d.theme,
            autoClose = p.getBoolean("autoClose", d.autoClose),
            onboarded = p.getBoolean("onboarded", d.onboarded),
            // "toured2": the tour grew (search, voice, More, Settings), so everyone sees it once more.
            toured = p.getBoolean("toured2", d.toured),
            depth = p.getBoolean("depth", d.depth),
            layout = p.getString("layout", d.layout)?.takeIf { it in setOf("cards", "strip") } ?: d.layout,
            appsIn = p.getString("appsIn", d.appsIn)?.takeIf { it == "home" || it == "more" } ?: d.appsIn,
        )
    }

    fun saveSettings(s: Settings) = p.edit()
        .putBoolean("haptics", s.haptics).putFloat("strength", s.hapticStrength)
        .putBoolean("sound", s.sound).putFloat("soundLevel", s.soundLevel)
        .putString("accent", s.accentHex).putFloat("step", s.scrubStepDp)
        .putBoolean("gyro", s.gyro).putBoolean("awake", s.keepAwake)
        .putBoolean("autoupdate", s.autoUpdate)
        .putString("control", s.controlStyle).putString("profileName", s.profileName).putString("profileEmail", s.profileEmail)
        .putBoolean("volumeKeys", s.volumeKeys).putBoolean("logos", s.logos).putString("layout", s.layout).putString("appsIn", s.appsIn)
        .putBoolean("autoKeyboard", s.autoKeyboard).putBoolean("notifRemote", s.notifRemote).putBoolean("autoClose", s.autoClose).putBoolean("onboarded", s.onboarded).putBoolean("toured2", s.toured).putBoolean("depth", s.depth).putString("theme", s.theme).apply()

    fun loadShortcuts(): List<Shortcut> = Shortcut.listFromJson(p.getString("shortcuts", null))
    fun saveShortcuts(l: List<Shortcut>) = p.edit().putString("shortcuts", Shortcut.listToJson(l)).apply()

    /** Whether the one-time local network explainer has been shown. */
    fun localSeen(): Boolean = p.getBoolean("localSeen", false)
    fun setLocalSeen() = p.edit().putBoolean("localSeen", true).apply()
}
