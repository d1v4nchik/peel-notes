package local.peel.android.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.peel.android.data.Store
import local.peel.android.model.Note
import local.peel.android.model.NoteColor
import local.peel.android.model.Recipes

/** How many people you're cooking for, remembered per recipe on this phone (the note's text keeps its own number). */
class RecipeState(private val context: Context, private val noteId: String) {
    private val prefs = context.getSharedPreferences("peel-recipes", Context.MODE_PRIVATE)
    var people by mutableIntStateOf(prefs.getInt(noteId, 0))
        private set
    var cooking by mutableStateOf(false)

    fun choosePeople(value: Int) {
        people = value.coerceIn(1, 99)
        prefs.edit().putInt(noteId, people).apply()
    }

    fun peopleFor(base: Int) = if (people > 0) people else base
}

/** The little card at the top of a recipe: servings, cook mode and "add ingredient". */
@Composable
fun RecipePanel(store: Store, note: Note, editor: EditorState, state: RecipeState) {
    val color = note.color
    val servings = Recipes.servings(note.text)
    val base = servings?.first ?: 0
    var picking by remember { mutableStateOf(false) }

    Column(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(18.dp))
            .background(color.stripC.copy(alpha = if (LocalLook.current.glass) 0.5f else 0.7f))
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("🍽", fontSize = 18.sp)
            Gap(8.dp)
            if (base > 0) {
                val people = state.peopleFor(base)
                Text("Cooking for", style = PeelType.small.copy(color = Ink.copy(alpha = 0.7f)))
                Gap(10.dp)
                Stepper("−", color) { state.choosePeople(people - 1) }
                Text(
                    "$people", style = PeelType.heading.copy(color = color.popC),
                    modifier = Modifier.width(40.dp), textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
                Stepper("+", color) { state.choosePeople(people + 1) }
                Spacer(Modifier.weight(1f))
                if (people != base) {
                    Text(
                        "reset", style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f)),
                        modifier = Modifier.clip(RoundedCornerShape(50)).clickable { state.choosePeople(base) }.padding(6.dp),
                    )
                }
            } else {
                Text(
                    "How many people does it serve? Tap to add",
                    style = PeelType.small.copy(color = Ink.copy(alpha = 0.7f)),
                    modifier = Modifier.weight(1f).clickable { editor.insertServings(2) },
                )
            }
        }
        if (base > 0 && state.peopleFor(base) != base) {
            Text(
                "Amounts are scaled from $base to ${state.peopleFor(base)}. Your note keeps the original.",
                style = PeelType.small.copy(fontSize = 11.5.sp, color = Ink.copy(alpha = 0.5f)),
            )
        }
        if (Recipes.ingredientLines(note.text).none { note.text.lines()[it].length > 3 }) {
            Text("Paste a recipe (any language) under the title and tap ✨ Process, or add ingredients one by one.",
                style = PeelType.small.copy(fontSize = 12.sp, color = Ink.copy(alpha = 0.55f)))
        }
        Row(Modifier.horizontalScroll(androidx.compose.foundation.rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            PanelButton(if (state.cooking) "✏️ Edit" else "👩‍🍳 Cook", color, on = state.cooking) { state.cooking = !state.cooking }
            // Paste a recipe in any language under the title, then tap Process.
            if (!state.cooking) PanelButton("✨ Process", color) {
                val text = editor.text
                val first = text.substringBefore('\n')
                val processed = if (first.length > 70) local.peel.android.model.RecipeImport.process("", text)
                else local.peel.android.model.RecipeImport.process(first, text.substringAfter('\n', ""))
                editor.load(processed)
                store.update(note.id) { it.withText(processed) }
            }
            PanelButton("🥕 Add ingredient", color) { picking = true }
            if (Recipes.ingredientLines(note.text).any { note.text.lines()[it].trimStart('\t').startsWith("☑") }) {
                PanelButton("↺ Untick all", color) {
                    store.update(note.id) { n ->
                        n.withText(n.text.lines().joinToString("\n") { line ->
                            val tabs = line.takeWhile { it == '\t' }
                            if (line.drop(tabs.length).startsWith("☑ ")) tabs + "☐ " + line.drop(tabs.length + 2) else line
                        })
                    }
                }
            }
        }
    }

    if (picking) {
        ModalBottomSheet(onDismissRequest = { picking = false }, containerColor = CreamSolid) {
            IngredientPicker(color) { line ->
                editor.insertIngredient(line)
                picking = false
            }
        }
    }
}

@Composable
private fun Stepper(label: String, color: NoteColor, onClick: () -> Unit) {
    Box(
        Modifier.size(30.dp).clip(RoundedCornerShape(50)).background(CardColor).clickable(onClick = onClick),
        contentAlignment = Alignment.Center,
    ) { Text(label, style = PeelType.heading.copy(fontSize = 18.sp, color = color.popC)) }
}

@Composable
private fun PanelButton(label: String, color: NoteColor, on: Boolean = false, onClick: () -> Unit) {
    Text(
        label,
        style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = if (on) Color.White else Ink),
        modifier = Modifier
            .clip(RoundedCornerShape(50))
            .background(if (on) color.popC else CardColor)
            .clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 7.dp),
    )
}

/** Pick an ingredient from the pantry (or type your own), set how much, done. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun IngredientPicker(color: NoteColor, onAdd: (String) -> Unit) {
    var query by remember { mutableStateOf("") }
    var chosen by remember { mutableStateOf<Recipes.Pantry?>(null) }
    var amount by remember { mutableDoubleStateOf(1.0) }
    var unit by remember { mutableStateOf("") }
    var amountText by remember { mutableStateOf("1") }

    fun choose(p: Recipes.Pantry) {
        chosen = p; amount = p.amount; unit = p.unit; amountText = Recipes.format(p.amount, p.unit).first
    }

    Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 28.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("Add an ingredient 🥕", style = PeelType.heading)
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(CardColor).padding(horizontal = 14.dp, vertical = 10.dp),
        ) {
            BasicTextField(
                chosen?.name ?: query,
                { query = it; chosen = null },
                singleLine = true,
                textStyle = PeelType.body.copy(color = Ink),
                cursorBrush = SolidColor(NoteColor.Heart),
                modifier = Modifier.weight(1f),
                decorationBox = { inner ->
                    Box { if (query.isEmpty() && chosen == null) Text("Search or type your own…", style = PeelType.body.copy(color = Ink.copy(alpha = 0.4f))); inner() }
                },
            )
        }

        val matches = Recipes.pantry.filter { query.isBlank() || it.name.contains(query.trim(), ignoreCase = true) }
        if (chosen == null) {
            FlowRow(horizontalArrangement = Arrangement.spacedBy(7.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
                matches.take(24).forEach { p ->
                    Text(
                        "${p.emoji} ${p.name}",
                        style = PeelType.small.copy(fontWeight = FontWeight.SemiBold, color = Ink),
                        modifier = Modifier.clip(RoundedCornerShape(50)).background(color.paperC).clickable { choose(p) }
                            .padding(horizontal = 11.dp, vertical = 6.dp),
                    )
                }
                if (query.isNotBlank() && matches.none { it.name.equals(query.trim(), true) }) {
                    Text(
                        "＋ “${query.trim()}”",
                        style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = Color.White),
                        modifier = Modifier.clip(RoundedCornerShape(50)).background(NoteColor.Heart)
                            .clickable { choose(Recipes.Pantry(query.trim(), "", "", 1.0)) }.padding(horizontal = 11.dp, vertical = 6.dp),
                    )
                }
            }
        }

        chosen?.let { p ->
            // How much.
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                val step = when (unit) { "g", "ml" -> if (amount >= 100) 50.0 else 10.0; "kg", "l" -> 0.25; "" -> 1.0; else -> 0.5 }
                Stepper("−", color) {
                    amount = (amount - step).coerceAtLeast(step); amountText = Recipes.format(amount, unit).first
                }
                BasicTextField(
                    amountText,
                    { t -> amountText = t; Recipes.parse(t)?.let { amount = it } },
                    singleLine = true,
                    textStyle = PeelType.heading.copy(color = color.popC, textAlign = androidx.compose.ui.text.style.TextAlign.Center),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    cursorBrush = SolidColor(color.popC),
                    modifier = Modifier.width(80.dp).clip(RoundedCornerShape(12.dp)).background(CardColor).padding(vertical = 6.dp),
                )
                Stepper("+", color) { amount += step; amountText = Recipes.format(amount, unit).first }
                Text(p.emoji, fontSize = 22.sp)
            }
            // Unit.
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Recipes.unitChoices.forEach { u ->
                    val on = unit == u
                    Text(
                        u.ifEmpty { "×" },
                        style = PeelType.small.copy(fontWeight = FontWeight.Bold, color = if (on) Color.White else Ink),
                        modifier = Modifier.clip(RoundedCornerShape(50)).background(if (on) color.popC else CardColor)
                            .clickable { unit = u }.padding(horizontal = 12.dp, vertical = 6.dp),
                    )
                }
            }
            val line = Recipes.ingredientLine(amount, unit, p.name)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(line.removePrefix("☐ "), style = PeelType.body.copy(color = Ink.copy(alpha = 0.7f)), modifier = Modifier.weight(1f))
                PillButton("Add", NoteColor.Heart, Color.White) { onAdd(line) }
            }
            Text(
                "← pick something else", style = PeelType.small.copy(color = Ink.copy(alpha = 0.5f)),
                modifier = Modifier.clip(RoundedCornerShape(50)).clickable { chosen = null; query = "" }.padding(4.dp),
            )
        }
    }
}

/** Remembers the recipe state for a note screen. */
@Composable
fun rememberRecipeState(noteId: String): RecipeState {
    val context = LocalContext.current
    return remember(noteId) { RecipeState(context, noteId) }
}
