<div align="center">

# Peel

**Soft little sticky notes for Mac and Android, kept in sync over your own Wi‑Fi.**

Pastel papers · round checkboxes · highlighter pens · recipes that scale · home‑screen widgets · no accounts, no cloud

[**⬇ Download for Android (Peel.apk)**](https://github.com/d1v4nchik/peel-notes/releases/latest/download/Peel.apk) ·
[All releases](https://github.com/d1v4nchik/peel-notes/releases) ·
Peel for Mac: *coming to Releases soon*

<br>

<img src="docs/screenshots/home.png" width="200" alt="Your notes, in the Glass theme">&nbsp;
<img src="docs/screenshots/editor.png" width="200" alt="Editing a note">&nbsp;
<img src="docs/screenshots/recipe.png" width="200" alt="A recipe, scaled for 4 people">&nbsp;
<img src="docs/screenshots/widgets.png" width="200" alt="Home-screen widgets">

</div>

---

## Contents

- [What Peel is](#what-peel-is)
- [Install](#install)
- [Writing notes: the formatting guide](#writing-notes-the-formatting-guide)
- [Recipes](#recipes)
- [Tags](#tags)
- [Make it yours: settings](#make-it-yours-settings)
- [Widgets](#widgets)
- [Sync between Mac and phone](#sync-between-mac-and-phone)
- [Build it yourself](#build-it-yourself)
- [Project layout](#project-layout)

## What Peel is

Peel is a sticky‑notes app that tries to feel like real paper: soft colours, rounded type, and no visible markup.
You type plain text with a few light symbols, and Peel styles it as you go: `☐ milk` becomes a round checkbox you can tick,
`**bold**` turns bold, and the stars disappear.

- **On the Mac** your notes float on the desktop as stickies, always on top, and tuck into a saved list.
- **On Android** they live in a calm grid, with widgets on your home screen.
- **Between them** they sync directly over your home Wi‑Fi. Nothing goes through a server, and there's no account to make.

## Install

### Android

1. On your phone, open [**Peel.apk**](https://github.com/d1v4nchik/peel-notes/releases/latest/download/Peel.apk) (or the latest release).
2. Tap the downloaded file. If Android asks, allow **Install unknown apps** for your browser (once).
3. Open Peel. To sync, tap the pill at the top right → your Mac → check the code → **Yes, pair**.

Works on Android 8.0 and newer.

### Mac

Peel for Mac will be published here as **Peel.dmg** in the next release.
Open the DMG, drag Peel to Applications, then right‑click it → **Open** the first time
(it isn't signed with an Apple developer certificate, so macOS asks once).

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

### Pictures

Add a picture to any note (⋮ → *Add a picture* on Android). It shows at the top of the note and syncs with it.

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

On Android, any note with the 🍳 **recipe** tag, a `Serves 4` line or an `Ingredients` heading gets a little recipe panel:

- **Cooking for − 4 +** rescales every amount for the number of people you're cooking for:
  `250 g flour` → `375 g` for 6, `750 g` → `1.5 kg`, `½ tsp` → `1 tsp`, `1 cup` → `1½ cups`, `2–3 eggs` → `4–6 eggs`.
  The note itself keeps the original amounts.
- **Cook** switches to a clean read‑only view with the scaled amounts. Tick ingredients off as you gather them.
- **Add ingredient** opens a picker of common ingredients (🌾 flour, 🧈 butter, 🥚 eggs, 🧄 garlic…) or your own.
  Set the amount with − / + and pick a unit (g, kg, ml, l, tsp, tbsp, cup, pinch, cloves, slices, handful, oz, lb).
- **Untick all** resets the list for next time.

Start a new one from the **+** button: hold it and choose **Recipe**.

## Tags

Tags are coloured chips with an emoji: ⭐ important, 💡 idea, 💼 work, 🏠 home, 🛒 shopping, 💌 personal, and any you make.
Tap the tag icon on a note to add some. **Hold a tag** to rename it, recolour it, change its emoji, or delete it.
Peel also adds a few by itself: 🌐 web (clipped pages), 📸 screenshot, 🖼 picture, ✅ to‑do (has open checkboxes).
Filter your notes by tapping a tag along the top.

## Make it yours: settings

The same choices as Peel on the Mac (tap the sync pill → **Settings**):

| Setting | Options |
|---|---|
| **Theme** | **Glass** (frosted, see‑through notes over a soft wash), **Sticky** (full colour paper), **Midnight** (dark plum paper, pastel ink), **Auto** (Glass by day, Midnight at night) |
| **Font** | Rounded · Handwritten · Chalkboard · Marker · Typewriter · Bookish |
| **Text size** | S · M · L · XL |
| **Paper** | Plain · Dots · Grid |
| **Note size** | Small (3 per row) · Medium (2) · Large (1) |
| **Sort notes by** | Recently edited · Newest first · Title A–Z · Colour |
| **Format bar** | While typing · Always · Never |
| **New notes start as** | any paper colour |

The widgets follow the theme too.

<p align="center">
<img src="docs/screenshots/settings.png" width="200" alt="Settings">&nbsp;
<img src="docs/screenshots/midnight.png" width="200" alt="Midnight theme">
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
- **Live while open**, a couple of seconds after you edit, right after a widget tick, and every 15 minutes in the background on Wi‑Fi.
- **Away from home** your phone keeps working on its own copy and catches up when you're back.

It only syncs when both devices are on the same Wi‑Fi (guest and school networks sometimes block this).
The full protocol is in [docs/SYNC.md](docs/SYNC.md).

## Build it yourself

### Android

Needs JDK 17 and the Android SDK (platform 35):

```bash
cd android
./gradlew assembleRelease        # → app/build/outputs/apk/release/app-release.apk
./gradlew testDebugUnitTest      # markup and recipe tests
```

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
    model/               notes (kept as raw JSON, so new fields survive), markup rules, colours, recipes
    data/                notes, tags, pictures and sync bookkeeping on the phone
    sync/                encryption, Bonjour discovery, pairing, the sync loop
    ui/                  home grid, note editor, recipe panel, settings, pairing
    widget/              home-screen widgets (Glance)
  tools/                 mock Mac server, protocol test, demo notes
docs/
  SYNC.md                the Mac ↔ phone sync protocol
  screenshots/
```
