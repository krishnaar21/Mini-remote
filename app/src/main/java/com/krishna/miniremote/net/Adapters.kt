package com.krishna.miniremote.net

import android.util.Base64
import com.krishna.miniremote.Brand
import com.krishna.miniremote.Device
import com.krishna.miniremote.RemoteKey
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger

/** An error whose message is written for the user and can be shown as is. */
open class UserFacing(msg: String) : Exception(msg)

class Unsupported(msg: String) : UserFacing(msg)

/** The TV's own settings turn phone remotes away: reconnecting won't help, so the message says what to change. */
class Blocked(msg: String) : UserFacing(msg)

/** The TV says the app it was asked to open isn't installed (LG error -101). */
class NotInstalled : UserFacing("That app isn't installed on this TV")

/** The TV refused to open an app for a reason other than it missing. [detail] is the TV's own wording. */
class LaunchFailed(val detail: String) : UserFacing("The TV couldn't open that app")

/** The TV answered a request with an error. [code] and [detail] are the TV's own, for picking a message. */
class TvError(msg: String, val code: Int?, val detail: String) : UserFacing(msg)

/** The TV turned this phone away: pairing again fixes it (the toast offers Re-pair). */
class NeedsRepair(msg: String) : UserFacing(msg)

/** What the TV is showing: an app or input by name, and whether it's live TV / an input. */
/** What's on the TV: app or input name, whether it's live TV, and (Roku) playback position. */
data class NowOn(val name: String, val live: Boolean, val positionMs: Long? = null, val durationMs: Long? = null)

/** An app installed on the TV, as the TV lists it. [icon] is a URL on the TV, if it has one. */
/** The TV's own volume: [level] of [max], and whether it's muted. */
data class TvVolume(val level: Int, val max: Int, val muted: Boolean)

/** A TV input (HDMI 1, antenna…) the app can switch to. */
data class TvInput(val id: String, val name: String)

data class TvApp(val id: String, val name: String, val icon: String? = null, val version: String? = null)

interface RemoteAdapter {
    /** Called when the TV reports its volume by itself (Android TV, LG). */
    var onVolume: ((TvVolume) -> Unit)?
        get() = null
        set(_) {}

    /** Called when an open connection breaks by itself (not after [close]). */
    var onDropped: (() -> Unit)?
        get() = null
        set(_) {}

    /** Whether this TV has [key] at all (keys it lacks are shown disabled). */
    fun supports(key: RemoteKey): Boolean = true

    /** True when [setText] can put the whole text in the TV's focused box (Android TV's keyboard link). */
    val replacesText: Boolean get() = false

    /** Makes the TV's focused text box read [text]. */
    suspend fun setText(text: String) { throw Unsupported("Typing isn't supported on this TV yet") }

    /** The TV's network (MAC) address, for waking it later; null when it can't tell. */
    suspend fun macAddress(): String? = null

    /** The TV's inputs (HDMI and so on), by name. Empty when it can't list them. */
    suspend fun listInputs(): List<TvInput> = emptyList()

    /** Switches to an input from [listInputs]. */
    suspend fun switchInput(id: String) { throw Unsupported("Pick the input on the TV") }

    /** Called when the TV focuses a text box and wants a keyboard (Android TV). */
    var onKeyboard: (() -> Unit)?
        get() = null
        set(_) {}

    /**
     * Turns the TV on while it's in standby but still connected (Roku, Android TV, Samsung, LG with
     * only its screen off). False when it has to be woken with Wake-on-LAN instead.
     */
    suspend fun powerOn(): Boolean = false

    /**
     * Whether the TV is on (picture showing): true or false when it says so, null when it can't tell.
     * Many TVs stay on the network in standby, so being connected doesn't mean they're on.
     */
    suspend fun isOn(): Boolean? = null

    /** Called when the TV says by itself that it turned on (true) or off (false) (LG, Android TV). */
    var onPower: ((Boolean) -> Unit)?
        get() = null
        set(_) {}

    /** Asks the TV for its volume; null when this TV can't tell. */
    suspend fun readVolume(): TvVolume? = null

    suspend fun connect()
    suspend fun send(key: RemoteKey)
    suspend fun typeText(text: String) { throw Unsupported("Typing isn't supported on this TV yet") }
    suspend fun backspace() { throw Unsupported("Typing isn't supported on this TV yet") }
    /**
     * Runs the search typed in the TV's box (Enter). There's no default: pressing OK instead
     * opened whatever was selected when no box had the text (the first video in YouTube).
     */
    suspend fun submit() { throw Unsupported("Typing isn't supported on this TV yet") }
    /** Empties the TV's text box, including what was there before we typed. */
    suspend fun clearBox(known: Int) { repeat(known) { backspace() } }

    /** Apps installed on the TV. */
    suspend fun listApps(): List<TvApp> { throw Unsupported("This TV can't list its apps") }

    /** What's on screen now, for Watch / Navigate. Brands that can't tell throw [Unsupported]. */
    suspend fun nowOn(): NowOn { throw Unsupported("This TV can't say what's on screen") }

    /** Opens the app's page in the TV's own app store, where it can be installed or removed. */
    suspend fun openStore(id: String) { throw Unsupported("Install and remove apps from the TV's app store") }

    /** Opens an app by this TV's own id for it. */
    suspend fun launchApp(id: String) { throw Unsupported("Opening apps isn't supported on this TV yet") }

    /** Tunes live TV: types the number's digits; the TV switches after a moment. */
    suspend fun tuneChannel(number: String) {
        val keys = number.mapNotNull { RemoteKey.forDigit(it) }
        if (keys.isEmpty()) throw UserFacing("That isn't a channel number")
        for (k in keys) { send(k); delay(180) }
    }

    /** Opens the TV's own search screen (where the TV has a key for it). */
    suspend fun openSearch() { send(RemoteKey.VOICE) }

    /** Opens the TV's search and types [query] into it. */
    suspend fun search(query: String) {
        send(RemoteKey.VOICE)
        delay(1500)
        typeText(query)
    }

    fun close()
}

/** Every key a brand doesn't have says so in words. */
internal fun missing(key: RemoteKey, brand: String): Nothing = throw Unsupported("${key.word} isn't available on $brand")

/** Undoes the five XML entities (Roku app names). */
private fun xmlText(s: String) = s.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"")
    .replace("&apos;", "'").replace("&#39;", "'").replace("&amp;", "&").trim()

/**
 * [onToken] saves a pairing token; [onPin] saves the TV's certificate fingerprint the first
 * time a secure connection succeeds (see [TlsPin]); [askCode] asks the user for a pairing code.
 */
fun adapterFor(
    d: Device,
    onToken: (String) -> Unit,
    onPin: (String) -> Unit,
    askCode: suspend (error: String?) -> String?,
): RemoteAdapter {
    require(HostValidator.isPrivateIPv4(d.host)) { "Only local network addresses are allowed" }
    return when (d.brand) {
        Brand.ROKU -> RokuAdapter(d.host)
        Brand.SAMSUNG -> SamsungAdapter(d.host, d.token, d.pin, onToken, onPin)
        Brand.LG -> LgAdapter(d.host, d.token, d.pin, onToken, onPin)
        Brand.ANDROID_TV -> AndroidTvAdapter(d.host, d.pin, onPin, askCode)
    }
}

/* ---------------------------------------------------------------- Roku (ECP) */

class RokuAdapter(private val host: String) : RemoteAdapter {
    private val keys = mapOf(
        RemoteKey.UP to "Up", RemoteKey.DOWN to "Down", RemoteKey.LEFT to "Left", RemoteKey.RIGHT to "Right",
        RemoteKey.OK to "Select", RemoteKey.BACK to "Back", RemoteKey.HOME to "Home",
        RemoteKey.PLAY_PAUSE to "Play", RemoteKey.POWER to "Power",
        RemoteKey.VOL_UP to "VolumeUp", RemoteKey.VOL_DOWN to "VolumeDown", RemoteKey.MUTE to "VolumeMute",
        RemoteKey.VOICE to "Search",
        RemoteKey.REWIND to "Rev", RemoteKey.FAST_FORWARD to "Fwd",
        RemoteKey.CH_UP to "ChannelUp", RemoteKey.CH_DOWN to "ChannelDown", RemoteKey.INFO to "Info",
        RemoteKey.INPUT to "InputTuner",
    ) + RemoteKey.entries.filter { it.digit != null }.associateWith { "Lit_${it.digit}" }

    override suspend fun connect() {
        withContext(Dispatchers.IO) {
            val r = Request.Builder().url("http://$host:8060/query/device-info").build()
            Net.plain.newCall(r).execute().use { check(it); if (!it.isSuccessful) error("Roku didn't answer (${it.code})") }
        }
    }

    /** 403: the Roku's own setting turns phone remotes away (its default, Limited, on Roku OS 14.1 and later). */
    private fun check(res: Response) {
        if (res.code == 403) throw Blocked("This Roku is blocking phone remotes. On the TV, set Control by mobile apps to Enabled (Settings › System › Advanced system settings).")
    }

    private suspend fun post(path: String) = withContext(Dispatchers.IO) {
        val r = Request.Builder().url("http://$host:8060/$path").post(ByteArray(0).toRequestBody()).build()
        Net.plain.newCall(r).execute().use { res: Response -> check(res); if (!res.isSuccessful) error("Roku error ${res.code}") }
    }

    private suspend fun get(path: String): String = withContext(Dispatchers.IO) {
        val r = Request.Builder().url("http://$host:8060/$path").build()
        Net.plain.newCall(r).execute().use { res -> if (!res.isSuccessful) error("Roku error ${res.code}"); res.textUpTo().orEmpty() }
    }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    override suspend fun send(key: RemoteKey) { post("keypress/${keys[key] ?: missing(key, "Roku")}") }
    override fun supports(key: RemoteKey) = key in keys

    override suspend fun typeText(text: String) {
        for (ch in text) post("keypress/Lit_" + enc(ch.toString()))
    }

    override suspend fun macAddress(): String? {
        val x = get("query/device-info")
        fun tag(t: String) = Regex("<$t>([^<]*)</$t>").find(x)?.groupValues?.get(1)?.trim()?.takeIf { it.isNotEmpty() }
        return if (tag("network-type") == "ethernet") tag("ethernet-mac") ?: tag("wifi-mac") else tag("wifi-mac") ?: tag("ethernet-mac")
    }

    /** Roku TVs list their inputs as channels of type tvin (HDMI, antenna, AV). */
    override suspend fun listInputs(): List<TvInput> =
        Regex("<app id=\"([^\"]+)\" type=\"tvin\"[^>]*>([^<]*)</app>").findAll(get("query/apps"))
            .map { TvInput(it.groupValues[1], xmlText(it.groupValues[2]).ifEmpty { it.groupValues[1] }) }.toList()

    override suspend fun switchInput(id: String) { post("launch/${enc(id)}") }

    override suspend fun powerOn(): Boolean = runCatching { post("keypress/PowerOn"); true }.getOrDefault(false)

    /** device-info's power-mode: PowerOn when the picture is on; DisplayOff / Ready / Suspend in standby. Sticks say Headless. */
    override suspend fun isOn(): Boolean? {
        val mode = Regex("<power-mode>([^<]*)</power-mode>").find(get("query/device-info"))?.groupValues?.get(1)?.trim()
        return when (mode) {
            "PowerOn" -> true
            "DisplayOff", "Ready", "Suspend", "PowerOff" -> false
            else -> null
        }
    }

    /** Channels (type appl) and, on Roku TVs, inputs like HDMI 1 (type tvin). Icons come from the Roku. */
    override suspend fun listApps(): List<TvApp> =
        Regex("<app id=\"([^\"]+)\"([^>]*)>([^<]*)</app>").findAll(get("query/apps")).map { m ->
            val id = m.groupValues[1]
            val version = Regex("version=\"([^\"]*)\"").find(m.groupValues[2])?.groupValues?.get(1)?.ifEmpty { null }
            TvApp(id, xmlText(m.groupValues[3]).ifEmpty { id }, "http://$host:8060/query/icon/${enc(id)}", version)
        }.toList()

    /** ECP install: opens the channel's store page on the Roku (add or remove it there). */
    override suspend fun openStore(id: String) { post("install/${enc(id)}") }

    override suspend fun launchApp(id: String) { post("launch/${enc(id)}") }

    /** active-app: an <app> with an id (tvinput.* = antenna or HDMI), or the bare "Roku" home screen. */
    override suspend fun nowOn(): NowOn {
        val m = Regex("<app( id=\"([^\"]*)\")?[^>]*>([^<]*)</app>").find(get("query/active-app"))
            ?: return NowOn("Home", false)
        val id = m.groupValues[2]
        if (id.isEmpty()) return NowOn("Home", false)
        // Position and length of what's playing, when a player is up.
        val mp = runCatching { get("query/media-player") }.getOrNull().orEmpty()
        fun ms(t: String) = Regex("<$t>(\\d+) ms</$t>").find(mp)?.groupValues?.get(1)?.toLongOrNull()
        return NowOn(xmlText(m.groupValues[3]).ifEmpty { id }, id.startsWith("tvinput."), ms("position"), ms("duration"))
    }

    /** Roku TVs tune live TV through the antenna input with a channel number like 7 or 7.1. */
    override suspend fun tuneChannel(number: String) { post("launch/tvinput.dtv?ch=${enc(number)}") }

    override suspend fun search(query: String) { post("search/browse?keyword=${enc(query)}") }

    override suspend fun backspace() { post("keypress/Backspace") }
    override fun close() {}
}

/* ------------------------------------------------------------ Samsung (Tizen) */

class SamsungAdapter(
    private val host: String,
    private var token: String?,
    private val pin: String?,
    private val onToken: (String) -> Unit,
    private val onPin: (String) -> Unit,
) : RemoteAdapter {
    private var ws: WebSocket? = null
    private val tls = TlsPin(pin)
    private val client = Net.pinnedTls(tls)
    private val keys = mapOf(
        RemoteKey.UP to "KEY_UP", RemoteKey.DOWN to "KEY_DOWN", RemoteKey.LEFT to "KEY_LEFT", RemoteKey.RIGHT to "KEY_RIGHT",
        RemoteKey.OK to "KEY_ENTER", RemoteKey.BACK to "KEY_RETURN", RemoteKey.HOME to "KEY_HOME",
        RemoteKey.PLAY_PAUSE to "KEY_PLAY_BACK", RemoteKey.POWER to "KEY_POWER",
        RemoteKey.VOL_UP to "KEY_VOLUP", RemoteKey.VOL_DOWN to "KEY_VOLDOWN", RemoteKey.MUTE to "KEY_MUTE",
        RemoteKey.VOICE to "KEY_VOICE",
        RemoteKey.REWIND to "KEY_REWIND", RemoteKey.FAST_FORWARD to "KEY_FF",
        RemoteKey.CH_UP to "KEY_CHUP", RemoteKey.CH_DOWN to "KEY_CHDOWN",
        RemoteKey.GUIDE to "KEY_GUIDE", RemoteKey.CH_LIST to "KEY_CH_LIST", RemoteKey.INFO to "KEY_INFO",
        RemoteKey.INPUT to "KEY_SOURCE", RemoteKey.MENU to "KEY_MENU", RemoteKey.AUDIO to "KEY_MTS",
        RemoteKey.SUBTITLES to "KEY_CAPTION", RemoteKey.SETTINGS to "KEY_MENU",
        RemoteKey.RED to "KEY_RED", RemoteKey.GREEN to "KEY_GREEN", RemoteKey.YELLOW to "KEY_YELLOW", RemoteKey.BLUE to "KEY_CYAN",
    ) + RemoteKey.entries.filter { it.digit != null }.associateWith { "KEY_${it.digit}" }

    /** The Wi-Fi MAC from the TV's REST info (port 8001), for Wake-on-LAN ("Power on with mobile"). */
    override suspend fun macAddress(): String? = withContext(Dispatchers.IO) {
        runCatching {
            Net.plain.newCall(Request.Builder().url("http://$host:8001/api/v2/").build()).execute().use { r ->
                if (!r.isSuccessful) null else JSONObject(r.textUpTo().orEmpty()).optJSONObject("device")?.optString("wifiMac")?.takeIf { it.isNotEmpty() }
            }
        }.getOrNull()
    }

    /** The REST info's PowerState ("on" / "standby"), sent by 2018-and-later TVs; null on older ones. */
    override suspend fun isOn(): Boolean? = withContext(Dispatchers.IO) {
        runCatching {
            Net.plain.newCall(Request.Builder().url("http://$host:8001/api/v2/").build()).execute().use { r ->
                if (!r.isSuccessful) null
                else when (JSONObject(r.textUpTo().orEmpty()).optJSONObject("device")?.optString("PowerState")?.lowercase()) {
                    "on" -> true
                    "standby" -> false
                    else -> null
                }
            }
        }.getOrNull()
    }

    /** In standby with the connection still open, the power key turns it on. */
    override suspend fun powerOn(): Boolean {
        if (ws == null || isOn() != false) return false
        return runCatching { send(RemoteKey.POWER); true }.getOrDefault(false)
    }

    /** Samsung has no input list over this channel: offer the HDMI keys. */
    override suspend fun listInputs(): List<TvInput> = (1..4).map { TvInput("KEY_HDMI$it", "HDMI $it") } + TvInput("KEY_TV", "TV")

    override suspend fun switchInput(id: String) {
        val s = ws ?: error("Not connected")
        s.send(JSONObject().put("method", "ms.remote.control").put("params", JSONObject()
            .put("Cmd", "Click").put("DataOfCmd", id).put("Option", "false").put("TypeOfRemote", "SendRemoteKey")).toString())
    }

    /** Volume through UPnP RenderingControl (port 9197), which most Samsung TVs since 2016 answer. */
    override suspend fun readVolume(): TvVolume? = withContext(Dispatchers.IO) {
        fun ask(action: String, tag: String): String? = runCatching {
            val body = """<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:$action xmlns:u="urn:schemas-upnp-org:service:RenderingControl:1"><InstanceID>0</InstanceID><Channel>Master</Channel></u:$action></s:Body></s:Envelope>"""
            val req = Request.Builder().url("http://$host:9197/upnp/control/RenderingControl1")
                .header("SOAPACTION", "\"urn:schemas-upnp-org:service:RenderingControl:1#$action\"")
                .post(body.toRequestBody("text/xml; charset=\"utf-8\"".toMediaType())).build()
            Net.plain.newCall(req).execute().use { r -> if (!r.isSuccessful) null else Regex("<$tag>([^<]*)</$tag>").find(r.textUpTo().orEmpty())?.groupValues?.get(1) }
        }.getOrNull()
        val v = ask("GetVolume", "CurrentVolume")?.trim()?.toIntOrNull() ?: return@withContext null
        val m = ask("GetMute", "CurrentMute")?.trim()
        TvVolume(v, 100, m == "1" || m.equals("true", true))
    }

    override var onDropped: (() -> Unit)? = null
    @Volatile private var closing = false

    /** Waiting for the TV's answer to "which apps are installed". */
    @Volatile private var appsReply: CompletableDeferred<JSONArray>? = null

    override suspend fun connect() {
        close()
        val name = Base64.encodeToString("Mini Remote".toByteArray(), Base64.NO_WRAP)
        val url = "wss://$host:8002/api/v2/channels/samsung.remote.control?name=$name" +
            (token?.let { "&token=" + URLEncoder.encode(it, "UTF-8") } ?: "")
        val ready = CompletableDeferred<Unit>()
        ws = client.newWebSocket(Request.Builder().url(url).build(), object : WebSocketListener() {
            override fun onMessage(webSocket: WebSocket, text: String) {
                val j = runCatching { JSONObject(text) }.getOrNull() ?: return
                if (j.optString("event") == "ms.channel.connect") {
                    j.optJSONObject("data")?.optString("token")?.takeIf { it.isNotEmpty() }?.let { token = it; onToken(it) }
                    ready.complete(Unit)
                } else if (j.optString("event") == "ms.channel.timeOut") {
                    ready.completeExceptionally(UserFacing("The TV's Allow prompt timed out. Connect again and choose Allow."))
                } else if (j.optString("event") == "ms.channel.unauthorized") {
                    ready.completeExceptionally(UserFacing("The TV denied access. Connect again and choose Allow on the TV."))
                } else if (j.optString("event") == "ed.installedApp.get") {
                    appsReply?.complete(j.optJSONObject("data")?.optJSONArray("data") ?: JSONArray())
                }
            }
            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                if (ready.isCompleted && !closing && ws === webSocket) { ws = null; onDropped?.invoke() }
                ready.completeExceptionally(t)
            }
            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                if (ready.isCompleted && !closing && ws === webSocket) { ws = null; onDropped?.invoke() }
            }
        })
        // The TV may show an "Allow" prompt the first time, so wait longer.
        try { withTimeout(25_000) { ready.await() } } catch (e: Exception) { close(); throw e }
        if (pin == null) tls.seen?.let(onPin)
    }

    override fun supports(key: RemoteKey) = key in keys

    override suspend fun send(key: RemoteKey) {
        val s = ws ?: error("Not connected")
        val msg = JSONObject().put("method", "ms.remote.control").put(
            "params", JSONObject().put("Cmd", "Click").put("DataOfCmd", keys[key] ?: missing(key, "Samsung"))
                .put("Option", "false").put("TypeOfRemote", "SendRemoteKey")
        )
        if (!s.send(msg.toString())) error("Connection lost")
    }

    private fun emit(event: String, data: JSONObject? = null) {
        val s = ws ?: error("Not connected")
        val params = JSONObject().put("event", event).put("to", "host").also { p -> data?.let { p.put("data", it) } }
        if (!s.send(JSONObject().put("method", "ms.channel.emit").put("params", params).toString())) error("Connection lost")
    }

    override suspend fun listApps(): List<TvApp> {
        val d = CompletableDeferred<JSONArray>()
        appsReply = d
        val arr = try {
            emit("ed.installedApp.get")
            withTimeoutOrNull(6_000) { d.await() } ?: throw UserFacing("The TV didn't send its app list")
        } finally { if (appsReply === d) appsReply = null }
        return (0 until arr.length()).mapNotNull { i ->
            val o = arr.optJSONObject(i) ?: return@mapNotNull null
            val id = o.optString("appId").ifEmpty { return@mapNotNull null }
            TvApp(id, o.optString("name").ifEmpty { id })
        }
    }

    /** The REST launcher works on most models; the channel event covers the rest. */
    override suspend fun launchApp(id: String) {
        val ok = withContext(Dispatchers.IO) {
            runCatching {
                val r = Request.Builder().url("http://$host:8001/api/v2/applications/${URLEncoder.encode(id, "UTF-8")}")
                    .post(ByteArray(0).toRequestBody()).build()
                Net.plain.newCall(r).execute().use { it.isSuccessful }
            }.getOrDefault(false)
        }
        if (!ok) emit("ed.apps.launch", JSONObject().put("appId", id).put("action_type", "DEEP_LINK"))
    }

    override suspend fun search(query: String) {
        throw Unsupported("Search isn't supported on Samsung TVs yet")
    }

    // KEY_VOICE starts Bixby listening rather than a search box, so don't press it here.
    override suspend fun openSearch() {}

    override fun close() { closing = true; ws?.close(1000, null); ws = null; closing = false }
}

/* --------------------------------------------------------------- LG (webOS) */

class LgAdapter(
    private val host: String,
    private var token: String?,
    private val pin: String?,
    private val onToken: (String) -> Unit,
    private val onPin: (String) -> Unit,
) : RemoteAdapter {
    private val tls = TlsPin(pin)
    private val secure = Net.pinnedTls(tls)
    /** Plain ws:3000 for older webOS: long-lived like [secure] (no read timeout, no pings). */
    private val plainLong by lazy {
        Net.plain.newBuilder().readTimeout(0, java.util.concurrent.TimeUnit.SECONDS).pingInterval(0, java.util.concurrent.TimeUnit.SECONDS).build()
    }
    private var ws: WebSocket? = null
    private var pointer: WebSocket? = null
    private val ids = AtomicInteger(1)
    private val pending = ConcurrentHashMap<String, CompletableDeferred<JSONObject>>()
    private var muted = false
    /** webOS has no play/pause toggle, so we alternate between play and pause. */
    private var playing = false

    private val manifest = JSONObject().put("manifestVersion", 1).put("appVersion", "1.1").put(
        "permissions", org.json.JSONArray(
            listOf(
                "LAUNCH", "CONTROL_AUDIO", "CONTROL_POWER", "CONTROL_INPUT_TEXT",
                "CONTROL_MOUSE_AND_KEYBOARD", "CONTROL_INPUT_MEDIA_PLAYBACK",
                // Lets the Channels tab list installed apps (the TV asks once to allow it).
                "READ_INSTALLED_APPS",
                // Inputs list, and the TV's network address for waking it.
                "READ_INPUT_DEVICE_LIST", "READ_NETWORK_STATE", "CONTROL_INPUT_TV",
                // Whether the TV is on or in standby (the power key shows Turn on / Turn off),
                // and lighting the screen again when only the screen was off.
                "READ_POWER_STATE", "CONTROL_TV_SCREEN",
            )
        )
    )

    override var onVolume: ((TvVolume) -> Unit)? = null
    override var onDropped: (() -> Unit)? = null
    override var onPower: ((Boolean) -> Unit)? = null
    @Volatile private var closing = false
    /** The last power state the TV reported (null: it hasn't, or won't say). */
    @Volatile private var power: Boolean? = null
    /** On, but with only the screen turned off: turnOnScreen lights it again. */
    @Volatile private var screenOff = false

    /**
     * getPowerState's answer. With Quick Start+ an LG TV that's "off" stays on the network in
     * Active Standby, so the connection alone doesn't say it's on. "Screen Off" counts as off here:
     * the picture is dark, and Turn on lights it.
     */
    private fun parsePower(p: JSONObject?): Boolean? {
        val state = p?.optString("state").orEmpty()
        if (state.isEmpty()) return null
        val processing = p?.optString("processing").orEmpty()
        screenOff = state == "Screen Off"
        if (listOf("Power Off", "Suspend", "Standby").any { processing.contains(it, ignoreCase = true) }) return false
        return when (state) {
            "Active", "Screen Saver" -> true
            "Screen Off", "Active Standby", "Suspend", "Power Off" -> false
            else -> null
        }
    }

    override suspend fun isOn(): Boolean? =
        runCatching { parsePower(request("ssap://com.webos.service.tvpower/power/getPowerState").optJSONObject("payload")) }
            .getOrNull()?.also { power = it } ?: power

    /** Only the screen off: light it. In Active Standby the TV needs Wake-on-LAN ("TV On With Mobile"). */
    override suspend fun powerOn(): Boolean {
        if (!screenOff) return false
        return runCatching {
            request("ssap://com.webos.service.tvpower/power/turnOnScreen", JSONObject().put("standbyMode", "active")); true
        }.getOrDefault(false)
    }

    private fun parseVolume(p: JSONObject?): TvVolume? {
        if (p == null) return null
        val st = p.optJSONObject("volumeStatus")
        val level = st?.optInt("volume", -1) ?: p.optInt("volume", -1)
        if (level < 0) return null
        val max = (st?.optInt("maxVolume", 100) ?: 100).takeIf { it > 0 } ?: 100
        val mute = st?.optBoolean("muteStatus", false) ?: p.optBoolean("muted", p.optBoolean("mute", false))
        return TvVolume(level, max, mute)
    }

    override suspend fun macAddress(): String? = runCatching {
        val p = request("ssap://com.webos.service.connectionmanager/getinfo").optJSONObject("payload")
        listOf("wiredInfo", "wifiInfo").firstNotNullOfOrNull { k -> p?.optJSONObject(k)?.optString("macAddress")?.takeIf { it.isNotEmpty() } }
    }.getOrNull()

    override suspend fun listInputs(): List<TvInput> {
        val a = request("ssap://tv/getExternalInputList").optJSONObject("payload")?.optJSONArray("devices") ?: return emptyList()
        return (0 until a.length()).mapNotNull { i ->
            val o = a.optJSONObject(i) ?: return@mapNotNull null
            val id = o.optString("id").ifEmpty { return@mapNotNull null }
            TvInput(id, o.optString("label").ifEmpty { id })
        }
    }

    override suspend fun switchInput(id: String) { request("ssap://tv/switchInput", JSONObject().put("inputId", id)) }

    override suspend fun readVolume(): TvVolume? = parseVolume(request("ssap://audio/getVolume").optJSONObject("payload"))

    private fun listener(registered: CompletableDeferred<Unit>, opened: CompletableDeferred<Unit>) = object : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) { opened.complete(Unit) }
        override fun onMessage(webSocket: WebSocket, text: String) {
            val j = runCatching { JSONObject(text) }.getOrNull() ?: return
            val type = j.optString("type")
            if (j.optString("id") == "vol") { parseVolume(j.optJSONObject("payload"))?.let { v -> onVolume?.invoke(v) }; return }
            // Power state, sent again whenever it changes. Refused (no permission, older webOS): stays unknown.
            if (j.optString("id") == "kbd") {
                // Refused (older webOS): stays unknown, and typing works as before.
                if (type != "error") j.optJSONObject("payload")?.optJSONObject("currentWidget")?.let { w ->
                    val f = w.optBoolean("focus", false)
                    val was = boxFocused
                    boxFocused = f
                    if (f) boxWait?.complete(Unit)
                    if (f && was != true) onKeyboard?.invoke()
                }
                return
            }
            if (j.optString("id") == "pwr") {
                if (type != "error") parsePower(j.optJSONObject("payload"))?.let { on -> power = on; onPower?.invoke(on) }
                return
            }
            if (type == "registered") {
                j.optJSONObject("payload")?.optString("client-key")?.takeIf { it.isNotEmpty() }?.let { token = it; onToken(it) }
                registered.complete(Unit)
            } else if (type == "error" && j.optString("id") == "register") {
                // Usually "403 User denied access" (No on the TV, or the prompt timed out there).
                registered.completeExceptionally(UserFacing("The TV didn't allow Mini Remote. Try again and choose Yes on the TV."))
            }
            pending.remove(j.optString("id"))?.complete(j)
        }
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
            if (registered.isCompleted && !closing && ws === webSocket) { ws = null; pointer = null; onDropped?.invoke() }
            opened.completeExceptionally(t)
            registered.completeExceptionally(t)
        }
        override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
            if (registered.isCompleted && !closing && ws === webSocket) { ws = null; pointer = null; onDropped?.invoke() }
            val gone = IllegalStateException("The TV closed the connection")
            opened.completeExceptionally(gone)
            registered.completeExceptionally(gone)
        }
    }

    /** The socket itself didn't open (port closed, TLS refused): another port may still work. */
    private class NotOpened(cause: Throwable) : Exception(cause.message, cause)

    private suspend fun tryConnect(url: String, client: okhttp3.OkHttpClient) {
        val registered = CompletableDeferred<Unit>()
        val opened = CompletableDeferred<Unit>()
        val s = client.newWebSocket(Request.Builder().url(url).build(), listener(registered, opened))
        ws = s
        try { withTimeout(8_000) { opened.await() } }
        catch (e: kotlinx.coroutines.TimeoutCancellationException) { s.cancel(); ws = null; throw NotOpened(e) }
        catch (e: kotlinx.coroutines.CancellationException) { s.cancel(); ws = null; throw e }
        catch (e: Exception) { s.cancel(); ws = null; throw NotOpened(e) }
        val reg = JSONObject().put("type", "register").put("id", "register").put(
            "payload", JSONObject().put("forcePairing", false).put("pairingType", "PROMPT")
                .put("manifest", manifest).also { p -> token?.let { p.put("client-key", it) } }
        )
        s.send(reg.toString())
        try { withTimeout(30_000) { registered.await() } } catch (e: Exception) { s.cancel(); ws = null; throw e }
        // Keep the volume in step: the TV sends it again whenever it changes.
        s.send(JSONObject().put("type", "subscribe").put("id", "vol").put("uri", "ssap://audio/getVolume").toString())
        s.send(JSONObject().put("type", "subscribe").put("id", "pwr").put("uri", "ssap://com.webos.service.tvpower/power/getPowerState").toString())
        // Whether a text box has focus (the TV's on-screen keyboard is up), sent again whenever it changes.
        s.send(JSONObject().put("type", "subscribe").put("id", "kbd").put("uri", "ssap://com.webos.service.ime/registerRemoteKeyboard").toString())
    }

    override suspend fun connect() {
        close()
        if (pin != null) {
            // Paired over TLS before: never drop back to the unencrypted port.
            unwrap { tryConnect("wss://$host:3001", secure) }
            return
        }
        // Encrypted port 3001 first (webOS 4+ and current firmware, which may close 3000).
        try {
            tryConnect("wss://$host:3001", secure)
            tls.seen?.let(onPin)
            return
        } catch (e: NotOpened) {
            // Only when nothing opened on 3001: the TV never saw a pairing request there, so
            // trying 3000 can't show a second prompt. Older webOS (1-3, and some 2018-19 sets on
            // old firmware) only listen on plain port 3000. Its traffic isn't encrypted, but it
            // stays on the home network (HostValidator), and it's the only way those TVs talk.
        }
        unwrap { tryConnect("ws://$host:3000", plainLong) }
    }

    /** Shows the real reason a socket didn't open, not the wrapper. */
    private suspend fun unwrap(block: suspend () -> Unit) {
        try { block() } catch (e: NotOpened) { throw e.cause ?: e }
    }

    private suspend fun request(uri: String, payload: JSONObject = JSONObject()): JSONObject {
        val s = ws ?: error("Not connected")
        val id = "r" + ids.getAndIncrement()
        val d = CompletableDeferred<JSONObject>()
        pending[id] = d
        s.send(JSONObject().put("type", "request").put("id", id).put("uri", uri).put("payload", payload).toString())
        // withTimeoutOrNull, not withTimeout: a timeout must fail this request, not cancel the caller.
        val j = try { withTimeoutOrNull(6_000) { d.await() } } finally { pending.remove(id) }
            ?: throw IllegalStateException("The TV didn't answer")
        if (j.optString("type") == "error") {
            // e.g. {"error":"500 Application error","payload":{"errorCode":-101,"errorText":"\"x\" was not found OR Unsupported Application Type"}}
            val p = j.optJSONObject("payload")
            val code = p?.takeIf { it.has("errorCode") }?.optInt("errorCode")
            val detail = p?.optString("errorText").orEmpty().ifEmpty { j.optString("error") }
            throw TvError("The TV couldn't do that${if (detail.isNotBlank() && !detail.startsWith("500")) " ($detail)" else ""}", code, detail)
        }
        return j
    }

    private suspend fun ensurePointer(): WebSocket {
        pointer?.let { return it }
        val path = request("ssap://com.webos.service.networkinput/getPointerInputSocket")
            .optJSONObject("payload")?.optString("socketPath").orEmpty()
        if (path.isEmpty()) error("TV refused the input channel")
        val up = CompletableDeferred<Unit>()
        val tlsPath = path.startsWith("wss://")
        val client = if (tlsPath) secure else Net.plain
        // Every key press goes down this socket, so it must lead to this TV: keep the port and path
        // the TV gave, but never another address.
        val url = path.replaceFirst(if (tlsPath) "wss://" else "ws://", if (tlsPath) "https://" else "http://").toHttpUrlOrNull()
            ?.newBuilder()?.host(host)?.build() ?: error("TV refused the input channel")
        val s = client.newWebSocket(Request.Builder().url(url).build(), object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) { up.complete(Unit) }
            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                up.completeExceptionally(t); pointer = null
            }
            override fun onClosed(webSocket: WebSocket, code: Int, reason: String) { pointer = null }
        })
        withTimeoutOrNull(5_000) { up.await() } ?: run { s.cancel(); error("TV didn't open the input channel") }
        pointer = s
        return s
    }

    private suspend fun button(name: String) {
        ensurePointer().send("type:button\nname:$name\n\n")
    }

    override fun supports(key: RemoteKey) = key != RemoteKey.VOICE

    override suspend fun send(key: RemoteKey) {
        key.digit?.let { button(it.toString()); return }
        when (key) {
            RemoteKey.UP -> button("UP")
            RemoteKey.DOWN -> button("DOWN")
            RemoteKey.LEFT -> button("LEFT")
            RemoteKey.RIGHT -> button("RIGHT")
            RemoteKey.OK -> button("ENTER")
            RemoteKey.BACK -> button("BACK")
            RemoteKey.HOME -> button("HOME")
            RemoteKey.PLAY_PAUSE -> { playing = !playing; request(if (playing) "ssap://media.controls/play" else "ssap://media.controls/pause") }
            RemoteKey.POWER -> request("ssap://system/turnOff")
            RemoteKey.VOL_UP -> request("ssap://audio/volumeUp")
            RemoteKey.VOL_DOWN -> request("ssap://audio/volumeDown")
            RemoteKey.MUTE -> { muted = !muted; request("ssap://audio/setMute", JSONObject().put("mute", muted)) }
            RemoteKey.REWIND -> request("ssap://media.controls/rewind")
            RemoteKey.FAST_FORWARD -> request("ssap://media.controls/fastForward")
            RemoteKey.CH_UP -> button("CHANNELUP")
            RemoteKey.CH_DOWN -> button("CHANNELDOWN")
            RemoteKey.GUIDE -> button("GUIDE")
            RemoteKey.CH_LIST -> button("LIST")
            RemoteKey.INFO -> button("INFO")
            RemoteKey.INPUT -> button("INPUT_HUB")
            RemoteKey.MENU -> button("MENU")
            RemoteKey.AUDIO -> button("SAP")
            RemoteKey.SUBTITLES -> button("CC")
            RemoteKey.SETTINGS -> button("MENU")
            RemoteKey.RED -> button("RED")
            RemoteKey.GREEN -> button("GREEN")
            RemoteKey.YELLOW -> button("YELLOW")
            RemoteKey.BLUE -> button("BLUE")
            // LG keeps its voice to its own remote's mic: the app listens on the phone instead (see RemoteVM.voiceStart).
            RemoteKey.VOICE -> openSearch()
            else -> missing(key, "LG")
        }
    }

    override suspend fun listApps(): List<TvApp> {
        val arr = request("ssap://com.webos.applicationManager/listLaunchPoints")
            .optJSONObject("payload")?.optJSONArray("launchPoints") ?: JSONArray()
        return (0 until arr.length()).mapNotNull { i ->
            val o = arr.optJSONObject(i) ?: return@mapNotNull null
            val id = o.optString("id").ifEmpty { return@mapNotNull null }
            val icon = o.optString("largeIcon").ifEmpty { o.optString("icon") }.takeIf { it.toHttpUrlOrNull()?.host == host } // only from the TV itself
            // Some launch points (preinstalled partner apps, bookmarks) only open with their own params.
            o.optJSONObject("params")?.takeIf { it.length() > 0 }?.let { launchParams[id] = it }
            TvApp(id, o.optString("title").ifEmpty { id }, icon)
        }
    }

    /** Launch-point params by app id, from the last [listApps]. */
    private val launchParams = ConcurrentHashMap<String, JSONObject>()

    /**
     * Opens an app: the usual launcher call (with the launch point's params when it has any),
     * then the application manager, which some sets need for partner apps. A missing app is
     * [NotInstalled]; any other refusal is [LaunchFailed] with the TV's own words.
     */
    override suspend fun launchApp(id: String) {
        val params = launchParams[id]
        val tries = listOfNotNull(
            "ssap://system.launcher/launch" to JSONObject().put("id", id).apply { params?.let { put("params", it) } },
            params?.let { "ssap://system.launcher/launch" to JSONObject().put("id", id) },
            "ssap://com.webos.applicationManager/launch" to JSONObject().put("id", id).apply { params?.let { put("params", it) } },
        )
        var last: TvError? = null
        for ((uri, payload) in tries) {
            try {
                val p = request(uri, payload).optJSONObject("payload")
                // Some sets answer a failed launch as a "response" with returnValue false.
                if (p != null && !p.optBoolean("returnValue", true))
                    throw TvError("", p.takeIf { it.has("errorCode") }?.optInt("errorCode"), p.optString("errorText"))
                return
            } catch (e: TvError) {
                val d = e.detail.lowercase()
                if (e.code == -101 || "not found" in d || "unsupported application" in d) throw NotInstalled()
                if (e.code == -103 || "locked" in d) throw UserFacing("That app is locked on the TV")
                if (last == null) last = e
            }
        }
        val e = last
        throw LaunchFailed(listOfNotNull(e?.code?.let { "error $it" }, e?.detail?.takeIf { it.isNotBlank() }).joinToString(": "))
    }

    private val liveIds = Regex("livetv|hdmi|externalinput|tvinput|av[0-9]|component", RegexOption.IGNORE_CASE)

    override suspend fun nowOn(): NowOn {
        val id = request("ssap://com.webos.applicationManager/getForegroundAppInfo").optJSONObject("payload")?.optString("appId").orEmpty()
        val name = when {
            id.isEmpty() || id.contains("home", true) || id.contains("launcher", true) -> "Home"
            id.contains("livetv", true) -> "Live TV"
            id.contains("hdmi", true) -> "HDMI " + id.filter { it.isDigit() }
            else -> id.substringAfterLast('.').replaceFirstChar { it.uppercase() }
        }
        return NowOn(name, liveIds.containsMatchIn(id))
    }

    override suspend fun search(query: String) {
        throw Unsupported("Open a search box on the LG, then use the keyboard to type")
    }

    /** The TV's own Search app, found once from its launch points; "" when it has none. */
    @Volatile private var searchApp: String? = null

    /**
     * Opens LG's Search app (its id differs by webOS version, so it's looked up by id or name)
     * so what's typed or said on the phone lands in its box. Quietly does nothing if there is none.
     */
    override suspend fun openSearch() {
        if (boxFocused == true) return
        val id = searchApp ?: runCatching {
            val arr = request("ssap://com.webos.applicationManager/listLaunchPoints")
                .optJSONObject("payload")?.optJSONArray("launchPoints") ?: JSONArray()
            val pts = (0 until arr.length()).mapNotNull { arr.optJSONObject(it) }
            val ids = pts.map { it.optString("id") }
            listOf("com.webos.app.voice", "com.webos.app.searchviewer", "com.webos.app.search").firstOrNull { it in ids }
                ?: pts.firstOrNull { it.optString("title").trim().equals("Search", true) }?.optString("id")
                ?: ""
        }.getOrDefault("").also { searchApp = it }
        if (id.isEmpty()) return
        runCatching { request("ssap://system.launcher/launch", JSONObject().put("id", id)) }
    }

    /** A text box on the TV has focus (from registerRemoteKeyboard); null until the TV says. */
    @Volatile private var boxFocused: Boolean? = null
    @Volatile private var boxWait: CompletableDeferred<Unit>? = null
    /** When opening Search last failed to give a text box: typing gives up at once for a while. */
    @Volatile private var noBoxAt = 0L
    override var onKeyboard: (() -> Unit)? = null

    /**
     * Makes sure a text box has focus before typing into it. None (e.g. YouTube's home screen):
     * open LG's Search app and wait for its box. Still none: say so, rather than let the text
     * (and the Enter after it) land on whatever is selected.
     */
    private suspend fun needBox() {
        if (boxFocused != false) return
        if (System.currentTimeMillis() - noBoxAt < 8_000) throw UserFacing("Open a search box on the TV first")
        val w = CompletableDeferred<Unit>().also { boxWait = it }
        openSearch()
        val ok = withTimeoutOrNull(4_000) { w.await() } != null
        boxWait = null
        if (!ok && boxFocused != true) { noBoxAt = System.currentTimeMillis(); throw UserFacing("Open a search box on the TV first") }
    }

    override suspend fun typeText(text: String) {
        needBox()
        request("ssap://com.webos.service.ime/insertText", JSONObject().put("text", text).put("replace", 0))
    }

    override suspend fun backspace() {
        if (boxFocused == false) return
        request("ssap://com.webos.service.ime/deleteCharacters", JSONObject().put("count", 1))
    }

    /** Enter in the TV's keyboard: runs the search. Never the OK key, which opens what's selected. */
    override suspend fun submit() {
        if (boxFocused == false) throw UserFacing("Open a search box on the TV first")
        request("ssap://com.webos.service.ime/sendEnterKey")
    }

    override fun close() {
        closing = true
        pointer?.close(1000, null); pointer = null
        ws?.close(1000, null); ws = null
        pending.clear()
        boxFocused = null
        closing = false
    }
}
