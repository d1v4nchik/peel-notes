# Peel for Android

Kotlin + Jetpack Compose, with Glance for the home‑screen widgets. See the [main README](../README.md) for what it does,
and [docs/SYNC.md](../docs/SYNC.md) for how it talks to the Mac.

## Build

Needs JDK 17 and the Android SDK (platform 35). Point Gradle at the SDK with `local.properties` (`sdk.dir=/path/to/Android/sdk`)
or `ANDROID_HOME`, then:

```bash
./gradlew assembleRelease     # → app/build/outputs/apk/release/app-release.apk
./gradlew testDebugUnitTest   # markup, tables, tags, recipe scaling and importing, video links, versions
```

The release build is signed with the local debug key so it installs straight away. Use your own signing key to publish to a store.

## Install on a phone

- **USB:** turn on Developer options → USB debugging, plug in, then `adb install -r app/build/outputs/apk/release/app-release.apk`
- **No cable:** download `Peel.apk` from the repo's Releases page on the phone and open it.

## Code map

| | |
|---|---|
| `model/Note.kt` | a note backed by its raw JSON, so fields from newer Mac versions survive a round trip |
| `model/Markup.kt` | Peel's markup rules (the same as the Mac): lines, inline styles, tables |
| `model/Colors.kt` | papers, highlighter pens, tag colours |
| `model/Recipe.kt` | spotting recipes, scaling amounts, the ingredient pantry, and importing recipes from recipe sites and captions |
| `model/Embed.kt` | recognising YouTube, Instagram, TikTok, Pinterest, X and Substack links, and video files |
| `model/Kinds.kt` | note icons, books/movies/shows, diary, bucket lists, chord sheets, library shelves |
| `clip/` | Share → Peel: turns links, text, pictures and videos into notes; book and movie search (`Sources.kt`) |
| `Updater.kt` | checks the repo's releases for a newer `Peel.apk` and hands it to Android's installer |
| `data/Store.kt` | notes, tags, pictures and sync bookkeeping on disk |
| `sync/` | X25519 pairing with a 6‑digit code, AES‑GCM sealing, Bonjour discovery, the sync loop |
| `ui/` | home grid and shelves, line‑by‑line editor, recipe panel, library and diary headers (`LibraryUi.kt`), embeds, settings, pairing |
| `widget/` | the note widget (tickable checkboxes) and the quick new‑note widget |
| `tools/` | `mock_mac.py` (a stand‑in Mac), `test_protocol.py`, demo notes |
