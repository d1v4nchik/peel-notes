package local.peel.android.clip

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import local.peel.android.MainActivity
import local.peel.android.model.NoteColor
import local.peel.android.ui.CreamSolid
import local.peel.android.ui.Ink
import local.peel.android.ui.PeelTheme
import local.peel.android.ui.PeelType
import local.peel.android.ui.PillButton
import local.peel.android.ui.glassEdge

/**
 * What you see when you share something to Peel: a small card over whatever app you were in,
 * "Clipping…" and then "Saved ✓", without leaving that app.
 */
class ClipActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val clipper = Clipper(this)
        val intent = intent

        setContent {
            PeelTheme {
                var result by remember { mutableStateOf<ClipResult?>(null) }
                var touched by remember { mutableStateOf(false) }
                LaunchedEffect(Unit) {
                    result = runCatching { clip(clipper, intent) }.getOrNull()
                        ?: ClipResult(emptyList(), ClipResult.Kind.TEXT, "Nothing to clip")
                }
                LaunchedEffect(result, touched) {
                    if (result != null && !touched) { delay(3_500); finish() }
                }
                Box(
                    Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.18f))
                        .clickable(remember { MutableInteractionSource() }, null) { if (result != null) finish() },
                    contentAlignment = Alignment.BottomCenter,
                ) {
                    AnimatedVisibility(true, enter = slideInVertically { it / 2 } + fadeIn()) {
                        val shape = RoundedCornerShape(26.dp)
                        Column(
                            Modifier
                                .navigationBarsPadding()
                                .padding(16.dp)
                                .fillMaxWidth()
                                .shadow(12.dp, shape)
                                .clip(shape)
                                .background(CreamSolid)
                                .glassEdge(shape)
                                .clickable(remember { MutableInteractionSource() }, null) { touched = true }
                                .padding(20.dp),
                        ) {
                            val r = result
                            if (r == null) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    CircularProgressIndicator(Modifier.size(20.dp), color = NoteColor.Heart, strokeWidth = 2.dp)
                                    Spacer(Modifier.size(12.dp))
                                    Text("Clipping to Peel…", style = PeelType.body.copy(fontWeight = FontWeight.SemiBold, color = Ink))
                                }
                            } else {
                                Text(if (r.noteIds.isEmpty()) "Couldn't clip that" else "Saved to Peel ✓", style = PeelType.heading.copy(color = Ink))
                                Spacer(Modifier.height(4.dp))
                                if (r.noteIds.isNotEmpty()) {
                                    Text(r.kind.label, style = PeelType.small.copy(color = NoteColor.Heart, fontWeight = FontWeight.Bold))
                                    Text(r.title, style = PeelType.body.copy(color = Ink.copy(alpha = 0.7f)), maxLines = 2, overflow = TextOverflow.Ellipsis)
                                }
                                Spacer(Modifier.height(14.dp))
                                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                    if (r.noteIds.size == 1) PillButton("Open", NoteColor.Heart, Color.White) {
                                        startActivity(
                                            Intent(this@ClipActivity, MainActivity::class.java)
                                                .putExtra(MainActivity.EXTRA_NOTE, r.noteIds.first())
                                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                                        )
                                        finish()
                                    }
                                    PillButton("Done", Ink.copy(alpha = 0.08f), Ink) { finish() }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private suspend fun clip(clipper: Clipper, intent: Intent): ClipResult? {
        val type = intent.type.orEmpty()
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        val subject = intent.getStringExtra(Intent.EXTRA_SUBJECT) ?: intent.getStringExtra(Intent.EXTRA_TITLE)
        val streams: List<Uri> = when (intent.action) {
            Intent.ACTION_SEND_MULTIPLE -> if (Build.VERSION.SDK_INT >= 33) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
                else intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
            else -> listOfNotNull(
                if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java) else intent.getParcelableExtra(Intent.EXTRA_STREAM)
            )
        }
        return when {
            type.startsWith("video/") && streams.isNotEmpty() -> clipper.clipVideoFile(streams.first(), text ?: subject)
            streams.isNotEmpty() && (type.startsWith("image/") || type == "*/*") -> clipper.clipImages(streams, text ?: subject)
            !text.isNullOrBlank() -> clipper.clipText(text, subject)
            else -> null
        }
    }
}
