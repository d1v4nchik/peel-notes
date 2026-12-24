# Mac ↔ Android parity

What Peel for Android does that Peel for Mac should do the same way, plus the note fields both apps share.
The Android code paths are given so the logic can be ported directly (it's plain Kotlin).
Everything is stored as plain note text plus a few JSON fields, so both apps read each other's notes.
**Both apps must keep JSON keys they don't know** when they save a note.

## 1. Clipper that converts (Mac clipper / Services / paste)

`android/…/clip/Clipper.kt`, `model/Recipe.kt` (`RecipeImport`), `model/Embed.kt`

- **Recipe pages:** read the page's `<script type="application/ld+json">` blocks and find `@type: Recipe`
  (it may sit in an array or under `@graph`). Build:
  `Title` / `🍽 Serves N` / `⏱ 1 h 15 min` / `## Ingredients` / `☐ …` / `## Steps` / `1. …`
  (HowToSection names become `**Section**` lines). Use og:image as the picture, the tag `recipe`
  (library entry `{"name":"recipe","hue":1,"emoji":"🍳"}`), and peach paper.
- **Captions / free text:** `RecipeImport.fromText(title, text)` finds the ingredient block (headings such as "Ingredients" or
  "You'll need", or lines starting with a quantity or bullet) and the method ("Method", "Steps", numbered lines).
  It needs at least 3 ingredients, or it isn't a recipe. One-line captions are split at inline `Ingredients:` / `Method:` labels and bullets.
  The note menu item **Turn into a recipe** runs the same code.
- **Video links → a note with a playable video:**
  - YouTube: title from `https://www.youtube.com/oembed?format=json&url=…`, the full description from the page's
    `"shortDescription":"…"`, thumbnail `https://i.ytimg.com/vi/<id>/hqdefault.jpg`.
  - Instagram: fetch with User‑Agent `facebookexternalhit/1.1`, then og:title, og:description (the caption is inside the quotes) and og:image.
  - TikTok: `https://www.tiktok.com/oembed?url=…` (title = caption, thumbnail_url).
  - If the caption or description is a recipe, the note becomes a recipe **and** keeps the video.
- **Video files:** copy into `images/` as `<UUID>.mp4`, use a still frame as `image`, and set `embed.kind = "video"`, `embed.file`.
- Clips are saved (`saved: true`, `isOpen: false`).

## 2. Videos in a note

Show the thumbnail with a ▶ button. Clicking it puts the player in place (WKWebView on the Mac):

| kind | player |
|---|---|
| youtube | iframe `https://www.youtube.com/embed/<id>?playsinline=1&autoplay=1`, loaded as HTML with a base URL (without a referrer YouTube shows error 153) |
| instagram | `https://www.instagram.com/(reel\|p)/<code>/embed/captioned/` |
| tiktok | `https://www.tiktok.com/embed/v2/<id>` |
| video | the file in `images/` (AVPlayerView) |

Add an "Open in YouTube/Instagram/TikTok" link. Video notes get the auto‑tag `🎬 video` (hue 5) instead of web/picture.

## 3. Recipes: scaling, cook mode, ingredient picker

`model/Recipe.kt`, `ui/RecipeUi.kt`. A note is a recipe if it has the `recipe` tag, a `Serves N` line, or an `## Ingredients` heading.

- **Cooking for − N +** is remembered per note on each device. The note text keeps the original amounts.
- **Cook**: a read‑only view with the scaled amounts and tickable ingredients. **Add ingredient**: a pantry list with emoji,
  an amount stepper and unit chips. **Untick all**.
- Scaling (`Recipes.scale` / `format`, tested in `RecipeTest.kt`): g and ml round nicely and become kg/l at 1000;
  spoons, cups and counts use ¼ ⅓ ½ ⅔ ¾; ranges such as `2-3 eggs` scale both ends; "a pinch of" is left alone.

## 4. Updater

`Updater.kt`. Checks daily (if switched on) and on "Check now" in Settings → Updates:
`GET https://api.github.com/repos/d1v4nchik/peel-notes/releases?per_page=15` and takes the newest non‑draft,
non‑prerelease release with an asset named **`Peel.dmg`** (Android looks for `Peel.apk`).
The version is the digits in the tag (`mac-v1.2` → `1.2`), compared with CFBundleShortVersionString.
Show "Peel 1.2 is ready · Update", then download the DMG, mount it, replace the app in /Applications and relaunch.
Tag Mac releases `mac-vX.Y` and Android ones `android-vX.Y`. Each app only looks for its own asset name.

## 5. Settings and themes

- Settings are **grouped**, not mixed with sync: Appearance (Style: Glass/Sticky; Light/Dark/Auto; font; text size; paper),
  Notes (note size, sort, new‑note colour), Editing (format bar), Sync, Updates, About.
- **Glass follows light/dark**: frosted light glass in light mode, deep frosted glass in dark mode. Sticky + Dark = Midnight.
- **Match**: note colours turn into their dark versions in dark mode. The white "Notes" paper becomes dark grey with gold.

## 6. Shared note fields

| field | shape | meaning |
|---|---|---|
| `icon` | `"🌷"` | one emoji the user chose. List icon priority: `icon` → first user tag's emoji → picture thumbnail → colour square |
| `embed` | `{kind, url, title, file, images, author, caption, audio}` | a video or post. `kind`: `youtube` `instagram` `tiktok` `video` `pinterest` `x` `substack` `photos`. `photos` is a picture note with several pictures of your own: the first is the note's `image`, the rest are in `images`, no `url`. `images`: extra picture files (carousels, multi‑photo posts) in `images/`. Substack: the essay is converted into the note's `text` (so it can be highlighted with `==…==`), with optional `audio` (an mp3 URL) |
| `media` | `{type, title, by, year, cover, status, rating, startedAt, finishedAt, link, site, genres, pages, runtime, summary}` | a book, movie or show. `type`: `book` `movie` `show`. `status`: `want` `doing` `done`. `rating`: 0–5 in 0.5 steps (omitted if unrated). `cover`: an image file in `images/`. `site`: `goodreads` `fable` `letterboxd` `imdb` `trakt` `simkl` `openlibrary` `itunes`. The note's `text` is the title line plus the user's own thoughts |
| `kind` | `"diary"` `"bucket"` `"chords"` | a special note. **diary**: also `diary: {date: "YYYY-MM-DD", mood: "😊"}`. **bucket**: a checklist where ticking an item appends ` · done 18 Nov 2026` to the line. **chords**: also `chords: {artist, song, key, capo, link}`, and the text is the chord sheet with chords inline as `[Am]`, `[G/B]` (shown bold in the note colour, monospace) |

Recipes stay as they are: text plus the `recipe` tag.

**Search sources (no API keys):** books from Open Library (`openlibrary.org/search.json`, covers from `covers.openlibrary.org`);
movies from the iTunes Search API (`media=movie`), shows from TVmaze (`api.tvmaze.com/search/shows`), then iTunes. Links shared from Goodreads, Fable, Letterboxd, IMDb,
Trakt or Simkl become media notes via the page's og:title / og:image / description.
Simkl's og:image is a wide share banner, so its cover is the page's own poster (`simkl.in/posters/…_m.webp`), or failing that
the poster cut out of the banner's right-hand edge.
**Ultimate Guitar:** the page's `data-content` JSON holds the sheet at `store.page.data.tab_view.wiki_tab.content`,
with chords marked `[ch]Am[/ch]`. Convert it to `[Am]`.

## 7. Sync format (see [SYNC.md](SYNC.md))

- `embed` (and every field above) is synced like any other note field. **Keep it when saving**, even before the app can show it.
- `/v1/image/get|put` also accept `.mp4 .mov .m4v .webm`. A note's `images` list includes `image`, `embed.file`, `embed.images`
  and `media.cover`.
- While sync is on, the Mac accepts pairing at any time (`/v1/hello` says `"pairing": true`) and asks with a small window
  showing the phone's name and the code.

## Repository rules

Commits are authored by the repository owner only, with no co‑author trailers.

## 8. Added in Android 1.2

- **Styles:** Glass (frosted), **Cute** (real sticky notes: washi tape, a slight tilt, a folded corner) and **Serious**
  (white cards with a thin line of the note's colour; calm tag chips). Each follows light/dark. The white "Notes" paper keeps gold accents.
- **Random colour** for new notes (on by default; a 🎲 choice next to the colours in Settings).
- **Recipes in any language:** ingredient and method headings, units (EL, TL, cda, c.à.s, łyżka, ст.л.…) and "serves" phrases
  ("für 4 Personen", "para 4 personas", "2人分"…) in many languages. **✨ Process** always formats a pasted blob: if no clear
  ingredient list is found, lines with amounts become ingredients and the rest become steps. **Ingredient icons:**
  `Recipes.iconFor()` maps ingredient words in many languages to an emoji (🌾 flour/Mehl/harina, 🥚 egg/Eier/huevos…).
- **Library:** shelves (All, Recipes, Books, Movies & Shows, Bucket list, Diary, Chords, Videos & posts: videos plus Instagram photos, Pinterest pins and X posts), book/movie/show search,
  Want / Reading / Read (or Watchlist / Watching / Watched) with dates stamped on change, half‑star ratings.
- **Fetching tips:** some sites (IMDb) show a bot check to browsers; retry with User‑Agent `facebookexternalhit/1.1`
  (how link previews fetch). X posts: `https://cdn.syndication.twimg.com/tweet-result?id=<id>&token=a` (text, author, photos).
  Substack: `<site>/api/v1/posts/<slug>` (`body_html`, `podcast_url` / `audio_items`), also on custom domains (page mentions `substackcdn.com`).
- **Editor:** undo/redo buttons in the format bar; animated checkboxes; screen transitions.
