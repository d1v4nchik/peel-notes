import AppKit

/*
 * Recipes, the same way the phone reads them (android/…/model/Recipe.kt): ingredient and method headings,
 * units and "serves" phrases in many languages, ✨ Process for any pasted blob, and an emoji per ingredient.
 * A recipe is an ordinary note:  Title / 🍽 Serves 4 / ## Ingredients / ☐ … / ## Steps / 1. …
 */
enum Recipes {
    static let tag = "recipe"

    private static let serves = try! NSRegularExpression(pattern: #"(?:(?:serves|servings?|portions?|makes|for|für|fuer|pour|para|per|voor|för|na|на|dla)\s*:?\s*(\d{1,3})\b|(\d{1,3})\s*(?:servings?|portions?|people|persons?|personen|portionen|porciones|personas|raciones|personnes|persone|porzioni|porções|pessoas|porties|osób|porcje|порци[йия]|персон|kişilik|人分|人前|인분))"#, options: [.caseInsensitive])

    static func servesIn(_ text: String) -> Int? {
        guard let m = serves.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        for i in 1...2 where m.range(at: i).location != NSNotFound {
            if let r = Range(m.range(at: i), in: text) { return Int(text[r]) }
        }
        return nil
    }

    static let units: [String] = [
        "kg", "g", "mg", "ml", "cl", "dl", "l", "oz", "lbs", "lb",
        "cups", "cup", "tbsp", "tsp", "tablespoons", "tablespoon", "teaspoons", "teaspoon",
        "pinches", "pinch", "cloves", "clove", "cans", "can", "slices", "slice", "pcs", "pc", "handfuls", "handful",
        "el", "tl", "prise", "prisen", "stk", "stück", "becher", "bund", "zehe", "zehen", "tasse", "tassen",
        "cdas", "cda", "cdtas", "cdta", "tazas", "taza", "pizca", "dientes", "diente", "vaso",
        "c.à.s", "càs", "c.à.c", "càc", "cuillères", "cuillère", "pincée", "gousses", "gousse", "verre",
        "cucchiai", "cucchiaio", "cucchiaini", "cucchiaino", "pizzico", "spicchi", "spicchio", "bicchiere",
        "colheres", "colher", "xícaras", "xícara", "pitada", "dentes", "dente",
        "eetlepels", "eetlepel", "theelepels", "theelepel", "snufje", "teentjes", "teentje",
        "łyżki", "łyżka", "łyżeczki", "łyżeczka", "szklanki", "szklanka", "szczypta", "ząbki", "ząbek",
        "ст.л.", "ч.л.", "ст. л.", "ч. л.", "стакана", "стакан", "щепотка", "зубчика", "зубчик", "г", "кг", "мл", "л",
        "граммов", "грамма", "грамм", "гр", "килограмма", "килограмм", "литра", "литр", "штуки", "штук", "шт", "ложки", "ложка",
        "msk", "tsk", "krm",
    ].sorted { $0.count > $1.count }

    /// 🌾 flour / Mehl / harina, 🥚 egg / Eier / huevos…
    static func icon(for ingredient: String) -> String? {
        let t = " " + ingredient.lowercased() + " "
        return icons.first { $0.1.contains { t.contains($0) } }?.0
    }

    private static let icons: [(String, [String])] = [
        ("🥚", ["egg", " ei ", "eier", "huevo", "œuf", "oeuf", "uova", "uovo", "ovo", "jaj", "яйц", "ägg", "yumurta", "卵", "鸡蛋", "계란"]),
        ("🧈", ["butter", "mantequilla", "beurre", "burro", "manteiga", "boter", "masło", "масл", "smör", "tereyağ", "バター"]),
        ("🥛", ["milk", "milch", "leche", "lait", "latte", "leite", "melk", "mleko", "молок", "mjölk", "süt", "牛乳", "牛奶", "우유"]),
        ("🧀", ["cheese", "käse", "queso", "fromage", "parmesan", "mozzarella", "formaggio", "queijo", "kaas", "ser ", "сыр", "ost ", "peynir", "チーズ", "feta", "cheddar"]),
        ("🍦", ["yogurt", "yoghurt", "joghurt", "yaourt", "iogurte", "jogurt", "йогурт", "quark", "skyr"]),
        ("🫗", ["cream", "sahne", "nata", "crème", "creme", "panna", "natas", "room", "śmietan", "сливк", "grädde"]),
        ("🌾", ["flour", "mehl", "harina", "farine", "farina", "farinha", "bloem", "mąk", "мук", "mjöl", "un ", "小麦粉", "面粉", "밀가루"]),
        ("🍬", ["sugar", "zucker", "azúcar", "azucar", "sucre", "zucchero", "açúcar", "suiker", "cukier", "сахар", "socker", "şeker", "砂糖", "糖"]),
        ("🧂", ["salt", "salz", " sal ", "sel ", "sale ", "zout", "sól", "соль", "соли", "солі", "tuz", "塩", "盐"]),
        ("🌶", ["pepper", "pfeffer", "pimienta", "poivre", "pepe ", "pimenta", "peper", "pieprz", "перец", "chili", "paprika", "biber"]),
        ("🫒", ["olive oil", "olivenöl", "aceite", "huile", "olio", "azeite", "olie", "oliwa", "оливков", "olja", "zeytinyağ", " oil", "öl "]),
        ("🧄", ["garlic", "knoblauch", " ajo", " ail", "aglio", " alho", "knoflook", "czosn", "чеснок", "vitlök", "sarımsak", "にんにく", "大蒜", "마늘"]),
        ("🧅", ["onion", "zwiebel", "cebolla", "oignon", "cipoll", "cebola", "ui ", "uien", "cebul", "лук", "lök", "soğan", "玉ねぎ", "洋葱", "양파", "shallot", "schalotte"]),
        ("🍅", ["tomato", "tomate", "pomodor", "tomaat", "pomidor", "помидор", "томат", "tomat", "domates", "トマト", "番茄"]),
        ("🥔", ["potato", "kartoffel", "patata", "papa ", "pomme de terre", "batata", "aardappel", "ziemniak", "картоф", "potatis", "patates", "じゃがいも", "土豆"]),
        ("🥕", ["carrot", "karotte", "möhre", "zanahoria", "carotte", "carota", "cenoura", "wortel", "marchew", "морков", "morot", "havuç", "にんじん", "胡萝卜"]),
        ("🍚", ["rice", "reis", "arroz", " riz", "riso", "rijst", "ryż", "рис", " ris", "pirinç", "米", "ご飯"]),
        ("🍝", ["pasta", "spaghetti", "penne", "noodle", "nudel", "fideo", "nouille", "macarr", "makaron", "макарон", "lasagn", "麺", "面条"]),
        ("🍞", ["bread", "brot", " pan ", " pain", " pane", " pão", "brood", "chleb", "хлеб", "bröd", "ekmek", "toast", "パン"]),
        ("🍗", ["chicken", "hähnchen", "huhn", "pollo", "poulet", "frango", "kip ", "kurczak", "курин", "курица", "kyckling", "tavuk", "鶏", "鸡"]),
        ("🥩", ["beef", "rind", "ternera", "carne", "bœuf", "boeuf", "manzo", "rundvlees", "wołow", "говяд", "nötkött", "steak", "mince", "hackfleisch", "pork", "schwein", "cerdo", "porc", "maiale", "porco"]),
        ("🥓", ["bacon", "speck", "tocino", "lardons", "pancetta", "boczek", "бекон"]),
        ("🐟", ["fish", "fisch", "pescado", "poisson", "pesce", "peixe", "vis ", "ryb", "рыб", "fisk", "balık", "salmon", "lachs", "salmón", "saumon", "salmone", "tuna", "thunfisch", "atún", "thon", "tonno"]),
        ("🦐", ["shrimp", "prawn", "garnele", "gamba", "crevette", "gamber", "camarão", "garnaal", "krewet", "креветк", "räkor"]),
        ("🍋", ["lemon", "zitrone", "limón", "limon", "citron", "limone", "limão", "citroen", "cytryn", "лимон", "lime", "limette"]),
        ("🍌", ["banana", "banane", "plátano", "banaan", "banan", "банан", "muz "]),
        ("🍎", ["apple", "apfel", "manzana", "pomme", "mela ", "maçã", "appel", "jabłk", "яблок", "äpple", "elma"]),
        ("🍓", ["strawberr", "erdbeer", "fresa", "fraise", "fragol", "morango", "aardbei", "truskaw", "клубник", "jordgubb", "çilek", "いちご"]),
        ("🫐", ["blueberr", "heidelbeer", "blaubeer", "arándano", "myrtille", "mirtill", "mirtilo", "bosbes", "borówk", "черник", "blåbär"]),
        ("🍫", ["chocolate", "schokolade", "chocolat", "cioccolat", "chocola", "czekolad", "шоколад", "choklad", "çikolata", "cocoa", "kakao", "cacao"]),
        ("🍯", ["honey", "honig", "miel", "miele", " mel ", "honing", "miód", "мёд", "мед ", "honung", "bal "]),
        ("🌼", ["vanilla", "vanille", "vainilla", "vaniglia", "baunilha", "wanili", "ванил", "vanilj"]),
        ("🤎", ["cinnamon", "zimt", "canela", "cannelle", "cannella", "kaneel", "cynamon", "корица", "kanel", "tarçın"]),
        ("🧁", ["baking powder", "backpulver", "levadura", "levure", "lievito", "fermento", "bakpoeder", "proszek do pieczenia", "разрыхлит", "bakpulver", "baking soda", "natron"]),
        ("🌿", ["basil", "basilikum", "albahaca", "basilic", "basilico", "manjericão", "parsley", "petersilie", "perejil", "persil", "prezzemolo", "salsa ", "herb", "kräuter", "hierba", "coriander", "cilantro", "mint", "minze", "dill", "thyme", "thymian", "rosemary", "rosmarin", "oregano"]),
        ("🥬", ["капуст", "kapust", "spinach", "spinat", "espinaca", "épinard", "spinaci", "espinafre", "spinazie", "szpinak", "шпинат", "lettuce", "salat", "lechuga", "laitue", "lattuga", "kale", "cabbage", "kohl"]),
        ("🍄", ["mushroom", "pilz", "champignon", "seta", "hongo", "fungh", "cogumelo", "paddenstoel", "grzyb", "гриб", "svamp"]),
        ("🥑", ["avocado", "aguacate", "avocat", "abacate", "awokado", "авокадо"]),
        ("🌽", ["corn", "mais", "maíz", "maïs", "milho", "kukurydz", "кукуруз", "majs"]),
        ("🫘", ["bean", "bohne", "frijol", "judía", "haricot", "fagiol", "feijão", "boon", "fasol", "фасол", "bönor", "lentil", "linse", "lenteja", "lentille", "chickpea", "kichererbse", "garbanzo", "pois chiche", "ceci"]),
        ("🥜", ["peanut", "erdnuss", "cacahuete", "maní", "cacahuète", "arachid", "amendoim", "pinda", "orzeszk", "арахис", "nut", "nuss", "nuez", "noix", "noce", "almond", "mandel", "almendra", "amande", "mandorl"]),
        ("🥣", ["oat", "hafer", "avena", "avoine", "aveia", "haver", "owsian", "овсян", "havre", "yulaf"]),
        ("🥥", ["coconut", "kokos", "coco", "cocco", "кокос"]),
        ("🍷", ["wine", "wein", "vino", " vin ", "vinho", "wijn", "wino", "вин", "şarap"]),
        ("💧", ["water", "wasser", "agua", " eau", "acqua", "água", "woda", "вод", "vatten", "su "]),
        ("🥢", ["soy sauce", "sojasauce", "soja", "salsa de soya", "sauce soja", "salsa di soia", "molho de soja", "sojasaus", "соев", "醤油", "酱油"]),
        ("🫚", ["ginger", "ingwer", "jengibre", "gingembre", "zenzero", "gengibre", "gember", "imbir", "имбир", "生姜", "姜"])
    ]

    // MARK: Reading free text

    private static let ingredientWords = ["ingredients", "ingredient", "you'll need", "you’ll need", "you will need", "what you need", "shopping list",
        "zutaten", "ingredientes", "ingrédients", "ingredienti", "ingrediënten", "ingredienser", "składniki", "suroviny",
        "ингредиенты", "інгредієнти", "malzemeler", "材料", "食材", "재료", "ainekset"]
    private static let stepWords = ["method", "instructions", "instruction", "directions", "steps", "preparation", "how to make", "how to", "recipe:",
        "zubereitung", "anleitung", "preparación", "elaboración", "pasos", "préparation", "étapes", "preparazione", "procedimento",
        "modo de preparo", "modo de preparação", "preparo", "bereiding", "werkwijze", "gör så här", "tillagning", "przygotowanie",
        "postup", "приготовление", "способ приготовления", "приготування", "yapılışı", "hazırlanışı", "作り方", "做法", "步骤", "만드는 법", "조리법"]
    private static let otherWords = ["notes", "tips", "nutrition", "equipment", "follow", "#", "tipps", "consejos", "astuces", "consigli"]

    static func isHeader(_ line: String, _ words: [String]) -> Bool {
        var l = line.lowercased().trimmingCharacters(in: .whitespaces)
        while let c = l.first, !c.isLetter { l.removeFirst() }
        while let c = l.last, ":. !".contains(c) { l.removeLast() }
        return l.count <= 40 && words.contains { l == $0 || l.hasPrefix($0 + " ") || l.hasPrefix($0 + ":") || ($0 == "#" && line.trimmingCharacters(in: .whitespaces).hasPrefix("#")) }
    }

    private static func matches(_ pattern: String, _ text: String, _ options: NSRegularExpression.Options = [.caseInsensitive]) -> Bool {
        text.range(of: pattern, options: options.contains(.caseInsensitive) ? [.regularExpression, .caseInsensitive] : [.regularExpression]) != nil
    }

    private static let quantity = #"^(\d|[½¼¾⅓⅔⅛]|a |an |one |two |three |four |half |pinch|handful|dash|splash|some |ein |eine |etwas |un |une |una |uno |unos |une pincée|eine prise|una pizca|un pizzico|uma pitada|щепотка |пара |половина )"#
    private static let smallAmount = #"(?<![\p{L}])(a little|a bit of|a pinch|to taste|optional|чуть|немного|щепотк\p{L}*|по вкусу|по желанию|etwas|nach geschmack|un poco|al gusto|un peu|selon le goût|un po'|q\.b\.|um pouco|a gosto|trochę|szczypta|biraz)(?![\p{L}])"#

    static func cleanBullet(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^[\p{So}\p{Sk}\p{Pd}•▪◦·*✔✅☐☑️‍\s]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    static func cleanStep(_ line: String) -> String {
        let s = cleanBullet(line).replacingOccurrences(of: #"^(?:step\s*\d+\s*[:.)-]?|шаг\s*\d+\s*[:.)-]?|\d{1,2}[.)])\s*"#, with: "",
                                                        options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespaces)
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    private static func looksLikeStep(_ line: String) -> Bool { matches(#"^\s*(?:step\s*\d+|\d{1,2}[.)]\s)"#, line) }

    static func looksLikeIngredient(_ line: String) -> Bool {
        let c = cleanBullet(line)
        let bulleted = line.trimmingCharacters(in: .whitespaces).first.map { !$0.isLetter && !$0.isNumber } ?? false
        let words = c.split(separator: " ").count
        return (2...80).contains(c.count) && !looksLikeStep(line)
            && (matches(quantity, c) || (bulleted && words <= 8) || (words <= 6 && matches(smallAmount, c)))
    }

    /// Captions often arrive as one long line with • or – between items; split those back up.
    static func splitLines(_ raw: String) -> [String] {
        var text = raw.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\\n", with: "\n")
        if text.filter({ $0 == "\n" }).count < 3 {
            let words = (ingredientWords + stepWords).filter { $0 != "recipe:" }.sorted { $0.count > $1.count }
                .map(NSRegularExpression.escapedPattern).joined(separator: "|")
            text = text.replacingOccurrences(of: #"(?:^|[.,;!]?\s+)("# + words + #")(\s*\([^)]{0,40}\))?\s*[:：]\s*"#, with: "\n$1$2:\n",
                                             options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"\s*(?=[•▪️◦✔️✅🔸🔹➡️👉]\s)"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"\s[-–]\s(?=\d)"#, with: "\n", options: .regularExpression)
        }
        return text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.flatMap { line -> [String] in
            let clauses = line.replacingOccurrences(of: #"\s*[,;]\s*|\s+(?:и|а также|and|und|y|et|e|i|ve|en|och|og|oraz)\s+(?=\d|[½¼¾⅓⅔])"#,
                                                    with: "\u{1}", options: [.regularExpression, .caseInsensitive])
                .components(separatedBy: "\u{1}").map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
                .filter { !$0.isEmpty }
            return clauses.count >= 2 && clauses.filter(looksLikeIngredient).count >= 2 ? clauses : [line]
        }
    }

    /// Section names in the recipe's own language.
    struct Headings {
        let recipe, ingredients, steps: String
        let serves: (Int) -> String

        static func of(_ text: String) -> Headings {
            let t = text.lowercased()
            func hits(_ words: [String]) -> Int { words.filter { t.range(of: #"(?<![\p{L}])"# + NSRegularExpression.escapedPattern(for: $0) + #"(?![\p{L}])"#, options: .regularExpression) != nil }.count }
            let cyrillic = t.filter { ("а"..."я").contains($0) || "ёіїє".contains($0) }.count
            let letters = max(1, t.filter(\.isLetter).count)
            if cyrillic * 3 > letters && (t.contains("і") || t.contains("ї") || t.contains("є")) { return Headings(recipe: "Рецепт", ingredients: "Інгредієнти", steps: "Приготування") { "На \($0) порції" } }
            if cyrillic * 3 > letters { return Headings(recipe: "Рецепт", ingredients: "Ингредиенты", steps: "Приготовление") { "На \($0) порции" } }
            if hits(["und", "mit", "zutaten", "mehl", "eier", "zucker", "zubereitung", "backen", "minuten", "prise", "el", "tl"]) >= 2 { return Headings(recipe: "Rezept", ingredients: "Zutaten", steps: "Zubereitung") { "Für \($0) Personen" } }
            if hits(["y", "con", "de", "huevos", "harina", "azúcar", "ingredientes", "preparación", "minutos", "pizca", "cucharada"]) >= 3 { return Headings(recipe: "Receta", ingredients: "Ingredientes", steps: "Preparación") { "Para \($0) personas" } }
            if hits(["et", "avec", "de", "œufs", "farine", "sucre", "ingrédients", "préparation", "pincée", "cuillère"]) >= 3 { return Headings(recipe: "Recette", ingredients: "Ingrédients", steps: "Préparation") { "Pour \($0) personnes" } }
            if hits(["e", "con", "di", "uova", "farina", "zucchero", "ingredienti", "preparazione", "pizzico", "cucchiaio"]) >= 3 { return Headings(recipe: "Ricetta", ingredients: "Ingredienti", steps: "Preparazione") { "Per \($0) persone" } }
            if hits(["e", "com", "de", "ovos", "farinha", "açúcar", "ingredientes", "preparo", "pitada", "colher"]) >= 3 { return Headings(recipe: "Receita", ingredients: "Ingredientes", steps: "Modo de preparo") { "Para \($0) pessoas" } }
            return Headings(recipe: "Recipe", ingredients: "Ingredients", steps: "Steps") { "Serves \($0)" }
        }
    }

    static func isIngredientHeader(_ line: String) -> Bool { isHeader(line, ingredientWords) }

    /// Finds the ingredient list (and method) in free text; nil if it isn't a recipe.
    static func fromText(title: String, _ raw: String) -> String? {
        let lines = splitLines(raw)
        guard !lines.isEmpty else { return nil }
        let ingHead = lines.firstIndex { isHeader($0, ingredientWords) } ?? -1
        let stepHead = lines.firstIndex { isHeader($0, stepWords) } ?? -1
        var ingredients: [String] = [], steps: [String] = []
        if ingHead >= 0 {
            let end = stepHead > ingHead ? stepHead : lines.count
            for line in lines[(ingHead + 1)..<end] {
                if isHeader(line, stepWords) { break }
                if stepHead < 0 && line.count > 90 { steps.append(line) } else if !isHeader(line, otherWords) { ingredients.append(line) }
            }
            if stepHead > ingHead { steps += lines.dropFirst(stepHead + 1).filter { !isHeader($0, otherWords) } }
        } else {
            var inList = false
            for (i, line) in lines.enumerated() {
                if i == 0 && line.caseInsensitiveCompare(title) == .orderedSame { continue }
                if looksLikeIngredient(line) { ingredients.append(line); inList = true }
                else if inList && (looksLikeStep(line) || line.split(separator: " ").count >= 5) { steps.append(line) }
            }
        }
        let clean = ingredients.map(cleanBullet).filter { !$0.isEmpty && $0.count <= 120 }
        guard clean.count >= 3 else { return nil }
        let h = Headings.of(raw)
        var out = [title.isEmpty ? h.recipe : title]
        if let n = servesIn(raw) { out.append("🍽 " + h.serves(n)) }
        out.append("## " + h.ingredients)
        out += clean.map { "☐ " + $0 }
        let cleanSteps = steps.map(cleanStep).filter { !$0.isEmpty && !$0.hasPrefix("#") }
        if !cleanSteps.isEmpty {
            out.append("## " + h.steps)
            out += cleanSteps.enumerated().map { "\($0.offset + 1). \($0.element)" }
        }
        return out.joined(separator: "\n")
    }

    private static let recipeLabel = #"^(recipe|rezept|receta|recette|ricetta|receita|recept|przepis|рецепт|рецепт приготовления|tarif|レシピ|食谱|레시피)\s*[:：]\s*"#

    /// ✨ Process: always turns a blob of recipe text into a Peel recipe. The careful reading first; if there's no
    /// clear ingredient list, every line with an amount becomes an ingredient and the rest become the steps.
    static func process(title: String, _ blob: String) -> String {
        var text = blob.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = title
        if let r = text.range(of: recipeLabel, options: [.regularExpression, .caseInsensitive]) {
            let label = text[r].replacingOccurrences(of: #"\s*[:：]\s*$"#, with: "", options: .regularExpression)
            text = String(text[r.upperBound...])
            if name.isEmpty { name = label.prefix(1).uppercased() + label.dropFirst() }
        }
        let h = Headings.of(blob)
        if name.isEmpty { name = h.recipe }
        if let careful = fromText(title: name, text) { return careful }
        let lines = splitLines(text).filter { $0.caseInsensitiveCompare(name) != .orderedSame && !isHeader($0, ingredientWords) && !isHeader($0, stepWords) }
        let ingredients = lines.filter(looksLikeIngredient).map(cleanBullet)
        let steps = lines.filter { !looksLikeIngredient($0) }.map(cleanStep).filter { !$0.isEmpty && servesIn($0) == nil }
        var out = [name]
        if let n = servesIn(blob) { out.append("🍽 " + h.serves(n)) }
        out.append("## " + h.ingredients)
        out += ingredients.isEmpty ? ["☐ "] : ingredients.map { "☐ " + $0 }
        out.append("## " + h.steps)
        out += steps.isEmpty ? ["1. "] : steps.enumerated().map { "\($0.offset + 1). \($0.element)" }
        return out.joined(separator: "\n")
    }
}
