package com.krishna.miniremote.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/* ------------------------------------------------------------ onboarding */

private class Slide(val title: String, val text: String, val art: @Composable (Color) -> Unit)

/**
 * First run: four short pages (what the app is, connecting, the remote's gestures, apps and
 * typing), each with a picture. Skip or Get started ends it; the guided tour follows.
 */
@Composable
fun Onboarding(accent: Color, homeApps: Boolean = true, onDone: () -> Unit) {
    val slides = remember {
        listOf(
            Slide("Your TV remote, on your phone", "Works with Google TV, Android TV, Roku, Samsung and LG. No account, no ads.") { a -> DialArt(a) },
            Slide("Same Wi-Fi as your TV", "Turn the TV on and join the same Wi-Fi. Mini Remote finds it, and you pair only once.") { _ -> PairArt() },
            Slide("Swipe, tap, turn", "Swipe or tap the arrows to move. Tap OK to select, or hold it to talk. Turn the ring for volume.") { a -> GestureArt(a) },
            Slide("Your apps, one tap away", (if (homeApps) "Swipe across the round keys for more keys and your apps." else "Your apps are in More, and more keys are a swipe away.") + " Search types from your phone's keyboard on Google TV, Roku and LG.") { a -> AppsArt(a) },
        )
    }
    val pager = rememberPagerState(initialPage = Shot.welcomePage) { slides.size }
    val scope = rememberCoroutineScope()
    val last = pager.currentPage == slides.lastIndex
    Box(Modifier.fillMaxSize().background(T.Screen).pointerInput(Unit) { detectTapGestures { } }.systemBarsPadding()) {
        Column(Modifier.fillMaxSize()) {
            Row(Modifier.fillMaxWidth().height(56.dp).padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                Spacer(Modifier.weight(1f))
                if (!last) Text("Skip", color = T.Dim, fontSize = 15.sp, fontWeight = FontWeight.Medium,
                    modifier = Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = onDone).padding(horizontal = 14.dp, vertical = 8.dp))
            }
            HorizontalPager(pager, Modifier.weight(1f)) { i ->
                val s = slides[i]
                Column(Modifier.fillMaxSize().padding(horizontal = 32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Box(Modifier.fillMaxWidth().height(240.dp), contentAlignment = Alignment.Center) { s.art(accent) }
                    Text(s.title, color = T.Ink, fontSize = 24.sp, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.Center, lineHeight = 30.sp,
                        modifier = Modifier.padding(top = 28.dp))
                    Text(s.text, color = T.Dim, fontSize = 15.sp, textAlign = TextAlign.Center, lineHeight = 22.sp,
                        modifier = Modifier.padding(top = 12.dp).widthIn(max = 360.dp))
                }
            }
            Row(Modifier.fillMaxWidth().padding(vertical = 18.dp), horizontalArrangement = Arrangement.Center) {
                repeat(slides.size) { i ->
                    val sel = i == pager.currentPage
                    Box(Modifier.padding(horizontal = 3.dp).size(if (sel) 18.dp else 6.dp, 6.dp).clip(CircleShape).background(if (sel) accent else T.DotOff))
                }
            }
            Box(Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(bottom = 20.dp)) {
                Btn(if (last) "Get started" else "Next") { if (last) onDone() else scope.launch { pager.animateScrollToPage(pager.currentPage + 1) } }
            }
        }
    }
}

/** A round key or plate as the remote draws them: raised with Depth on, flat with it off. */
private fun Modifier.raised(fill: Color = M.High): Modifier =
    if (Look.depth) drawBehind { depthShape(fill, size.minDimension / 2f) } else background(fill, CircleShape)

/** The remote's own dial, small: arrows, OK, and the ring filled to [level] from the bottom with the volume at its foot. */
@Composable
private fun DialArt(accent: Color, level: Float = 0.24f, lit: Boolean = false, over: (DrawScope.(ring: Float) -> Unit)? = null) {
    Box(Modifier.size(228.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val r = size.minDimension / 2f - 8.dp.toPx()
            drawCircle(M.Highest.copy(alpha = 0.55f), r, style = Stroke(3.dp.toPx()))
            drawArc(accent, 90f, 360f * level, false, Offset(center.x - r, center.y - r), Size(r * 2, r * 2), style = Stroke(4.dp.toPx(), cap = StrokeCap.Round))
        }
        Box(Modifier.size(188.dp).raised()) {
            LineIcon(Ico.UP, T.Dim, 22.dp, Modifier.align(Alignment.TopCenter).padding(top = 12.dp), stroke = 2.3f)
            LineIcon(Ico.DOWN, T.Dim, 22.dp, Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp), stroke = 2.3f)
            LineIcon(Ico.LEFT, T.Dim, 22.dp, Modifier.align(Alignment.CenterStart).padding(start = 12.dp), stroke = 2.3f)
            LineIcon(Ico.RIGHT, if (lit) accent else T.Dim, 22.dp, Modifier.align(Alignment.CenterEnd).padding(end = 12.dp), stroke = 2.3f)
            Box(Modifier.align(Alignment.Center).size(72.dp).background(M.Highest, CircleShape), contentAlignment = Alignment.Center) {
                Text("OK", color = T.Dim, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, letterSpacing = 0.8.sp)
            }
        }
        Box(Modifier.align(Alignment.BottomCenter).background(T.Screen, CircleShape).padding(horizontal = 8.dp)) {
            Text("${(level * 100).roundToInt()}", color = T.Dim, fontSize = 12.sp, lineHeight = 16.sp, fontWeight = FontWeight.Medium)
        }
        over?.let { draw -> Canvas(Modifier.fillMaxSize()) { draw(size.minDimension / 2f - 8.dp.toPx()) } }
    }
}

/** What pairing looks like on each kind of TV. */
@Composable
private fun PairArt() {
    Column(Modifier.widthIn(max = 320.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        PairRow("Google TV, Android TV", "Type the code it shows", Ico.NUMPAD)
        PairRow("Samsung, LG", "Choose Allow or Yes on the TV", Ico.CHECK)
        PairRow("Roku", "Connects straight away", Ico.WIFI)
    }
}

@Composable
private fun PairRow(tv: String, how: String, ico: Ico) {
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(M.Container)
            .semantics(mergeDescendants = true) {}.padding(horizontal = 14.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(42.dp).clip(RoundedCornerShape(13.dp)).background(M.High), contentAlignment = Alignment.Center) { LineIcon(ico, T.Ink, 21.dp) }
        Column(Modifier.weight(1f).padding(start = 14.dp)) {
            Text(tv, color = T.Ink, fontSize = 15.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold)
            Text(how, color = T.Dim, fontSize = 13.sp, lineHeight = 17.sp, modifier = Modifier.padding(top = 2.dp))
        }
    }
}

/** The dial at work, looping: a swipe to the right, then a turn of the ring. Still, when animations are off. */
@Composable
private fun GestureArt(accent: Color) {
    val ctx = LocalContext.current
    val still = remember { animationsOff(ctx) }
    val loop = rememberInfiniteTransition(label = "gestures")
    val run by loop.animateFloat(0f, 1f, infiniteRepeatable(tween(4200, easing = LinearEasing)), label = "t")
    val t = if (still) 0.8f else run
    fun span(a: Float, b: Float) = ((t - a) / (b - a)).coerceIn(0f, 1f).let { it * it * (3 - 2 * it) }
    /** The finger fades in at [a] and out by [b]. */
    fun seen(a: Float, b: Float) = minOf((t - a) / 0.04f, (b - t) / 0.06f).coerceIn(0f, 1f)
    val swipe = span(0.08f, 0.32f)
    val turn = span(0.52f, 0.82f)
    // The volume slides back down unseen between loops, while the finger is away.
    val level = 0.24f + 0.26f * (if (t < 0.5f) 1f - span(0.4f, 0.5f) else turn)
    DialArt(accent, level, lit = t in 0.2f..0.42f) { ring ->
        fun finger(p: Offset, a: Float) {
            if (a <= 0f) return
            drawCircle(T.Ink.copy(alpha = 0.2f * a), 17.dp.toPx(), p)
            drawCircle(T.Ink.copy(alpha = 0.92f * a), 9.dp.toPx(), p)
        }
        val a1 = seen(0.04f, 0.42f)
        val y = center.y + 52.dp.toPx()
        val x0 = center.x - 40.dp.toPx()
        val x = x0 + 80.dp.toPx() * swipe
        if (a1 > 0f && swipe > 0f) drawLine(accent.copy(alpha = 0.5f * a1), Offset(x0, y), Offset(x, y), 10.dp.toPx(), StrokeCap.Round)
        finger(Offset(x, y), a1)
        val ang = Math.toRadians((90f + 360f * level).toDouble())
        finger(Offset(center.x + ring * cos(ang).toFloat(), center.y + ring * sin(ang).toFloat()), seen(0.5f, 0.94f))
    }
}

/** The search box and a row of apps, drawn with the app's own symbols (no other company's logo). */
@Composable
private fun AppsArt(accent: Color) {
    Column(Modifier.widthIn(max = 300.dp).fillMaxWidth().clearAndSetSemantics {}, verticalArrangement = Arrangement.spacedBy(14.dp)) {
        listOf(
            listOf(Ico.PLAY_ONLY to Color(0xFFE5484D), Ico.TV to Color(0xFF3E63DD), Ico.AUDIO to Color(0xFF2B9A66), Ico.STAR to Color(0xFF8E4EC6)),
            listOf(Ico.SUN to Color(0xFFCC4E00), Ico.SPARKLE to Color(0xFF0D74CE), Ico.LAYERS to Color(0xFFC2298A), Ico.GRID to null),
        ).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                row.forEach { (ico, colour) ->
                    Box(Modifier.size(62.dp).raised(colour ?: M.High), contentAlignment = Alignment.Center) {
                        LineIcon(ico, if (colour != null) Color.White else T.Ink, 25.dp, stroke = 2f)
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 6.dp).height(52.dp).clip(RoundedCornerShape(16.dp)).background(M.High).padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically) {
            LineIcon(Ico.SEARCH, T.Dim, 20.dp)
            Box(Modifier.padding(start = 12.dp).size(2.dp, 20.dp).background(accent))
            Text("Search or type", color = T.Dim, fontSize = 15.sp, modifier = Modifier.weight(1f).padding(start = 3.dp))
            LineIcon(Ico.MIC, T.Ink, 20.dp)
        }
    }
}

/* ------------------------------------------------------------ guided tour */

/** Where the tour's spots are: each part it points at reports its bounds here. */
object Coach {
    val rects = mutableStateMapOf<String, Rect>()
}

/**
 * Marks a part of the screen the guided tour can point at. The spot is forgotten when the part
 * leaves the screen, so the tour never points at a key from another control style.
 */
fun Modifier.coach(id: String): Modifier = composed {
    DisposableEffect(id) { onDispose { Coach.rects.remove(id) } }
    onGloballyPositioned { Coach.rects[id] = it.boundsInRoot() }
}

/** One stop of the tour. [styles]: the control styles it's for (null: all of them). */
private class Step(val id: String, val title: String, val text: String, val round: Boolean = false, val styles: Set<String>? = null,
    /** Instead of [text] when quick access lives in More, not on the home page. */
    val inMore: String? = null)

private val PADS = setOf("trackpad", "touch")

/** The tour, in screen order: top bar, the middle, the keys, the bottom line, then Settings. */
private val STEPS = listOf(
    Step("tv", "Your TV", "Tap to find, pair or switch TVs. A green dot means it's connected."),
    Step("power", "Power", "Turns the TV off, or back on."),
    Step("dial", "Move and select", "Swipe or tap the arrows to move. Tap OK to select, hold it to talk.", round = true, styles = setOf("dial")),
    Step("dial", "Volume", "Run your finger round the ring to change the volume.", round = true, styles = setOf("dial")),
    Step("dial", "Swipe to move", "Slide to move, tap to select. Two fingers up or down for volume.", styles = PADS),
    Step("search", "Search", "Type here instead of on the TV. Not on Samsung yet.", round = true),
    Step("voice", "Voice", "Tap and talk to your TV, or to its search.", round = true),
    Step("more", "More", "Subtitles, audio, inputs and all your apps.", round = true),
    Step("keys", "More keys", "Swipe sideways for more keys and your apps.", styles = setOf("dial", "trackpad"), inMore = "Swipe sideways for playback, sleep timer and TV settings."),
    Step("keys", "Home, Back and volume", "The keys you use most, always in reach.", styles = setOf("touch")),
    Step("pills", "Pages", "Tap for the next page of keys."),
    Step("tv", "Settings", "Tap your TV, then the gear, to change how the remote looks and works."),
)

/**
 * The guided tour, shown once to everyone (new installs after the welcome pages, and once to
 * people updating, see Store's "toured2"): the screen dims, the part being explained shows through a soft spotlight,
 * and a card says what it does. Tap Next (or anywhere) to go on; Skip ends it.
 */
@Composable
fun CoachTour(accent: Color, style: String, appsInMore: Boolean = false, onDone: () -> Unit) {
    var i by remember { mutableIntStateOf(0) }
    var origin by remember { mutableStateOf(Offset.Zero) }
    var screenW by remember { mutableFloatStateOf(0f) }
    val steps = STEPS.filter { (it.styles == null || style in it.styles) && Coach.rects[it.id] != null }
    if (steps.isEmpty()) { onDone(); return }
    val step = steps[i.coerceAtMost(steps.lastIndex)]
    val r = Coach.rects[step.id]?.translate(-origin) ?: Rect.Zero
    val density = LocalDensity.current
    // The spotlight: the part with the same gap on every side (10 dp, less when it's near the
    // screen's edges), and never closer than 8 dp to them, so the outline is never cut off.
    val (edge, padMax, padMin) = with(density) { Triple(8.dp.toPx(), 10.dp.toPx(), 2.dp.toPx()) }
    val base = if (step.round) {
        val half = maxOf(r.width, r.height) / 2f
        Rect(r.center.x - half, r.center.y - half, r.center.x + half, r.center.y + half)
    } else r
    val room = if (screenW > 0f) minOf(base.left - edge, screenW - edge - base.right) else padMax
    val hole = base.inflate(room.coerceIn(padMin, padMax)).let { h ->
        if (screenW <= 0f) h
        else if (step.round) {
            val rad = minOf(h.width / 2f, h.center.x - edge, screenW - edge - h.center.x).coerceAtLeast(0f)
            Rect(h.center.x - rad, h.center.y - rad, h.center.x + rad, h.center.y + rad)
        } else Rect(maxOf(h.left, edge), h.top, minOf(h.right, screenW - edge), h.bottom)
    }
    val shown by animateFloatAsState(1f, tween(250), label = "coach")
    fun next() { if (i >= steps.lastIndex) onDone() else i++ }
    BoxWithConstraints(Modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInRoot(); screenW = it.size.width.toFloat() }
        .pointerInput(i) { detectTapGestures { next() } }) {
        // The dim, with the spotlight cut out of it.
        Canvas(Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen; alpha = shown }) {
            drawRect(Color.Black.copy(alpha = 0.72f))
            val cr = if (step.round) hole.width / 2f else 24.dp.toPx()
            drawRoundRect(Color.Black, hole.topLeft, hole.size, CornerRadius(cr), blendMode = BlendMode.Clear)
            drawRoundRect(accent, hole.topLeft, hole.size, CornerRadius(cr), style = Stroke(2.dp.toPx()))
        }
        // The card: under the spotlight when there's room, else above it.
        val h = with(density) { maxHeight.toPx() }
        val gap = with(density) { 16.dp.toPx() }
        var cardH by remember { mutableIntStateOf(0) }
        val below = hole.bottom + gap + (if (cardH > 0) cardH.toFloat() else with(density) { 200.dp.toPx() }) < h
        val top = if (below) hole.bottom + gap else hole.top - gap - cardH
        AnimatedContent(i, transitionSpec = { fadeIn(tween(200)) togetherWith fadeOut(tween(150)) }, label = "coachCard") { _ ->
            Column(
                Modifier.offset { IntOffset(0, top.roundToInt().coerceAtLeast(0)) }
                    .fillMaxWidth().padding(horizontal = 20.dp)
                    .onSizeChanged { cardH = it.height }
                    .clip(RoundedCornerShape(22.dp)).background(SheetBg).border(1.dp, Line, RoundedCornerShape(22.dp))
                    .clickable(remember { MutableInteractionSource() }, indication = null) { }
                    .padding(20.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite },
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("${steps.indexOf(step) + 1} of ${steps.size}", color = accent, fontSize = 13.sp, fontWeight = FontWeight.Medium)
                    Spacer(Modifier.weight(1f))
                    // The tour runs on a pretend TV: say so.
                    Text("Demo TV · nothing is sent", color = T.Sub, fontSize = 12.sp,
                        modifier = Modifier.clip(CircleShape).background(T.Ink.copy(alpha = 0.08f)).padding(horizontal = 8.dp, vertical = 3.dp))
                }
                Text(step.title, color = T.Ink, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.padding(top = 4.dp))
                Text(step.inMore?.takeIf { appsInMore } ?: step.text, color = T.Dim, fontSize = 14.sp, lineHeight = 20.sp, modifier = Modifier.padding(top = 6.dp))
                Row(Modifier.fillMaxWidth().padding(top = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("Skip tour", color = T.Dim, fontSize = 14.sp, fontWeight = FontWeight.Medium,
                        modifier = Modifier.clip(CircleShape).clickable(role = Role.Button, onClick = onDone).padding(horizontal = 10.dp, vertical = 8.dp))
                    Spacer(Modifier.weight(1f))
                    Box(Modifier.clip(CircleShape).background(accent).clickable(role = Role.Button) { next() }.padding(horizontal = 20.dp, vertical = 10.dp)) {
                        Text(if (i >= steps.lastIndex) "Done" else "Next", color = if (accent.red * 0.299f + accent.green * 0.587f + accent.blue * 0.114f > 0.6f) Color.Black else Color.White,
                            fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        }
    }
}
