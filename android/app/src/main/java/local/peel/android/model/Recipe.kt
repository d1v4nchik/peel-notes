package local.peel.android.model

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * Recipes are ordinary Peel notes (so they read fine on the Mac too), written like:
 *
 *   Banana bread
 *   🍽 Serves 4
 *   ## Ingredients
 *   ☐ 250 g flour
 *   ☐ 3 ripe bananas
 *   ☐ ½ tsp cinnamon
 *   ## Steps
 *   1. Mash the bananas…
 *
 * The phone spots them, scales the amounts for more or fewer people, and lets you tick ingredients off.
 */
object Recipes {
    const val TAG = "recipe"
    val tagInfo = TagInfo(TAG, 1, "🍳")

    private val servesLine = Regex("""^\W*(?:serves|servings?|portions?|makes|for)\s*:?\s*(\d{1,3})\b.*""", RegexOption.IGNORE_CASE)
    private val ingredientsHeading = Regex("""^#{1,2}\s*\W*\s*ingredients?\b.*""", RegexOption.IGNORE_CASE)

    private const val FRACTIONS = "½⅓⅔¼¾⅛⅜⅝⅞"
    private val fractionValue = mapOf('½' to .5, '⅓' to 1.0 / 3, '⅔' to 2.0 / 3, '¼' to .25, '¾' to .75, '⅛' to .125, '⅜' to .375, '⅝' to .625, '⅞' to .875)

    private const val NUMBER = """(?:\d+(?:[.,]\d+)?\s*[$FRACTIONS]|\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?|[$FRACTIONS])"""
    private val units = listOf(
        "kg", "g", "mg", "ml", "cl", "dl", "l", "oz", "lbs", "lb",
        "cups", "cup", "tbsp", "tsp", "tablespoons", "tablespoon", "teaspoons", "teaspoon",
        "pinches", "pinch", "cloves", "clove", "cans", "can", "slices", "slice", "pcs", "pc", "handfuls", "handful",
    )
    private val amount = Regex("""^($NUMBER)(?:\s*[-–]\s*($NUMBER))?\s*(${units.joinToString("|")})?(?![\p{L}])""", RegexOption.IGNORE_CASE)

    fun isRecipe(note: Note): Boolean =
        note.tags.any { it.contains(TAG, ignoreCase = true) } ||
            note.text.lines().any { servesLine.matches(Markup.plain(it)) || ingredientsHeading.matches(it.trim()) }

    /** "Serves 4" → 4, and which line says it. */
    fun servings(text: String): Pair<Int, Int>? {
        text.lines().forEachIndexed { i, line ->
            if (i == 0) return@forEachIndexed
            servesLine.matchEntire(Markup.plain(line))?.let { return it.groupValues[1].toInt() to i }
        }
        return null
    }

    fun template(title: String = "") = listOf(
        title, "🍽 Serves 2", "## Ingredients", "☐ ", "## Steps", "1. ",
    ).joinToString("\n")

    /** Line indexes of the ingredients: list lines under an "Ingredients" heading (or every list line with an amount). */
    fun ingredientLines(text: String): List<Int> {
        val lines = text.lines()
        val start = lines.indexOfFirst { ingredientsHeading.matches(it.trim()) }
        if (start >= 0) {
            val result = mutableListOf<Int>()
            for (i in start + 1 until lines.size) {
                val info = Markup.line(lines[i])
                if (info.kind == LineKind.HEADING || info.kind == LineKind.SUBHEADING) break
                if (info.isList && info.content.isNotBlank()) result += i
            }
            return result
        }
        return lines.indices.filter { i ->
            val info = Markup.line(lines[i])
            info.isList && info.kind != LineKind.NUMBER && amount.containsMatchIn(info.content)
        }
    }

    fun parse(number: String): Double? {
        val s = number.trim().replace(',', '.')
        fractionValue[s.lastOrNull()]?.let { frac ->
            val whole = s.dropLast(1).trim()
            return (if (whole.isEmpty()) 0.0 else whole.toDoubleOrNull() ?: return null) + frac
        }
        if (' ' in s && '/' in s) {
            val (w, f) = s.split(Regex("\\s+"), 2)
            return (w.toDoubleOrNull() ?: return null) + (parse(f) ?: return null)
        }
        if ('/' in s) {
            val (a, b) = s.split('/')
            val d = b.toDoubleOrNull() ?: return null
            return if (d == 0.0) null else (a.toDoubleOrNull() ?: return null) / d
        }
        return s.toDoubleOrNull()
    }

    /** Scales the amount at the start of an ingredient ("250 g flour" ×1.5 → "375 g flour"). */
    fun scale(content: String, factor: Double): String {
        if (abs(factor - 1.0) < 1e-9) return content
        val m = amount.find(content) ?: return content
        val unit = m.groupValues[3]
        val low = parse(m.groupValues[1]) ?: return content
        val high = m.groupValues[2].takeIf { it.isNotEmpty() }?.let(::parse)
        val (lowText, newUnit) = format(low * factor, unit)
        val text = if (high != null) "$lowText–${format(high * factor, unit).first}" else lowText
        val unitText = if (newUnit.isEmpty()) "" else " $newUnit"
        val rest = content.substring(m.range.last + 1)
        return text + unitText + rest
    }

    private val metric = setOf("g", "kg", "mg", "ml", "l", "cl", "dl", "oz", "lb", "lbs")

    /** A friendly amount: grams round nicely and become kilos; spoons and cups use ½ ¼ ⅓. */
    fun format(value: Double, unit: String): Pair<String, String> {
        val u = unit.lowercase()
        var v = value
        var outUnit = unit
        if (u in metric) {
            if (u == "g" && v >= 1000) { v /= 1000; outUnit = "kg" }
            if (u == "ml" && v >= 1000) { v /= 1000; outUnit = "l" }
            if (u == "kg" && v < 1) { v *= 1000; outUnit = "g" }
            if (u == "l" && v < 1) { v *= 1000; outUnit = "ml" }
            val big = outUnit.lowercase() in setOf("g", "ml", "mg")
            val rounded = when {
                big && v >= 100 -> (v / 5).roundToInt() * 5.0
                big && v >= 10 -> v.roundToInt().toDouble()
                v >= 10 -> (v * 10).roundToInt() / 10.0
                else -> (v * 100).roundToInt() / 100.0
            }
            return trim(rounded) to outUnit
        }
        return fraction(v) to unit
    }

    private fun trim(v: Double): String {
        val s = if (v == floor(v)) v.toLong().toString() else "%.2f".format(java.util.Locale.US, v).trimEnd('0').trimEnd('.')
        return s
    }

    /** 1.5 → "1½", 0.33 → "⅓", 2.0 → "2". */
    fun fraction(v: Double): String {
        if (v <= 0) return "0"
        val whole = floor(v).toInt()
        val part = v - whole
        val choices = listOf(0.0 to "", 0.25 to "¼", 1.0 / 3 to "⅓", 0.5 to "½", 2.0 / 3 to "⅔", 0.75 to "¾", 1.0 to "")
        val (best, sign) = choices.minBy { abs(it.first - part) }
        val w = if (best == 1.0) whole + 1 else whole
        return when {
            sign.isEmpty() -> w.coerceAtLeast(if (v > 0) 1 else 0).toString()
            w == 0 -> sign
            else -> "$w$sign"
        }
    }

    /** The whole note with amounts (and the "Serves" line) scaled from `base` people to `people`. */
    fun scaledText(text: String, base: Int, people: Int): String {
        if (base <= 0 || base == people) return text
        val factor = people.toDouble() / base
        val lines = text.split("\n").toMutableList()
        servings(text)?.let { (_, i) -> lines[i] = lines[i].replaceFirst(Regex("""\d{1,3}"""), people.toString()) }
        for (i in ingredientLines(text)) {
            val info = Markup.line(lines[i])
            lines[i] = info.prefix + scale(info.content, factor)
        }
        return lines.joinToString("\n")
    }

    /** Ingredients you can pick from a list, with the unit they're usually measured in. */
    data class Pantry(val name: String, val emoji: String, val unit: String, val amount: Double)

    val pantry = listOf(
        Pantry("flour", "🌾", "g", 250.0), Pantry("sugar", "🍬", "g", 100.0), Pantry("butter", "🧈", "g", 100.0),
        Pantry("eggs", "🥚", "", 2.0), Pantry("milk", "🥛", "ml", 250.0), Pantry("water", "💧", "ml", 200.0),
        Pantry("salt", "🧂", "pinch", 1.0), Pantry("olive oil", "🫒", "tbsp", 2.0), Pantry("garlic", "🧄", "cloves", 2.0),
        Pantry("onion", "🧅", "", 1.0), Pantry("tomatoes", "🍅", "", 3.0), Pantry("potatoes", "🥔", "g", 500.0),
        Pantry("carrots", "🥕", "", 2.0), Pantry("rice", "🍚", "g", 200.0), Pantry("pasta", "🍝", "g", 250.0),
        Pantry("cheese", "🧀", "g", 100.0), Pantry("chicken", "🍗", "g", 400.0), Pantry("lemon", "🍋", "", 1.0),
        Pantry("honey", "🍯", "tbsp", 1.0), Pantry("vanilla extract", "🌼", "tsp", 1.0), Pantry("baking powder", "🧁", "tsp", 2.0),
        Pantry("cinnamon", "🤎", "tsp", 0.5), Pantry("bananas", "🍌", "", 3.0), Pantry("oats", "🥣", "g", 100.0),
        Pantry("yogurt", "🍦", "g", 150.0), Pantry("cream", "🥛", "ml", 200.0), Pantry("chocolate", "🍫", "g", 100.0),
        Pantry("strawberries", "🍓", "g", 200.0), Pantry("spinach", "🥬", "g", 100.0), Pantry("avocado", "🥑", "", 1.0),
        Pantry("basil", "🌿", "handful", 1.0), Pantry("pepper", "🌶", "pinch", 1.0), Pantry("mushrooms", "🍄", "g", 200.0),
        Pantry("bread", "🍞", "slices", 4.0), Pantry("coconut milk", "🥥", "ml", 400.0), Pantry("soy sauce", "🥢", "tbsp", 2.0),
    )

    val unitChoices = listOf("", "g", "kg", "ml", "l", "tsp", "tbsp", "cup", "pinch", "cloves", "slices", "handful", "oz", "lb")

    /** "☐ 250 g flour" */
    fun ingredientLine(amount: Double, unit: String, name: String): String {
        val number = if (unit.lowercase() in metric) trim(amount) else fraction(amount)
        return "☐ " + listOf(number, unit, name).filter { it.isNotBlank() }.joinToString(" ")
    }
}
