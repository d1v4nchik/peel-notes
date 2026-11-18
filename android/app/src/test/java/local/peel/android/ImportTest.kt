package local.peel.android

import kotlinx.serialization.json.Json
import local.peel.android.model.Embed
import local.peel.android.model.RecipeImport
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ImportTest {
    @Test fun captionWithHeadings() {
        val caption = """
            Creamy tomato pasta 🍝 serves 2
            Ingredients:
            • 200g pasta
            • 1 tin chopped tomatoes
            • 2 cloves garlic
            • 100 ml cream
            Method:
            1. Boil the pasta.
            2. Fry the garlic, add tomatoes and cream.
            3. Toss together.
            #pasta #dinner
        """.trimIndent()
        val out = RecipeImport.fromText("Creamy tomato pasta", caption)!!
        assertEquals(
            "Creamy tomato pasta\n🍽 Serves 2\n## Ingredients\n☐ 200g pasta\n☐ 1 tin chopped tomatoes\n☐ 2 cloves garlic\n☐ 100 ml cream\n" +
                "## Steps\n1. Boil the pasta.\n2. Fry the garlic, add tomatoes and cream.\n3. Toss together.",
            out,
        )
    }

    @Test fun captionWithoutHeadings() {
        val caption = "Easy pancakes!\n🥚 2 eggs\n🥛 250 ml milk\n🌾 125 g flour\n🧂 pinch of salt\nWhisk everything together and fry in a hot pan until golden."
        val out = RecipeImport.fromText("Easy pancakes", caption)!!
        assertTrue(out, out.contains("☐ 2 eggs\n☐ 250 ml milk\n☐ 125 g flour\n☐ pinch of salt"))
        assertTrue(out, out.contains("## Steps\n1. Whisk everything together"))
    }

    @Test fun oneLineRecipe() {
        val text = "Grandmas cookies serves 4. Ingredients: • 200g butter • 150g sugar • 1 egg • 300g flour. Method: Cream butter and sugar, beat in the egg, fold in the flour and bake 12 minutes."
        val out = RecipeImport.fromText("Grandmas cookies", text)!!
        assertTrue(out, out.contains("🍽 Serves 4\n## Ingredients\n☐ 200g butter\n☐ 150g sugar\n☐ 1 egg\n☐ 300g flour"))
        assertTrue(out, out.contains("## Steps\n1. Cream butter and sugar"))
    }

    @Test fun otherLanguages() {
        val de = RecipeImport.fromText("Pfannkuchen", "Pfannkuchen für 4 Personen\nZutaten:\n200 g Mehl\n2 Eier\n300 ml Milch\n1 Prise Salz\nZubereitung:\nAlles verrühren und in der Pfanne backen.")!!
        assertTrue(de, de.contains("🍽 Serves 4\n## Ingredients\n☐ 200 g Mehl\n☐ 2 Eier\n☐ 300 ml Milch\n☐ 1 Prise Salz\n## Steps\n1. Alles verrühren"))
        val es = RecipeImport.fromText("Tortilla", "Ingredientes (para 4 personas): 4 huevos • 500 g de patatas • 1 cebolla • aceite de oliva. Preparación: Pelar las patatas y freírlas con la cebolla.")!!
        assertTrue(es, es.contains("☐ 4 huevos") && es.contains("☐ 500 g de patatas") && es.contains("## Steps\n1. Pelar"))
        assertEquals("375 g Mehl", local.peel.android.model.Recipes.scale("250 g Mehl", 1.5))
        assertEquals("3 EL Öl", local.peel.android.model.Recipes.scale("2 EL Öl", 1.5))
    }

    @Test fun processAlwaysFormats() {
        val out = RecipeImport.process("Soup", "2 carrots\nsome water\nboil it all for 20 minutes then blend")
        assertTrue(out, out.contains("## Ingredients\n☐ 2 carrots") && out.contains("## Steps"))
    }

    @Test fun ingredientIcons() {
        assertEquals("🌾", local.peel.android.model.Recipes.iconFor("250 g flour"))
        assertEquals("🌾", local.peel.android.model.Recipes.iconFor("200 g Mehl"))
        assertEquals("🥚", local.peel.android.model.Recipes.iconFor("4 huevos"))
        assertEquals("🧅", local.peel.android.model.Recipes.iconFor("1 cebolla"))
        assertEquals("🧄", local.peel.android.model.Recipes.iconFor("2 cloves garlic"))
    }

    @Test fun chordSheets() {
        assertEquals("[Am]Hello [G/B]there", local.peel.android.model.ChordSheets.fromUltimateGuitar("[tab][ch]Am[/ch]Hello [ch]G/B[/ch]there[/tab]"))
        assertTrue(local.peel.android.model.Bucket.toggled("☐ See the northern lights").startsWith("☑ See the northern lights · done "))
        assertEquals("☐ See the northern lights", local.peel.android.model.Bucket.toggled("☑ See the northern lights · done 18 Nov 2026"))
    }

    @Test fun notARecipe() {
        assertNull(RecipeImport.fromText("Trip", "Had the best day at the beach with everyone, back home now ☀️"))
    }

    @Test fun recipeSiteData() {
        val page = """{"@context":"https://schema.org","@graph":[{"@type":"WebPage"},{"@type":["Recipe"],"name":"Lemon &amp; herb chicken",
            "recipeYield":["4","4 servings"],"totalTime":"PT1H15M",
            "recipeIngredient":["4 chicken thighs","1 lemon","2 tbsp olive oil"],
            "recipeInstructions":[{"@type":"HowToSection","name":"Marinade","itemListElement":[{"@type":"HowToStep","text":"Mix the lemon and oil."}]},
              {"@type":"HowToStep","text":"Roast for 40 minutes."}]}]}"""
        val recipe = RecipeImport.findRecipe(Json.parseToJsonElement(page))
        assertNotNull(recipe)
        assertEquals(
            "Lemon & herb chicken\n🍽 Serves 4\n⏱ 1 h 15 min\n## Ingredients\n☐ 4 chicken thighs\n☐ 1 lemon\n☐ 2 tbsp olive oil\n" +
                "## Steps\n**Marinade**\n1. Mix the lemon and oil.\n2. Roast for 40 minutes.",
            RecipeImport.fromSchema(recipe!!),
        )
    }

    @Test fun videoLinks() {
        assertEquals("dQw4w9WgXcQ", Embed.fromUrl("https://youtu.be/dQw4w9WgXcQ?si=abc")?.id)
        assertEquals("dQw4w9WgXcQ", Embed.fromUrl("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=1")?.id)
        assertTrue(Embed.fromUrl("https://youtube.com/shorts/abcDEF12345")!!.tall)
        assertEquals(Embed.Kind.INSTAGRAM, Embed.fromUrl("https://www.instagram.com/reel/C9xYz_AbC/?igsh=1")?.kind)
        assertEquals("C9xYz_AbC", Embed.fromUrl("https://www.instagram.com/reel/C9xYz_AbC/?igsh=1")?.id)
        assertEquals("7312345678901234567", Embed.fromUrl("https://www.tiktok.com/@cook/video/7312345678901234567")?.id)
        assertNull(Embed.fromUrl("https://example.com/watch"))
    }

    @Test fun versions() {
        assertTrue(Updater.newer("1.1", "1.0"))
        assertTrue(Updater.newer("1.10", "1.9"))
        assertTrue(!Updater.newer("1.1", "1.1"))
        assertEquals("1.2", Updater.versionOf("android-v1.2"))
    }
}
