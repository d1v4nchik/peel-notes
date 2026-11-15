package local.peel.android.ui

import android.annotation.SuppressLint
import android.content.Intent
import android.net.Uri
import android.view.ViewGroup
import android.webkit.WebChromeClient
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.MediaController
import android.widget.VideoView
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import local.peel.android.data.Store
import local.peel.android.model.Embed
import local.peel.android.model.Note

/** A video in a note: its picture with a play button, which turns into the player right there. */
@Composable
fun EmbedCard(store: Store, note: Note, embed: Embed) {
    val context = LocalContext.current
    var playing by remember(note.id) { mutableStateOf(false) }
    val shape = RoundedCornerShape(16.dp)
    val ratio = if (embed.tall) 9f / 14f else 16f / 9f

    Column(Modifier.padding(bottom = 12.dp)) {
        Box(
            Modifier
                .fillMaxWidth()
                .let { if (embed.tall) it.height(520.dp) else it.aspectRatio(ratio) }
                .clip(shape)
                .background(Color.Black.copy(alpha = 0.85f)),
            contentAlignment = Alignment.Center,
        ) {
            if (playing) {
                if (embed.kind == Embed.Kind.VIDEO) VideoPlayer(embed.file?.let { store.imageFile(it).path })
                else WebPlayer(embed)
            } else {
                note.image?.let { NoteImage(store.imageFile(it), Modifier, maxHeight = 1000) }
                Box(
                    Modifier
                        .size(62.dp)
                        .clip(RoundedCornerShape(50))
                        .background(Color.White.copy(alpha = 0.85f))
                        .clickable { playing = true },
                    contentAlignment = Alignment.Center,
                ) { Icon(Icons.Rounded.PlayArrow, "Play", tint = Color(0xFF2B2228), modifier = Modifier.size(36.dp)) }
            }
        }
        Row(
            Modifier.fillMaxWidth().padding(top = 6.dp, start = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                "▶ ${embed.kind.label}",
                style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = Ink.copy(alpha = 0.6f)),
                modifier = Modifier.weight(1f),
            )
            embed.url?.let { url ->
                Text(
                    "Open in ${embed.kind.label}",
                    style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink.copy(alpha = 0.6f)),
                    modifier = Modifier.clip(RoundedCornerShape(50)).clickable {
                        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                    }.padding(horizontal = 8.dp, vertical = 4.dp),
                )
            }
        }
    }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
private fun WebPlayer(embed: Embed) {
    val player = embed.playerUrl ?: return
    AndroidView(
        factory = { ctx ->
            WebView(ctx).apply {
                layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.mediaPlaybackRequiresUserGesture = false
                webChromeClient = WebChromeClient()
                webViewClient = WebViewClient()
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
        onRelease = { it.destroy() },
        modifier = Modifier.fillMaxWidth(),
    )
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
