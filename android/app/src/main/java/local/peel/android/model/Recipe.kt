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

    /** "Serves 4", "Für 4 Personen", "4 porciones", "Pour 6 personnes", "2人分"… */
    private const val SERVES =
        """(?:(?:serves|servings?|portions?|makes|for|für|fuer|pour|para|per|voor|för|na|на|dla)\s*:?\s*(\d{1,3})\b|(\d{1,3})\s*(?:servings?|portions?|people|persons?|personen|portionen|porciones|personas|raciones|personnes|persone|porzioni|porções|pessoas|porties|osób|porcje|порци[йия]|персон|kişilik|人分|人前|인분))"""
    private val servesLine = Regex("""^\W*$SERVES.*""", RegexOption.IGNORE_CASE)
    private val servesAnywhere = Regex(SERVES, RegexOption.IGNORE_CASE)
    private val ingredientsHeading = Regex("""^#{1,2}\s*\W*\s*.*""")

    private fun isIngredientsHeading(line: String) = ingredientsHeading.matches(line.trim()) && RecipeImport.isIngredientHeader(line.trim().trimStart('#').trim())

    fun servesIn(text: String): Int? = servesAnywhere.find(text)?.let { (it.groupValues[1].ifEmpty { it.groupValues[2] }).toIntOrNull() }

    private const val FRACTIONS = "½⅓⅔¼¾⅛⅜⅝⅞"
    private val fractionValue = mapOf('½' to .5, '⅓' to 1.0 / 3, '⅔' to 2.0 / 3, '¼' to .25, '¾' to .75, '⅛' to .125, '⅜' to .375, '⅝' to .625, '⅞' to .875)

    private const val NUMBER = """(?:\d+(?:[.,]\d+)?\s*[$FRACTIONS]|\d+\s+\d+/\d+|\d+/\d+|\d+(?:[.,]\d+)?|[$FRACTIONS])"""
    private val units = listOf(
        "kg", "g", "mg", "ml", "cl", "dl", "l", "oz", "lbs", "lb",
        "cups", "cup", "tbsp", "tsp", "tablespoons", "tablespoon", "teaspoons", "teaspoon",
        "pinches", "pinch", "cloves", "clove", "cans", "can", "slices", "slice", "pcs", "pc", "handfuls", "handful",
        // Other languages (German, Spanish, French, Italian, Portuguese, Dutch, Polish, Russian, Swedish…)
        "el", "tl", "prise", "prisen", "stk", "stück", "becher", "bund", "zehe", "zehen", "tasse", "tassen",
        "cdas", "cda", "cdtas", "cdta", "tazas", "taza", "pizca", "dientes", "diente", "vaso",
        "c.à.s", "càs", "c.à.c", "càc", "cuillères", "cuillère", "pincée", "gousses", "gousse", "verre",
        "cucchiai", "cucchiaio", "cucchiaini", "cucchiaino", "pizzico", "spicchi", "spicchio", "bicchiere",
        "colheres", "colher", "xícaras", "xícara", "pitada", "dentes", "dente",
        "eetlepels", "eetlepel", "theelepels", "theelepel", "snufje", "teentjes", "teentje",
        "łyżki", "łyżka", "łyżeczki", "łyżeczka", "szklanki", "szklanka", "szczypta", "ząbki", "ząbek",
        "ст.л.", "ч.л.", "ст. л.", "ч. л.", "стакана", "стакан", "щепотка", "зубчика", "зубчик", "г", "кг", "мл", "л",
        "msk", "tsk", "krm",
    ).sortedByDescending { it.length }
    private val amount = Regex("""^($NUMBER)(?:\s*[-–]\s*($NUMBER))?\s*(${units.joinToString("|") { Regex.escape(it) }})?(?![\p{L}])""", RegexOption.IGNORE_CASE)

    fun isRecipe(note: Note): Boolean = note.memo("isRecipe") {
        note.tags.any { it.contains(TAG, ignoreCase = true) } ||
            note.text.lines().drop(1).any { servesLine.matches(Markup.plain(it)) || isIngredientsHeading(it) }
    }

    /** "Serves 4" → 4, and which line says it. */
    fun servings(text: String): Pair<Int, Int>? {
        text.lines().forEachIndexed { i, line ->
            if (i == 0) return@forEachIndexed
            servesLine.matchEntire(Markup.plain(line))?.let { m -> (m.groupValues[1].ifEmpty { m.groupValues[2] }).toIntOrNull()?.let { return it to i } }
        }
        return null
    }

    /** A little picture for an ingredient, in most languages ("flour", "Mehl", "harina", "farine", "мука"…). */
    fun iconFor(ingredient: String): String? {
        val t = " " + ingredient.lowercase() + " "
        return ingredientIcons.firstOrNull { (_, words) -> words.any { w -> t.contains(w) } }?.first
    }

    private val ingredientIcons: List<Pair<String, List<String>>> = listOf(
        "🥚" to listOf("egg", " ei ", "eier", "huevo", "œuf", "oeuf", "uova", "uovo", "ovo", "jaj", "яйц", "ägg", "yumurta", "卵", "鸡蛋", "계란"),
        "🧈" to listOf("butter", "mantequilla", "beurre", "burro", "manteiga", "boter", "masło", "масл", "smör", "tereyağ", "バター"),
        "🥛" to listOf("milk", "milch", "leche", "lait", "latte", "leite", "melk", "mleko", "молок", "mjölk", "süt", "牛乳", "牛奶", "우유"),
        "🧀" to listOf("cheese", "käse", "queso", "fromage", "parmesan", "mozzarella", "formaggio", "queijo", "kaas", "ser ", "сыр", "ost ", "peynir", "チーズ", "feta", "cheddar"),
        "🍦" to listOf("yogurt", "yoghurt", "joghurt", "yaourt", "iogurte", "jogurt", "йогурт", "quark", "skyr"),
        "🫗" to listOf("cream", "sahne", "nata", "crème", "creme", "panna", "natas", "room", "śmietan", "сливк", "grädde"),
        "🌾" to listOf("flour", "mehl", "harina", "farine", "farina", "farinha", "bloem", "mąk", "мук", "mjöl", "un ", "小麦粉", "面粉", "밀가루"),
        "🍬" to listOf("sugar", "zucker", "azúcar", "azucar", "sucre", "zucchero", "açúcar", "suiker", "cukier", "сахар", "socker", "şeker", "砂糖", "糖"),
        "🧂" to listOf("salt", "salz", " sal ", "sel ", "sale ", "zout", "sól", "соль", "tuz", "塩", "盐"),
        "🌶" to listOf("pepper", "pfeffer", "pimienta", "poivre", "pepe ", "pimenta", "peper", "pieprz", "перец", "chili", "paprika", "biber"),
        "🫒" to listOf("olive oil", "olivenöl", "aceite", "huile", "olio", "azeite", "olie", "oliwa", "оливков", "olja", "zeytinyağ", " oil", "öl "),
        "🧄" to listOf("garlic", "knoblauch", " ajo", " ail", "aglio", " alho", "knoflook", "czosn", "чеснок", "vitlök", "sarımsak", "にんにく", "大蒜", "마늘"),
        "🧅" to listOf("onion", "zwiebel", "cebolla", "oignon", "cipoll", "cebola", "ui ", "uien", "cebul", "лук", "lök", "soğan", "玉ねぎ", "洋葱", "양파", "shallot", "schalotte"),
        "🍅" to listOf("tomato", "tomate", "pomodor", "tomaat", "pomidor", "помидор", "томат", "tomat", "domates", "トマト", "番茄"),
        "🥔" to listOf("potato", "kartoffel", "patata", "papa ", "pomme de terre", "batata", "aardappel", "ziemniak", "картоф", "potatis", "patates", "じゃがいも", "土豆"),
        "🥕" to listOf("carrot", "karotte", "möhre", "zanahoria", "carotte", "carota", "cenoura", "wortel", "marchew", "морков", "morot", "havuç", "にんじん", "胡萝卜"),
        "🍚" to listOf("rice", "reis", "arroz", " riz", "riso", "rijst", "ryż", "рис", " ris", "pirinç", "米", "ご飯"),
        "🍝" to listOf("pasta", "spaghetti", "penne", "noodle", "nudel", "fideo", "nouille", "macarr", "makaron", "макарон", "lasagn", "麺", "面条"),
        "🍞" to listOf("bread", "brot", " pan ", " pain", " pane", " pão", "brood", "chleb", "хлеб", "bröd", "ekmek", "toast", "パン"),
        "🍗" to listOf("chicken", "hähnchen", "huhn", "pollo", "poulet", "frango", "kip ", "kurczak", "курин", "курица", "kyckling", "tavuk", "鶏", "鸡"),
        "🥩" to listOf("beef", "rind", "ternera", "carne", "bœuf", "boeuf", "manzo", "rundvlees", "wołow", "говяд", "nötkött", "steak", "mince", "hackfleisch", "pork", "schwein", "cerdo", "porc", "maiale", "porco"),
        "🥓" to listOf("bacon", "speck", "tocino", "lardons", "pancetta", "boczek", "бекон"),
        "🐟" to listOf("fish", "fisch", "pescado", "poisson", "pesce", "peixe", "vis ", "ryb", "рыб", "fisk", "balık", "salmon", "lachs", "salmón", "saumon", "salmone", "tuna", "thunfisch", "atún", "thon", "tonno"),
        "🦐" to listOf("shrimp", "prawn", "garnele", "gamba", "crevette", "gamber", "camarão", "garnaal", "krewet", "креветк", "räkor"),
        "🍋" to listOf("lemon", "zitrone", "limón", "limon", "citron", "limone", "limão", "citroen", "cytryn", "лимон", "lime", "limette"),
        "🍌" to listOf("banana", "banane", "plátano", "banaan", "banan", "банан", "muz "),
        "🍎" to listOf("apple", "apfel", "manzana", "pomme", "mela ", "maçã", "appel", "jabłk", "яблок", "äpple", "elma"),
        "🍓" to listOf("strawberr", "erdbeer", "fresa", "fraise", "fragol", "morango", "aardbei", "truskaw", "клубник", "jordgubb", "çilek", "いちご"),
        "🫐" to listOf("blueberr", "heidelbeer", "blaubeer", "arándano", "myrtille", "mirtill", "mirtilo", "bosbes", "borówk", "черник", "blåbär"),
        "🍫" to listOf("chocolate", "schokolade", "chocolat", "cioccolat", "chocola", "czekolad", "шоколад", "choklad", "çikolata", "cocoa", "kakao", "cacao"),
        "🍯" to listOf("honey", "honig", "miel", "miele", " mel ", "honing", "miód", "мёд", "мед ", "honung", "bal "),
        "🌼" to listOf("vanilla", "vanille", "vainilla", "vaniglia", "baunilha", "wanili", "ванил", "vanilj"),
        "🤎" to listOf("cinnamon", "zimt", "canela", "cannelle", "cannella", "kaneel", "cynamon", "корица", "kanel", "tarçın"),
        "🧁" to listOf("baking powder", "backpulver", "levadura", "levure", "lievito", "fermento", "bakpoeder", "proszek do pieczenia", "разрыхлит", "bakpulver", "baking soda", "natron"),
        "🌿" to listOf("basil", "basilikum", "albahaca", "basilic", "basilico", "manjericão", "parsley", "petersilie", "perejil", "persil", "prezzemolo", "salsa ", "herb", "kräuter", "hierba", "coriander", "cilantro", "mint", "minze", "dill", "thyme", "thymian", "rosemary", "rosmarin", "oregano"),
        "🥬" to listOf("spinach", "spinat", "espinaca", "épinard", "spinaci", "espinafre", "spinazie", "szpinak", "шпинат", "lettuce", "salat", "lechuga", "laitue", "lattuga", "kale", "cabbage", "kohl"),
        "🍄" to listOf("mushroom", "pilz", "champignon", "seta", "hongo", "fungh", "cogumelo", "paddenstoel", "grzyb", "гриб", "svamp"),
        "🥑" to listOf("avocado", "aguacate", "avocat", "abacate", "awokado", "авокадо"),
        "🌽" to listOf("corn", "mais", "maíz", "maïs", "milho", "kukurydz", "кукуруз", "majs"),
        "🫘" to listOf("bean", "bohne", "frijol", "judía", "haricot", "fagiol", "feijão", "boon", "fasol", "фасол", "bönor", "lentil", "linse", "lenteja", "lentille", "chickpea", "kichererbse", "garbanzo", "pois chiche", "ceci"),
        "🥜" to listOf("peanut", "erdnuss", "cacahuete", "maní", "cacahuète", "arachid", "amendoim", "pinda", "orzeszk", "арахис", "nut", "nuss", "nuez", "noix", "noce", "almond", "mandel", "almendra", "amande", "mandorl"),
        "🥣" to listOf("oat", "hafer", "avena", "avoine", "aveia", "haver", "owsian", "овсян", "havre", "yulaf"),
        "🥥" to listOf("coconut", "kokos", "coco", "cocco", "кокос"),
        "🍷" to listOf("wine", "wein", "vino", " vin ", "vinho", "wijn", "wino", "вин", "şarap"),
        "💧" to listOf("water", "wasser", "agua", " eau", "acqua", "água", "woda", "вод", "vatten", "su "),
        "🥢" to listOf("soy sauce", "sojasauce", "soja", "salsa de soya", "sauce soja", "salsa di soia", "molho de soja", "sojasaus", "соев", "醤油", "酱油"),
        "🫚" to listOf("ginger", "ingwer", "jengibre", "gingembre", "zenzero", "gengibre", "gember", "imbir", "имбир", "生姜", "姜"),
        "🍁" to listOf("maple", "ahorn", "arce", "érable", "acero"),
    )

    fun template(title: String = "") = listOf(
        title, "🍽 Serves 2", "## Ingredients", "☐ ", "## Steps", "1. ",
    ).joinToString("\n")

    /** Line indexes of the ingredients: list lines under an "Ingredients" heading (or every list line with an amount). */
    fun ingredientLines(text: String): List<Int> {
        val lines = text.lines()
        val start = lines.indexOfFirst { isIngredientsHeading(it) }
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

// MARK: - Turning other things into recipes

object RecipeImport {
    /**
     * From a recipe web page's schema.org data (almost every recipe site has it):
     * name, servings, times, ingredients and steps.
     */
    fun fromSchema(recipe: kotlinx.serialization.json.JsonObject): String? {
        fun str(key: String) = recipe[key]?.let(::text)?.takeIf { it.isNotBlank() }
        val name = str("name") ?: return null
        val ingredients = list(recipe["recipeIngredient"] ?: recipe["ingredients"]).map(::clean).filter { it.isNotBlank() }
        if (ingredients.isEmpty()) return null
        val lines = mutableListOf(name)
        servingsOf(recipe["recipeYield"])?.let { lines += "🍽 Serves $it" }
        (str("totalTime") ?: str("cookTime"))?.let(::duration)?.let { lines += "⏱ $it" }
        lines += "## Ingredients"
        ingredients.forEach { lines += "☐ $it" }
        val steps = steps(recipe["recipeInstructions"])
        if (steps.isNotEmpty()) {
            lines += "## Steps"
            var n = 0
            for ((section, step) in steps) {
                if (section != null) { lines += "**$section**"; n = 0 }
                if (step != null) lines += "${++n}. $step"
            }
        }
        return lines.joinToString("\n")
    }

    /** Finds the Recipe in a page's JSON-LD blocks (they nest it in arrays and @graph lists). */
    fun findRecipe(element: kotlinx.serialization.json.JsonElement): kotlinx.serialization.json.JsonObject? = when (element) {
        is kotlinx.serialization.json.JsonArray -> element.firstNotNullOfOrNull(::findRecipe)
        is kotlinx.serialization.json.JsonObject -> {
            val type = element["@type"]
            val types = when (type) {
                is kotlinx.serialization.json.JsonArray -> type.mapNotNull { it.stringOrNull() }
                null -> emptyList()
                else -> listOfNotNull(type.stringOrNull())
            }
            if (types.any { it.equals("Recipe", true) }) element
            else (element["@graph"] ?: element["mainEntity"])?.let(::findRecipe)
        }
        else -> null
    }

    /**
     * From free text, like an Instagram caption or a YouTube description:
     * finds the ingredient list (and the method, if there is one). Returns null if it isn't a recipe.
     */
    fun fromText(title: String, raw: String): String? {
        val lines = splitLines(raw)
        if (lines.isEmpty()) return null
        val ingHead = lines.indexOfFirst { isHeader(it, ingredientWords) }
        val stepHead = lines.indexOfFirst { isHeader(it, stepWords) }
        val ingredients = mutableListOf<String>()
        val steps = mutableListOf<String>()

        if (ingHead >= 0) {
            val end = if (stepHead > ingHead) stepHead else lines.size
            for (line in lines.subList(ingHead + 1, end)) {
                if (isHeader(line, stepWords)) break
                if (stepHead < 0 && line.length > 90) steps += line else if (!isHeader(line, otherWords)) ingredients += line
            }
            if (stepHead > ingHead) lines.drop(stepHead + 1).filterNot { isHeader(it, otherWords) }.forEach { steps += it }
        } else {
            var inList = false
            for ((i, line) in lines.withIndex()) {
                if (i == 0 && line.equals(title, true)) continue
                when {
                    looksLikeIngredient(line) -> { ingredients += line; inList = true }
                    inList && (looksLikeStep(line) || line.trim().split(Regex("""\s+""")).size >= 5) -> steps += line
                }
            }
        }
        val cleanIngredients = ingredients.map(::cleanBullet).filter { it.isNotBlank() && it.length <= 120 }
        if (cleanIngredients.size < 3) return null

        val out = mutableListOf(title.ifBlank { "Recipe" })
        Recipes.servesIn(raw)?.let { out += "🍽 Serves $it" }
        out += "## Ingredients"
        cleanIngredients.forEach { out += "☐ $it" }
        val cleanSteps = steps.map(::cleanStep).filter { it.isNotBlank() && !it.startsWith("#") }
        if (cleanSteps.isNotEmpty()) {
            out += "## Steps"
            cleanSteps.forEachIndexed { i, s -> out += "${i + 1}. $s" }
        }
        return out.joinToString("\n")
    }

    /** Is this note already shaped like a recipe, or can it be? Returns the recipe text. */
    fun convertNote(note: Note): String = process(note.title, note.text.substringAfter('\n', ""))

    /**
     * Always turns a blob of recipe text into a Peel recipe: the careful reading first, and if that can't find
     * a clear ingredient list, every line with an amount becomes an ingredient and the rest become the steps.
     */
    fun process(title: String, blob: String): String {
        val name = title.ifBlank { splitLines(blob).firstOrNull()?.take(60) ?: "Recipe" }
        fromText(name, blob)?.let { return it }
        val lines = splitLines(blob).filterNot { it.equals(name, true) || isHeader(it, ingredientWords) || isHeader(it, stepWords) }
        val ingredients = lines.filter { looksLikeIngredient(it) }.map(::cleanBullet)
        val steps = lines.filterNot { looksLikeIngredient(it) }.map(::cleanStep).filter { it.isNotBlank() && Recipes.servesIn(it) == null }
        val out = mutableListOf(name)
        Recipes.servesIn(blob)?.let { out += "🍽 Serves $it" } ?: run { out += "🍽 Serves 2" }
        out += "## Ingredients"
        if (ingredients.isEmpty()) out += "☐ " else ingredients.forEach { out += "☐ $it" }
        out += "## Steps"
        if (steps.isEmpty()) out += "1. " else steps.forEachIndexed { i, st -> out += "${i + 1}. $st" }
        return out.joinToString("\n")
    }

    fun isIngredientHeader(line: String) = isHeader(line, ingredientWords)

    // MARK: helpers

    private val ingredientWords = listOf(
        "ingredients", "ingredient", "you'll need", "you’ll need", "you will need", "what you need", "shopping list",
        "zutaten", "ingredientes", "ingrédients", "ingredienti", "ingrediënten", "ingredienser", "składniki", "suroviny",
        "ингредиенты", "інгредієнти", "malzemeler", "材料", "食材", "재료", "ainekset", "ingredienser:",
    )
    private val stepWords = listOf(
        "method", "instructions", "instruction", "directions", "steps", "preparation", "how to make", "how to", "recipe:",
        "zubereitung", "anleitung", "preparación", "elaboración", "pasos", "préparation", "étapes", "preparazione", "procedimento",
        "modo de preparo", "modo de preparação", "preparo", "bereiding", "werkwijze", "gör så här", "tillagning", "przygotowanie",
        "postup", "приготовление", "способ приготовления", "приготування", "yapılışı", "hazırlanışı", "作り方", "做法", "步骤", "만드는 법", "조리법",
    )
    private val otherWords = listOf("notes", "tips", "nutrition", "equipment", "follow", "#", "tipps", "consejos", "astuces", "consigli")

    internal fun isHeader(line: String, words: List<String>): Boolean {
        val l = line.lowercase().trim().trimStart { !it.isLetter() }.trimEnd(':', ' ', '.', '!')
        return l.length <= 40 && words.any { l == it || l.startsWith("$it ") || l.startsWith("$it:") || (it == "#" && line.trim().startsWith("#")) }
    }

    private val quantity = Regex("""^(\d|[½¼¾⅓⅔⅛]|a |an |one |two |three |four |half |pinch|handful|dash|splash|some |ein |eine |etwas |un |une |una |uno |unos |une pincée|eine prise|una pizca|un pizzico|uma pitada|щепотка )""", RegexOption.IGNORE_CASE)

    private fun looksLikeIngredient(line: String): Boolean {
        val c = cleanBullet(line)
        val bulleted = line.trimStart().firstOrNull()?.let { !it.isLetterOrDigit() } == true
        return c.length in 2..80 && !looksLikeStep(line) && (quantity.containsMatchIn(c) || (bulleted && c.split(' ').size <= 8))
    }

    private fun looksLikeStep(line: String) = Regex("""^\s*(?:step\s*\d+|\d{1,2}[.)]\s)""", RegexOption.IGNORE_CASE).containsMatchIn(line)

    /** Captions often arrive as one long line with • or – between items; split those back up. */
    internal fun splitLines(raw: String): List<String> {
        var text = raw.replace("\r", "").replace("\\n", "\n")
        if (text.count { it == '\n' } < 3) {
            // "Ingredients: • 200g butter • 1 egg. Method: Cream…" all on one line.
            val words = (ingredientWords + stepWords).filter { it != "recipe:" }.sortedByDescending { it.length }.joinToString("|") { Regex.escape(it) }
            text = text.replace(Regex("""(?i)(?:^|[.,;!]?\s+)($words)(\s*\([^)]{0,40}\))?\s*[:：]\s*"""), "\n$1$2:\n")
                .replace(Regex("""\s*(?=[•▪️◦✔️✅🔸🔹➡️👉]\s)"""), "\n").replace(Regex("""\s[-–]\s(?=\d)"""), "\n")
        }
        return text.split("\n").map { it.trim() }.filter { it.isNotEmpty() }
    }

    private fun cleanBullet(line: String): String =
        line.trim().replace(Regex("""^[\p{So}\p{Sk}\p{Pd}•▪◦·*✔✅☐☑️‍\s]+"""), "").trim()

    private fun cleanStep(line: String): String =
        cleanBullet(line).replace(Regex("""^(?:step\s*\d+\s*[:.)-]?|\d{1,2}[.)])\s*""", RegexOption.IGNORE_CASE), "").trim()

    private fun text(e: kotlinx.serialization.json.JsonElement): String = when (e) {
        is kotlinx.serialization.json.JsonPrimitive -> clean(e.content)
        is kotlinx.serialization.json.JsonArray -> e.joinToString(" ") { text(it) }
        is kotlinx.serialization.json.JsonObject -> e["text"]?.let(::text) ?: e["name"]?.let(::text) ?: ""
    }

    private fun list(e: kotlinx.serialization.json.JsonElement?): List<String> = when (e) {
        null -> emptyList()
        is kotlinx.serialization.json.JsonArray -> e.map(::text)
        else -> text(e).split("\n")
    }

    private fun steps(e: kotlinx.serialization.json.JsonElement?): List<Pair<String?, String?>> = when (e) {
        null -> emptyList()
        is kotlinx.serialization.json.JsonPrimitive -> text(e).split(Regex("""\n+|(?<=\.)\s+(?=[A-Z])""")).map { it.trim() }.filter { it.length > 2 }.map { null to it }
        is kotlinx.serialization.json.JsonArray -> e.flatMap { steps(it) }
        is kotlinx.serialization.json.JsonObject -> {
            val items = e["itemListElement"]
            if (items != null) listOf((e["name"]?.let(::text) ?: "") to null).filter { it.first.isNotBlank() } + steps(items)
            else listOfNotNull(text(e).takeIf { it.isNotBlank() }?.let { null to it })
        }
    }

    private fun servingsOf(e: kotlinx.serialization.json.JsonElement?): Int? {
        val s = when (e) {
            null -> return null
            is kotlinx.serialization.json.JsonArray -> e.joinToString(" ") { text(it) }
            else -> text(e)
        }
        return Regex("""\d{1,3}""").find(s)?.value?.toIntOrNull()?.takeIf { it in 1..100 }
    }

    /** "PT1H30M" → "1 h 30 min". */
    fun duration(iso: String): String? {
        val m = Regex("""P(?:(\d+)D)?T?(?:(\d+)H)?(?:(\d+)M)?""").matchEntire(iso.trim()) ?: return null
        val d = m.groupValues[1].toIntOrNull() ?: 0
        val h = (m.groupValues[2].toIntOrNull() ?: 0) + d * 24
        val min = m.groupValues[3].toIntOrNull() ?: 0
        if (h == 0 && min == 0) return null
        return listOfNotNull(h.takeIf { it > 0 }?.let { "$it h" }, min.takeIf { it > 0 }?.let { "$it min" }).joinToString(" ")
    }

    /** Strips HTML tags and entities that recipe sites leave in their data. */
    fun clean(s: String): String {
        var t = s.replace(Regex("""<[^>]+>"""), " ")
        val named = mapOf("amp" to "&", "quot" to "\"", "apos" to "'", "#39" to "'", "nbsp" to " ", "lt" to "<", "gt" to ">",
            "frac12" to "½", "frac14" to "¼", "frac34" to "¾", "deg" to "°", "ndash" to "–", "mdash" to "—", "rsquo" to "’", "lsquo" to "‘",
            "rdquo" to "”", "ldquo" to "“", "hellip" to "…", "eacute" to "é", "egrave" to "è", "uuml" to "ü", "ouml" to "ö", "auml" to "ä")
        t = Regex("""&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z0-9]+);""").replace(t) { m ->
            val code = m.groupValues[1]
            when {
                code.startsWith("#x") -> code.drop(2).toIntOrNull(16)?.let { String(Character.toChars(it)) } ?: m.value
                code.startsWith("#") && code != "#39" -> code.drop(1).toIntOrNull()?.let { String(Character.toChars(it)) } ?: m.value
                else -> named[code] ?: m.value
            }
        }
        return t.replace(Regex("""\s+"""), " ").trim()
    }
}
