package local.peel.android.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import local.peel.android.model.NoteColor
import local.peel.android.sync.Discovery
import local.peel.android.sync.FoundMac
import local.peel.android.sync.SyncError
import local.peel.android.sync.SyncManager
import local.peel.android.sync.SyncStatus

private sealed interface PairStep {
    data object Looking : PairStep
    data class Starting(val mac: FoundMac) : PairStep
    data class Code(val session: SyncManager.PairingSession) : PairStep
    data class Waiting(val session: SyncManager.PairingSession) : PairStep
    data object Done : PairStep
    data class Failed(val message: String) : PairStep
}

@Composable
fun SyncScreen(status: SyncStatus, onClose: () -> Unit) {
    BackHandler(onBack = onClose)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val paired = SyncManager.pairedMac

    Column(
        Modifier.fillMaxSize().background(Cream).statusBarsPadding().verticalScroll(rememberScrollState()).padding(horizontal = 22.dp),
    ) {
        IconButton(onClick = onClose, modifier = Modifier.padding(top = 4.dp)) {
            Icon(Icons.AutoMirrored.Rounded.ArrowBack, "Back", tint = Ink)
        }
        Text("Sync with your Mac", style = PeelType.title.copy(fontSize = 26.sp, fontWeight = FontWeight.ExtraBold))
        Spacer(Modifier.height(6.dp))
        Text(
            "Your notes travel straight between your phone and your Mac over your Wi‑Fi. No accounts, no cloud.",
            style = PeelType.small.copy(color = Ink.copy(alpha = 0.6f)),
        )
        Spacer(Modifier.height(14.dp))

        if (paired != null && status !is SyncStatus.NotPaired) {
            Card {
                Text("💻  ${paired.name}", style = PeelType.heading)
                Spacer(Modifier.height(4.dp))
                Text(
                    when (status) {
                        is SyncStatus.Synced -> if (status.at == 0L) "Paired ✨" else "Synced ${ago(status.at)}"
                        is SyncStatus.Away -> "🌙 Not on this Wi‑Fi right now. Your notes are safe here and will sync when you're home." +
                            (if (status.lastSync > 0) "\nLast synced ${ago(status.lastSync)}." else "")
                        is SyncStatus.Problem -> status.message
                        SyncStatus.Syncing -> "Syncing…"
                        SyncStatus.NotPaired -> ""
                    },
                    style = PeelType.body.copy(color = Ink.copy(alpha = 0.65f)),
                )
                Spacer(Modifier.height(14.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    PillButton("Sync now", NoteColor.Heart, Color.White) { scope.launch { SyncManager.syncNow() } }
                    PillButton("Forget this Mac", Cream, Ink) { scope.launch { SyncManager.unpair() } }
                }
            }
        } else {
            Pairing(context, onPaired = {})
        }
        Spacer(Modifier.height(40.dp))
    }
}

@Composable
private fun Pairing(context: android.content.Context, onPaired: () -> Unit) {
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf<PairStep>(PairStep.Looking) }
    val found = remember { mutableStateListOf<FoundMac>() }
    var address by remember { mutableStateOf("") }

    var slow by remember { mutableStateOf(false) }

    LaunchedEffect(step is PairStep.Looking) {
        if (step !is PairStep.Looking) return@LaunchedEffect
        slow = false
        // The Mac we saw last time shows up straight away, checked while Bonjour looks around.
        SyncManager.lastSeen?.let { seen ->
            launch {
                val hello = SyncManager.hello(seen.host, seen.port)
                if (hello != null && found.none { it.host == seen.host }) found.add(0, seen.copy(id = hello.macId, name = hello.name))
            }
        }
        launch { kotlinx.coroutines.delay(8_000); if (found.isEmpty()) slow = true }
        Discovery(context).macs().collect { mac ->
            if (found.none { it.host == mac.host && it.port == mac.port }) found += mac
        }
    }

    val unreachable = { name: String ->
        "Couldn't reach $name. Guest and school Wi‑Fi often stop devices from talking to each other. " +
            "Try your home Wi‑Fi or your phone's hotspot, or type the Mac's address below."
    }

    fun start(mac: FoundMac) {
        step = PairStep.Starting(mac)
        scope.launch {
            val hello = SyncManager.hello(mac.host, mac.port)
            step = when {
                hello == null -> PairStep.Failed(unreachable(mac.name))
                !hello.pairing -> PairStep.Failed("On your Mac: Peel Settings › Phone › turn on sync. Then tap Try again.")
                else -> try {
                    kotlinx.coroutines.withTimeout(15_000) { PairStep.Code(SyncManager.beginPairing(mac)) }
                } catch (e: kotlinx.coroutines.TimeoutCancellationException) {
                    PairStep.Failed(unreachable(mac.name))
                } catch (e: SyncError.NotPairing) {
                    PairStep.Failed("On your Mac: Peel Settings › Phone › turn on sync. Then tap Try again.")
                } catch (e: Exception) {
                    PairStep.Failed(unreachable(mac.name))
                }
            }
        }
    }

    when (val s = step) {
        PairStep.Looking -> {
            Card {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.size(18.dp), color = NoteColor.Heart, strokeWidth = 2.dp)
                    Gap(10.dp)
                    Text("Looking for Peel on your Wi‑Fi…", style = PeelType.body)
                }
                Spacer(Modifier.height(6.dp))
                Text(
                    if (slow) "Taking a while… Make sure Peel is open on your Mac with Settings › Phone › sync on, and that both are on the same Wi‑Fi. " +
                        "Guest and school networks often hide devices from each other; type the Mac's address below instead."
                    else "On your Mac: Peel Settings › Phone › turn on sync.",
                    style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)),
                )
                found.forEach { mac ->
                    Spacer(Modifier.height(10.dp))
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(NoteColor.BUTTER.paperC)
                            .clickable { start(mac) }.padding(14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("💻", fontSize = 22.sp)
                        Gap(10.dp)
                        Column(Modifier.weight(1f)) {
                            Text(mac.name, style = PeelType.body.copy(fontWeight = FontWeight.Bold))
                            Text("Tap to pair", style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f)))
                        }
                        Text("→", style = PeelType.heading.copy(color = NoteColor.Heart))
                    }
                }
            }
            Spacer(Modifier.height(16.dp))
            Card {
                Text("Can't see your Mac?", style = PeelType.body.copy(fontWeight = FontWeight.Bold))
                Text(
                    "Type the address shown in Peel's Phone settings, like 192.168.1.20:52814",
                    style = PeelType.small.copy(color = Ink.copy(alpha = 0.55f)),
                )
                Spacer(Modifier.height(8.dp))
                Row(verticalAlignment = Alignment.CenterVertically) {
                    BasicTextField(
                        address, { address = it.trim() }, singleLine = true,
                        textStyle = PeelType.body, cursorBrush = SolidColor(NoteColor.Heart),
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                        modifier = Modifier.weight(1f).clip(RoundedCornerShape(50)).background(Cream).padding(horizontal = 14.dp, vertical = 9.dp),
                    )
                    Gap(8.dp)
                    PillButton("Go", NoteColor.Heart, Color.White) {
                        val host = address.substringBeforeLast(':')
                        val port = address.substringAfterLast(':', "").toIntOrNull() ?: return@PillButton
                        scope.launch {
                            val hello = SyncManager.hello(host, port)
                            if (hello == null) step = PairStep.Failed(unreachable(address))
                            else start(FoundMac(hello.macId, hello.name, host, port))
                        }
                    }
                }
            }
        }
        is PairStep.Starting -> Card {
            Row(verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(Modifier.size(18.dp), color = NoteColor.Heart, strokeWidth = 2.dp)
                Gap(10.dp)
                Text("Saying hello to ${s.mac.name}…", style = PeelType.body)
            }
        }
        is PairStep.Code -> Card {
            Text("Does your Mac show this code?", style = PeelType.heading, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(14.dp))
            Text(
                s.session.code,
                style = PeelType.title.copy(fontSize = 44.sp, fontWeight = FontWeight.ExtraBold, letterSpacing = 4.sp, color = NoteColor.Heart),
                textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(14.dp))
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally)) {
                PillButton("Yes, pair", NoteColor.Heart, Color.White) {
                    step = PairStep.Waiting(s.session)
                    scope.launch {
                        step = try {
                            if (SyncManager.finishPairing(s.session)) PairStep.Done.also { onPaired() }
                            else PairStep.Failed("Pairing was cancelled on the Mac.")
                        } catch (e: Exception) {
                            PairStep.Failed("Lost touch with the Mac. Try again?")
                        }
                    }
                }
                PillButton("No", Cream, Ink) { step = PairStep.Failed("Not paired. If the codes didn't match, someone else may be on your Wi‑Fi.") }
            }
        }
        is PairStep.Waiting -> Card {
            Text("Now click Pair on your Mac 💻", style = PeelType.heading, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
            Spacer(Modifier.height(8.dp))
            Text(s.session.code, style = PeelType.title.copy(fontSize = 28.sp, color = NoteColor.Heart.copy(alpha = 0.6f)),
                textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        }
        PairStep.Done -> Card {
            Text("Paired! 🎉", style = PeelType.title, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
            Text("Your notes are on their way.", style = PeelType.body, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
        }
        is PairStep.Failed -> Card {
            Text(s.message, style = PeelType.body)
            Spacer(Modifier.height(12.dp))
            PillButton("Try again", NoteColor.Heart, Color.White) { found.clear(); step = PairStep.Looking }
        }
    }
}

@Composable
private fun Card(content: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(CardColor).glassEdge(RoundedCornerShape(22.dp)).padding(18.dp)) { content() }
}

@Composable
fun PillButton(label: String, background: Color, text: Color, onClick: () -> Unit) {
    Box(
        Modifier.clip(RoundedCornerShape(50)).background(background).clickable(onClick = onClick).padding(horizontal = 18.dp, vertical = 10.dp),
    ) { Text(label, style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = text, fontSize = 14.sp)) }
}

private fun ago(millis: Long): String {
    val minutes = (System.currentTimeMillis() - millis) / 60_000
    return when {
        minutes < 1 -> "just now"
        minutes < 60 -> "$minutes min ago"
        minutes < 60 * 24 -> "${minutes / 60} h ago"
        else -> "${minutes / (60 * 24)} days ago"
    }
}
