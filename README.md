<div align="center">

# Peel

**Soft little sticky notes for Mac and Android, kept in sync over your own Wi‑Fi.**

Pastel papers · round checkboxes · recipes that scale · clip anything · books & movies library · diary · bucket lists · chord sheets · widgets · no accounts, no cloud

[**⬇ Download for Android (Peel.apk)**](https://github.com/d1v4nchik/peel-notes/releases/latest/download/Peel.apk) ·
[All releases](https://github.com/d1v4nchik/peel-notes/releases) ·
Peel for Mac: *coming to Releases soon*

<br>

<img src="docs/screenshots/home.png" width="200" alt="Your notes, in the Glass style">&nbsp;
<img src="docs/screenshots/editor.png" width="200" alt="Editing a note">&nbsp;
<img src="docs/screenshots/recipe.png" width="200" alt="A recipe, scaled for 4 people">&nbsp;
<img src="docs/screenshots/video.png" width="200" alt="A video playing inside a note">

</div>

---

## Contents

- [What Peel is](#what-peel-is)
- [Install and update](#install-and-update)
- [Writing notes: the formatting guide](#writing-notes-the-formatting-guide)
- [Clip anything: Share → Peel](#clip-anything-share--peel)
- [Videos in notes](#videos-in-notes)
- [Recipes](#recipes)
- [Your library: books, movies, shows](#your-library-books-movies-shows)
- [Diary, bucket lists, chord sheets](#diary-bucket-lists-chord-sheets)
- [Tags](#tags)
- [Settings](#settings)
- [Widgets](#widgets)
- [Sync between Mac and phone](#sync-between-mac-and-phone) (pairing tips included)
- [Build it yourself](#build-it-yourself)
- [Project layout](#project-layout)

## What Peel is

Peel is a sticky‑notes app that tries to feel like real paper: soft colours, rounded type, and no visible markup.
You type plain text with a few light symbols, and Peel styles it as you go: `☐ milk` becomes a round checkbox you can tick,
`**bold**` turns bold, and the stars disappear.

- **On the Mac** your notes float on the desktop as stickies, always on top, and tuck into a saved list.
- **On Android** they live in a calm, frosted grid, with widgets on your home screen.
- **Between them** they sync directly over your home Wi‑Fi. Nothing goes through a server, and there's no account to make.

## Install and update

### Android

1. On your phone, open [**Peel.apk**](https://github.com/d1v4nchik/peel-notes/releases/latest/download/Peel.apk).
2. Tap the downloaded file. If Android asks, allow **Install unknown apps** for your browser (once).
3. Open Peel. To sync, tap the pill at the top → your Mac → check the code → **Yes, pair**.

**Updates come to you.** Peel checks this repo's releases once a day (Settings → Updates → *Check every day*).
When there's a new version you'll see a little "Peel 1.2 is ready · Update" banner. Tap it, and Android asks you to confirm the install.
The first time, Android also asks you to allow installs from Peel.

Works on Android 8.0 and newer.

### Mac

Peel for Mac will be published here as **Peel.dmg** in the next release.
Open the DMG, drag Peel to Applications, then right‑click it → **Open** the first time
(it isn't signed with an Apple developer certificate, so macOS asks once). It will update itself from this page too.

## Writing notes: the formatting guide

The **first line** of a note is its title. Everything else is plain text with these little marks.
On Android the format bar above the keyboard adds them for you. You can also just type them, and they vanish as soon as they're complete.

### Text styles

| You type | You see |
|---|---|
| `**bold**` | **bold** |
| `*italic*` | *italic* |
| `__underline__` | <u>underline</u> |
| `~~strike~~` | ~~strike~~ |
| `` `code` `` | `code` |
| `==highlight==` | yellow highlighter |
| `=p=text=p=` | pink highlighter |
| `=g=text=g=` | green highlighter |
| `=b=text=b=` | blue highlighter |
| `=o=text=o=` | orange highlighter |
| `=l=text=l=` | purple (lilac) highlighter |

Web addresses written in full (`https://…`) become tappable links.

### Lines

| Start a line with | You get |
|---|---|
| `# ` | a heading |
| `## ` | a smaller heading |
| `> ` | a quote, with a soft bar down the side |
| `• ` or `- ` | a bullet (dot, then ring, then dash as you indent) |
| `1. ` | a numbered item (the number is shown in the note's colour) |
| `☐ ` | a round checkbox (on Android you can also type `[] `) |
| `☑ ` | a ticked checkbox: filled, with the words softly crossed out |
| a **tab** before `•`, `1.` or `☐` | indents the item (up to 4 levels) |
| `---` on its own line | a dotted divider |

Pressing Enter on a list line continues the list. Pressing Enter on an empty list line ends it.
Backspace at the start of a list line turns it back into plain text.

### Tables

```
| Day | Subject | Time |
|---|---|---|
| Mon | Biology | 4pm |
| Wed | Maths   | 5pm |
```

The first row is the header, and the `|---|` line underneath tells Peel it's a table.
It's drawn as a rounded grid with a tinted header, and on Android you can edit each cell directly, add rows, or remove the table.

### Paper colours

**Butter**, **Peach**, **Blush**, **Mint**, **Sky**, **Lilac**, and **Notes**: clean white paper with golden accents.
Ticked boxes, bullets and numbers pick up a deeper shade of the note's colour.

## Clip anything: Share → Peel

From any app, tap **Share → Peel**. A small card says *Clipping…* and then *Saved to Peel ✓*, without leaving the app you're in.

<img src="docs/screenshots/clip.png" width="200" align="right" alt="Saved to Peel">

| You share | You get |
|---|---|
| a **recipe page** (almost every recipe site) | a real Peel recipe: title, servings, time, ingredients as checkboxes, numbered steps, and the dish's photo |
| a **YouTube**, **Instagram** or **TikTok** link | a note with the video, its title and caption. Multi‑photo posts become a swipeable carousel. If the caption is a recipe, it becomes one, video included |
| a **Pinterest** pin or an **X** post | the picture(s), text and author |
| a **Substack** essay | the whole essay, readable and highlightable, with its cover and a ▶ Listen player when it has audio |
| a **Goodreads**, **Fable**, **Letterboxd**, **IMDb**, **Trakt** or **Simkl** link | a book, movie or show in your library, with cover, details and stars to rate it |
| an **Ultimate Guitar** link | a chord sheet you can transpose |
| any other **web page** | a note with the page's title, summary, picture and link |
| **text** (a recipe someone texted you, a list…) | a note, turned into a recipe automatically if it is one |
| **pictures** or **screenshots** | a note per picture |
| a **video** from your gallery | a note that plays it |

Already have a note with a recipe pasted in? ⋮ → **Turn into a recipe**.

<br clear="right">

## Videos in notes

Video notes show the thumbnail with a ▶ button. Tap it and the video plays right inside the note
(YouTube, Instagram reels and posts, TikTok, or a video file), or choose *Open in YouTube/Instagram/TikTok*.
They get a 🎬 video tag, so you can find them all in one tap.

## Recipes

A recipe is just a note written a certain way, so it reads perfectly well anywhere:

```
Banana bread
🍽 Serves 4
## Ingredients
☐ 250 g flour
☐ 3 ripe bananas
☐ ½ tsp cinnamon
## Steps
1. Mash the bananas…
```

Any note with the 🍳 **recipe** tag, a `Serves 4` line or an `Ingredients` heading gets a little recipe panel:

- **Cooking for − 4 +** rescales every amount for the number of people you're cooking for:
  `250 g flour` → `375 g` for 6, `750 g` → `1.5 kg`, `½ tsp` → `1 tsp`, `1 cup` → `1½ cups`, `2–3 eggs` → `4–6 eggs`.
  The note itself keeps the original amounts.
- **Cook** switches to a clean read‑only view with the scaled amounts. Tick ingredients off as you gather them.
- **Add ingredient** opens a picker of common ingredients (🌾 flour, 🧈 butter, 🥚 eggs, 🧄 garlic…) or your own.
  Set the amount with − / + and pick a unit (g, kg, ml, l, tsp, tbsp, cup, pinch, cloves, slices, handful, oz, lb).
- **Untick all** resets the list for next time.
- Every ingredient gets a little picture (🌾 flour, 🥚 eggs, 🧅 onion…), in most languages.

**Paste and process:** hold **+** → **Recipe**, paste any recipe text under the title (English, German, Spanish, French, Italian,
Portuguese, Dutch, Polish, Russian, Turkish, Japanese, Chinese, Korean…) and tap **✨ Process**. Peel sorts it into servings,
ingredients and numbered steps. Any note can be converted the same way with ⋮ → **Turn into a recipe**.

<p align="center"><img src="docs/screenshots/recipe-process.png" width="200" alt="A processed recipe with ingredient icons"></p>

## Your library: books, movies, shows

Hold **+** → **Book** or **Movie or show**, search, and tap one to add it (books from Open Library, movies and shows from Apple's catalogue).
Or share a link from Goodreads, Fable, Letterboxd, IMDb, Trakt or Simkl.

- Each one shows its cover, author or director, year, length and summary.
- **Want to read / Reading / Read** (or **Watchlist / Watching / Watched**), with the start and finish dates filled in for you.
- **Stars** with halves (tap the left half of a star for ½), and room for your own thoughts underneath.
- The **Books** and **Movies & Shows** shelves on the home screen filter by status, like a watchlist.

<p align="center">
<img src="docs/screenshots/book.png" width="200" alt="A book note">&nbsp;
<img src="docs/screenshots/library.png" width="200" alt="The library">
</p>

## Diary, bucket lists, chord sheets

- **Diary entry:** the date as a heading (‹ › to move it) and a mood to tap (😊 🥰 😌 😴 🤔 😢 😤 🤩). The Diary shelf keeps them in order.
- **Bucket list:** a progress bar, and when you tick something off Peel writes the day you did it: `· done 18 Nov 2026`.
- **Chord sheet:** chords written `[Am]` show as bold chords over a monospace sheet. **♭ / ♯** transposes the whole song, and key and capo are kept.
  Share an Ultimate Guitar link to bring a song in.

Every note can also have its own **icon** (⋮ → *Choose an icon*).

## Tags

Tags are coloured chips with an emoji: ⭐ important, 💡 idea, 💼 work, 🏠 home, 🛒 shopping, 💌 personal, 🍳 recipe, and any you make.
Tap the tag icon on a note to add some. **Hold a tag** to rename it, recolour it, change its emoji, or delete it.
Peel also adds a few by itself: 🌐 web, 🎬 video, 📸 screenshot, 🖼 picture, ✅ to‑do.
Filter your notes by tapping a tag along the top.

## Settings

Tap the ⚙ next to the sync pill. The same choices as Peel on the Mac, in groups:

| Group | Settings |
|---|---|
| **Appearance** | **Style**: Glass (frosted, see‑through notes), Cute (real sticky notes with washi tape and folded corners) or Serious (clean white cards) · **Light or dark**: Auto (follows your phone), Light, Dark · **Font**: Rounded, Handwritten, Chalkboard, Marker, Typewriter, Bookish · **Text size**: S–XL · **Paper**: plain, dots, grid |
| **Notes** | note size (cards per row) · sort (recently edited, newest, title A–Z, colour) · the colour new notes start as, or 🎲 a surprise colour each time |
| **Editing** | when the format bar shows: while typing, always, never |
| **Sync** | pairing with your Mac |
| **Updates** | check every day · check now |

Glass in the dark is a deep frosted glass, and Cute in the dark is the Mac's *Midnight*. The widgets follow along.

<p align="center">
<img src="docs/screenshots/cute.png" width="200" alt="Cute style">&nbsp;
<img src="docs/screenshots/serious.png" width="200" alt="Serious style">&nbsp;
<img src="docs/screenshots/dark.png" width="200" alt="Dark glass">&nbsp;
<img src="docs/screenshots/widgets.png" width="200" alt="Widgets">
</p>

## Widgets

- **Peel note**: shows the note you choose, and its checkboxes tick right on your home screen. Hold it → reconfigure to pick another note.
- **New Peel note**: a row of paper colours. Tap one and you're writing a new note in that colour.

## Sync between Mac and phone

- **No accounts.** The Mac announces itself on your Wi‑Fi (Bonjour), and the phone finds it.
- **Pair once.** Both screens show the same 6‑digit code. If they match, tap Pair on each.
  After that everything is encrypted with a key only your two devices know.
- **Each note merges separately.** If you tick a box on your phone while editing another line on the Mac, both changes are kept.
  If you both rewrote the same line, nothing is lost: you get a copy marked 📱.
- **Pictures and videos travel too** (videos up to about 28 MB).
- **Live while open**, a couple of seconds after you edit, right after a widget tick, and every 15 minutes in the background on Wi‑Fi.
- **Away from home** your phone keeps working on its own copy and catches up when you're back.

It only syncs when both devices are on the same Wi‑Fi. Guest and school networks often stop devices from seeing each other:
then use your home Wi‑Fi or your phone's hotspot, or type the Mac's address shown in Peel's Phone settings.
The full protocol is in [docs/SYNC.md](docs/SYNC.md).

## Build it yourself

### Android

Needs JDK 17 and the Android SDK (platform 35):

```bash
cd android
./gradlew assembleRelease        # → app/build/outputs/apk/release/app-release.apk
./gradlew testDebugUnitTest      # markup, recipes, importing, video links, versions
```

Updates install over the old app only if they're signed with the same key, so keep the signing key you build releases with.

Try sync without a Mac using the stand‑in server (it works on its own copy of the notes):

```bash
python3 android/tools/mock_mac.py --data /tmp/peel-mock --seed android/tools/demo-notes.json --seed-tags android/tools/demo-tags.json --advertise
python3 android/tools/test_protocol.py --port 52814 --data /tmp/peel-mock
```

### Mac

The Mac app's source and a `build.sh` that needs only the Xcode Command Line Tools will be added with the Mac release.

## Project layout

```
android/                 Kotlin + Jetpack Compose app
  app/src/main/java/local/peel/android/
    model/               notes (kept as raw JSON, so new fields survive), markup, colours, recipes and importing, video links
    data/                notes, tags, pictures and sync bookkeeping on the phone
    clip/                Share → Peel: the clipper and its little card
    sync/                encryption, Bonjour discovery, pairing, the sync loop
    ui/                  home grid, note editor, recipe panel, video player, settings, pairing
    widget/              home-screen widgets (Glance)
    Updater.kt           checks this repo's releases for a newer Peel.apk
  tools/                 mock Mac server, protocol test, demo notes
docs/
  SYNC.md                the Mac ↔ phone sync protocol
  MAC-PARITY.md          what both apps do the same way, and the note fields they share
  screenshots/
```
