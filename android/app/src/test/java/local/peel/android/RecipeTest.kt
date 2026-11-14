package local.peel.android

import local.peel.android.model.Recipes
import org.junit.Assert.assertEquals
import org.junit.Test

class RecipeTest {
    @Test fun scalesAmounts() {
        assertEquals("375 g flour", Recipes.scale("250 g flour", 1.5))
        assertEquals("1.5 kg potatoes", Recipes.scale("750g potatoes", 2.0))
        assertEquals("1 tsp cinnamon", Recipes.scale("½ tsp cinnamon", 2.0))
        assertEquals("1½ cups milk", Recipes.scale("1 cups milk", 1.5))
        assertEquals("4–6 eggs", Recipes.scale("2-3 eggs", 2.0))
        assertEquals("¾ cup sugar", Recipes.scale("1 1/2 cup sugar", 0.5))
        assertEquals("2 garlic cloves", Recipes.scale("1 garlic cloves", 2.0))
        assertEquals("a pinch of salt", Recipes.scale("a pinch of salt", 2.0))
    }

    @Test fun scalesWholeNote() {
        val text = "Banana bread\n🍽 Serves 4\n## Ingredients\n☐ 250 g flour\n☑ 3 bananas\n## Steps\n1. Mix 2 things"
        val out = Recipes.scaledText(text, 4, 6)
        assertEquals("Banana bread\n🍽 Serves 6\n## Ingredients\n☐ 375 g flour\n☑ 4½ bananas\n## Steps\n1. Mix 2 things", out)
        assertEquals(4 to 1, Recipes.servings(text))
    }

    @Test fun ingredientLines() {
        assertEquals("☐ 200 g flour", Recipes.ingredientLine(200.0, "g", "flour"))
        assertEquals("☐ 2 eggs", Recipes.ingredientLine(2.0, "", "eggs"))
        assertEquals("☐ ½ tsp vanilla", Recipes.ingredientLine(0.5, "tsp", "vanilla"))
    }
}
