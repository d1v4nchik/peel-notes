package local.peel.android.ui

import android.annotation.SuppressLint
import android.content.Intent
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.net.Uri
import android.view.ViewGroup
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.MediaController
import android.widget.VideoView
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Pause
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.rememberNestedScrollInteropConnection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.delay
import local.peel.android.data.Store
import local.peel.android.model.Embed
import local.peel.android.model.Note

/**
 * A post or video in a note. Pictures (single or a whole carousel) show natively and instantly;
 * videos show their picture with ▶ and only load the player when you tap it.
 */
@Composable
fun EmbedCard(store: Store, note: Note, embed: Embed) {
    val context = LocalContext.current
    var playing by remember(note.id) { mutableStateOf(false) }
    val shape = RoundedCornerShape(16.dp)
    val pictures = listOfNotNull(note.image) + embed.images
    // Instagram reels, YouTube, TikTok, X videos and video files play; photo posts are a carousel.
    val isVideo = embed.kind == Embed.Kind.YOUTUBE || embed.kind == Embed.Kind.TIKTOK || embed.kind == Embed.Kind.VIDEO ||
        (embed.kind == Embed.Kind.INSTAGRAM && (embed.url?.contains("/reel") == true || embed.images.isEmpty())) ||
        (embed.kind == Embed.Kind.X && embed.images.isEmpty() && note.image == null)

    Column(Modifier.padding(bottom = 12.dp)) {
        when {
            embed.kind == Embed.Kind.SUBSTACK -> SubstackHeader(store, note, embed)
            playing && isVideo -> Box(
                Modifier.fillMaxWidth().let { if (embed.tall) it.height(if (embed.kind == Embed.Kind.INSTAGRAM) 600.dp else 560.dp) else it.aspectRatio(16f / 9f) }
                    .clip(shape).background(Color.Black),
                contentAlignment = Alignment.Center,
            ) {
                if (embed.kind == Embed.Kind.VIDEO) VideoPlayer(embed.file?.let { store.imageFile(it).path }) else WebPlayer(embed)
            }
            pictures.isNotEmpty() -> Box(contentAlignment = Alignment.Center) {
                Carousel(store, pictures)
                if (isVideo && embed.playable) Box(
                    Modifier.size(62.dp).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.88f)).clickable { playing = true },
                    contentAlignment = Alignment.Center,
                ) { Icon(Icons.Rounded.PlayArrow, "Play", tint = Color(0xFF2B2228), modifier = Modifier.size(36.dp)) }
            }
            isVideo -> Box(
                Modifier.fillMaxWidth().aspectRatio(16f / 9f).clip(shape).background(Color.Black.copy(alpha = 0.85f)).clickable { playing = true },
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Rounded.PlayArrow, "Play", tint = Color.White, modifier = Modifier.size(44.dp)) }
        }
        Row(
            Modifier.fillMaxWidth().padding(top = 6.dp, start = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                listOfNotNull(embed.kind.label, embed.author?.takeIf { embed.kind != Embed.Kind.SUBSTACK }).joinToString(" · "),
                style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = Ink.copy(alpha = 0.6f)),
                modifier = Modifier.weight(1f), maxLines = 1,
            )
            embed.url?.let { url ->
                Text(
                    "Open in ${embed.kind.label}",
                    style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink.copy(alpha = 0.6f)),
                    modifier = Modifier.clip(RoundedCornerShape(50)).clickable { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                )
            }
        }
    }
}

/** Swipe through a post's photos, with little dots. */
@Composable
private fun Carousel(store: Store, pictures: List<String>) {
    val pager = rememberPagerState { pictures.size }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        HorizontalPager(pager, Modifier.fillMaxWidth(), pageSpacing = 8.dp) { page ->
            Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp))) { NoteImage(store.imageFile(pictures[page]), Modifier, maxHeight = 460) }
        }
        if (pictures.size > 1) Row(Modifier.padding(top = 2.dp), horizontalArrangement = Arrangement.spacedBy(5.dp)) {
            repeat(pictures.size) { i ->
                Box(Modifier.size(if (i == pager.currentPage) 7.dp else 5.dp).clip(RoundedCornerShape(50))
                    .background(Ink.copy(alpha = if (i == pager.currentPage) 0.6f else 0.2f)))
            }
        }
    }
}

/** A Substack essay: its cover, who wrote it, and the audio if there is some. */
@Composable
private fun SubstackHeader(store: Store, note: Note, embed: Embed) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        note.image?.let { NoteImage(store.imageFile(it), maxHeight = 220) }
        Text("📰 Substack" + (embed.author?.let { " · $it" } ?: ""), style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = note.color.popC))
        embed.audio?.let { AudioPlayer(it, note) }
        Text("Highlight anything as you read: select words, then tap the highlighter.", style = PeelType.small.copy(color = Ink.copy(alpha = 0.4f)))
    }
}

/** Plays a Substack post's audio (streams; nothing is downloaded). */
@Composable
private fun AudioPlayer(url: String, note: Note) {
    var player by remember { mutableStateOf<MediaPlayer?>(null) }
    var playing by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(false) }
    var progress by remember { mutableFloatStateOf(0f) }
    DisposableEffect(url) { onDispose { player?.release(); player = null } }
    LaunchedEffect(playing) {
        while (playing) {
            player?.let { p -> if (p.duration > 0) progress = p.currentPosition.toFloat() / p.duration }
            delay(500)
        }
    }
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(note.color.popC.copy(alpha = 0.12f)).padding(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(38.dp).clip(RoundedCornerShape(50)).background(note.color.popC).clickable {
                val p = player
                when {
                    p == null -> {
                        loading = true
                        player = MediaPlayer().apply {
                            setAudioAttributes(AudioAttributes.Builder().setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                            setDataSource(url)
                            setOnPreparedListener { loading = false; it.start(); playing = true }
                            setOnCompletionListener { playing = false }
                            prepareAsync()
                        }
                    }
                    p.isPlaying -> { p.pause(); playing = false }
                    else -> { p.start(); playing = true }
                }
            },
            contentAlignment = Alignment.Center,
        ) {
            if (loading) CircularProgressIndicator(Modifier.size(18.dp), color = Color.White, strokeWidth = 2.dp)
            else Icon(if (playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (playing) "Pause" else "Listen", tint = Color.White)
        }
        Gap(10.dp)
        Column(Modifier.weight(1f)) {
            Text(if (playing) "Listening" else "Listen to this post", style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink))
            Box(Modifier.padding(top = 4.dp, end = 12.dp).fillMaxWidth().height(4.dp).clip(RoundedCornerShape(50)).background(Ink.copy(alpha = 0.1f))) {
                Box(Modifier.fillMaxWidth(progress).height(4.dp).clip(RoundedCornerShape(50)).background(note.color.popC))
            }
        }
    }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
private fun WebPlayer(embed: Embed) {
    val player = embed.playerUrl ?: return
    var loading by remember { mutableStateOf(true) }
    Box(Modifier.fillMaxSize()) {
        AndroidView(
            factory = { ctx ->
                WebView(ctx).apply {
                    layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                    settings.javaScriptEnabled = true
                    settings.domStorageEnabled = true
                    settings.mediaPlaybackRequiresUserGesture = false
                    // Smoother inside a scrolling note: no own scrollbars, hardware drawing.
                    isVerticalScrollBarEnabled = false
                    isHorizontalScrollBarEnabled = false
                    setLayerType(android.view.View.LAYER_TYPE_HARDWARE, null)
                    isNestedScrollingEnabled = true
                    webChromeClient = WebChromeClient()
                    webViewClient = object : WebViewClient() {
                        override fun onPageFinished(view: WebView?, url: String?) { loading = false }
                    }
                    setBackgroundColor(android.graphics.Color.BLACK)
                    if (embed.kind == Embed.Kind.YOUTUBE) {
                        // YouTube's player wants to know which page it's on.
                        val html = """<html><body style="margin:0;background:#000">
                            <iframe width="100%" height="100%" style="position:absolute;inset:0;border:0" src="$player"
                            allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe></body></html>"""
                        loadDataWithBaseURL("https://local.peel.android/", html, "text/html", "utf-8", null)
                    } else {
                        loadUrl(player)
                    }
                }
            },
            onRelease = { it.stopLoading(); it.destroy() },
            modifier = Modifier.fillMaxSize().nestedScroll(rememberNestedScrollInteropConnection()),
        )
        AnimatedVisibility(loading, exit = fadeOut(), modifier = Modifier.align(Alignment.Center)) {
            CircularProgressIndicator(Modifier.size(28.dp), color = Color.White, strokeWidth = 2.5.dp)
        }
    }
}

@Composable
private fun VideoPlayer(path: String?) {
    if (path == null) return
    AndroidView(
        factory = { ctx ->
            FrameLayout(ctx).apply {
                val video = VideoView(ctx)
                addView(video, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.WRAP_CONTENT, android.view.Gravity.CENTER))
                val controls = MediaController(ctx)
                controls.setAnchorView(video)
                video.setMediaController(controls)
                video.setVideoPath(path)
                video.setOnPreparedListener { it.isLooping = false; video.start() }
            }
        },
        modifier = Modifier.fillMaxWidth(),
    )
}
