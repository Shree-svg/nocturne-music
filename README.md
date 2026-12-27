<div align="center">

<img src="https://raw.githubusercontent.com/Shree-svg/nocturne-music/main/GridMusic/Assets.xcassets/AppIcon.appiconset/icon-1024.png" width="128" alt="Nocturne Music app icon">

# Nocturne Music

**A personal iPhone music player, built for listening at night.**

[![Build](https://github.com/Shree-svg/nocturne-music/actions/workflows/build.yml/badge.svg)](https://github.com/Shree-svg/nocturne-music/actions/workflows/build.yml)
![iOS 17+](https://img.shields.io/badge/iOS-17%2B-black)
![Swift 5](https://img.shields.io/badge/Swift-5-orange)
![Xcode 26](https://img.shields.io/badge/Xcode-26-blue)

[Features](#features) · [Quick start](#quick-start) · [Setup](#what-you-need) · [Privacy](#privacy) · [Limitations](#honest-limitations)

</div>

## About

Nocturne brings your own audio files, imported playlists, podcasts and YouTube-linked songs into one player. It has a calm look: near-black ink in dark mode, warm paper-white in light mode, an amber accent by default and colour drawn from album artwork.

It has no app ads, paywall or Nocturne account. It starts with an empty library, and you build it from your own music. You install it yourself from Xcode.

<p align="center">
  <img src="https://raw.githubusercontent.com/Shree-svg/nocturne-music/main/docs/screenshots/home.png" width="240" alt="Home — light">
  <img src="https://raw.githubusercontent.com/Shree-svg/nocturne-music/main/docs/screenshots/player.png" width="240" alt="Player — dark">
  <img src="https://raw.githubusercontent.com/Shree-svg/nocturne-music/main/docs/screenshots/library.png" width="240" alt="Library — light">
</p>

<p align="center"><em>Design previews of the current build (Home, Player, Library).</em></p>

## Features

| | |
|---|---|
| **Players** | 5 styles: Bold, Standard, Material, Vinyl and Retro click-wheel |
| **Look** | Light and dark modes, 20 accent colours, custom background picture |
| **Listening** | Synced lyrics, sleep timer, 10-band equalizer (local files) |
| **Sources** | Local audio files, podcasts, in-app YouTube embed |
| **Discover** | Charts by country, Quick Picks, moods and genres, search (30-second previews) |
| **Import** | CSV, pasted tracklists, Apollo backups, Spotify, Apple Music, TuneMyMusic files |
| **iOS extras** | Home and Lock Screen widgets, Live Activity, Dynamic Island |

## Quick start

```bash
git clone https://github.com/Shree-svg/nocturne-music.git
cd nocturne-music
open GridMusic.xcodeproj
```

Set your bundle ID and signing team ([Step 2](#step-2--make-it-yours-bundle-id--signing)), choose your iPhone and press **▶ Run**.

## Project structure

```text
GridMusic/         App source (Swift)
NocturneWidgets/   Widget and Live Activity extension
tools/             Icon generation script
FEATURE_PARITY.md  Feature-by-feature status
```

---

## What you need

- A **Mac** with **Xcode 26** (free from the Mac App Store). Xcode 26
  is needed because the glass player controls use iOS 26 APIs; older
  Xcode will show build errors mentioning `glassEffect`.
- An **iPhone on iOS 17 or later**.
- Your **Apple ID** (a free one is fine — no paid developer account
  needed for the basic app; see the Apple Music / CarPlay notes).
- A USB cable, or the iPhone and Mac on the same Wi-Fi.

---

## Step 1 — Get the code and open the project

1. Clone this repository (or use **Code → Download ZIP** on GitHub
   and unzip it).
2. Open the folder and double-click **`GridMusic.xcodeproj`**.
   (The project keeps its original internal name "GridMusic"; the app
   on your phone is called **Nocturne**.)
3. Wait for Xcode to finish indexing (top bar activity stops).

## Step 2 — Make it yours: bundle ID + signing

iOS apps need a unique ID ("bundle ID"). This build ships with the
placeholder `com.example.nocturne` — change it to something unique
that is yours, e.g. `com.yourname.nocturne`. There are **three**
places that must agree:

1. **App bundle ID:** click the **GridMusic** project in the left
   sidebar → select the **GridMusic** target → **Signing &
   Capabilities** → change **Bundle Identifier** to yours.
2. **Widget bundle ID:** select the **NocturneWidgets** target →
   **Signing & Capabilities** → set its Bundle Identifier to your app
   ID plus `.NocturneWidgets` (e.g. `com.yourname.nocturne.NocturneWidgets`).
3. **App Group** (lets the widgets see what's playing): the group is
   `group.com.example.nocturne`. Change it to `group.` + your bundle
   ID in **four** places:
   - `GridMusic/Nocturne.entitlements`
   - `GridMusic/CarPlay.entitlements`
   - `NocturneWidgets/NocturneWidgets.entitlements`
   - `GridMusic/SharedWidgetData.swift` (the `appGroupID` line)
   Then in **Signing & Capabilities** for both targets, under
   **App Groups**, tick the group with the new name (click **+** if
   it isn't listed). If Xcode refuses the App Group on a free Apple
   ID, you can remove the capability from both targets instead — the
   app still works, widgets just show placeholders.

Then signing, for **both** targets (GridMusic and NocturneWidgets):

4. Tick **Automatically manage signing**.
5. **Team:** choose your personal Apple ID team. If it's not listed,
   add it first: Xcode → **Settings → Accounts → +** → sign in with
   your Apple ID, then come back and pick it.

> Keep the project in **Swift 5 language mode** (it already is).
> Don't switch it to Swift 6 — that turns warnings into errors.

## Step 3 — Install on your iPhone

1. On the iPhone: **Settings → Privacy & Security → Developer Mode**
   → turn it **On** → restart when asked → confirm **Turn On**.
   (Developer Mode only appears after the phone has been connected
   to Xcode once; if you don't see it, plug the phone into the Mac,
   open Xcode, then look again.)
2. Connect the iPhone to the Mac (cable, or same Wi-Fi + trust the
   computer on the phone prompt).
3. In Xcode's top bar, choose your iPhone as the run destination
   (instead of a simulator).
4. Press **▶ Run**. First build takes a few minutes.
5. First launch only: on the iPhone go to **Settings → General →
   VPN & Device Management** → tap your developer certificate →
   **Trust**. Then open **Nocturne** from the Home Screen.

**7-day rule (free Apple ID):** the app stays signed for 7 days,
then stops opening. Just connect the phone and press **▶ Run** in
Xcode again to refresh it. Your library, playlists and settings
survive as long as you don't delete the app. (A paid Apple Developer
account extends this to a year, but is not required.)

---

## Step 4 — Get your music in

<details>
<summary>Show details</summary>

First launch is an empty library — that's expected. Pick any mix of
these, all under the **Library** tab:

### A. Apollo Music backup (if you use Apollo)

1. In Apollo Music: **Profile → Backup & Restore** → export/share
   the backup file (a `.zip` containing `backup.json`).
2. Save it to Files / AirDrop it to your iPhone.
3. In Nocturne: **Library → Import Apollo Backup (CSV / JSON / ZIP)**
   → pick the file → check the preview (playlists, counts) →
   **Import**. Playlists, favourites and history come across with
   artwork and exact YouTube links, so songs play in full in-app.

### B. CSV playlist

**Library → Import Apollo Backup** also accepts CSV files, or use
**Library → Import Playlist (CSV / Paste)**. A simple format:

```csv
playlist,title,artist,video_id,youtube_url
My Mix,Blinding Lights,The Weeknd,4NRXx6U8ABQ,https://music.youtube.com/watch?v=4NRXx6U8ABQ
My Mix,Levitating,Dua Lipa,TUVcZfQe-Kw,https://music.youtube.com/watch?v=TUVcZfQe-Kw
```

Columns like `title`, `artist`, `video_id`, `youtube_url`,
`artwork_url`, `playlist` are recognised (many synonyms, comma /
semicolon / tab, quoted fields). Rows with a YouTube `video_id` play
in full in-app; title/artist-only rows open a YouTube Music search
until matched.

### C. Paste a tracklist

**Library → Import Playlist (CSV / Paste)** → paste lines like:

```text
The Weeknd - Blinding Lights
Dua Lipa - Levitating
```

One song per line, `Artist - Title`. These import as a playlist you
can then match/link.

### D. Your own audio files (best quality, offline, EQ)

**Library → Import Audio Files** → pick MP3/M4A/FLAC etc. from
Files. These play **offline at original quality**, the **10-band
equalizer applies** to them, and they keep true background /
lock-screen playback. This is the main way to listen to complete
tracks you own.

### E. Spotify playlists

Needs a free Spotify Developer app of your own (2 minutes):

1. Go to **developer.spotify.com/dashboard**, log in with your
   Spotify account, accept the Developer Terms.
2. **Create app** → name it `Nocturne Music`, any description.
3. **Redirect URI:** `nocturne://spotify-callback` (exactly this).
4. **Bundle ID:** your app bundle ID from Step 2. Tick **Web API**.
   Save.
5. Copy the **Client ID** (you do **not** need the Client Secret —
   never share that with anyone).
6. In Nocturne: **Settings → Connections → Spotify** → paste the
   Client ID → **Connect Spotify** → approve.
7. **Library → Import from Spotify** → pick from your playlists, or
   paste any Spotify playlist link → preview → import.

⚠️ Spotify's Development Mode may require the app owner to have
**Spotify Premium**. If Connect/import fails with a Premium or
development-mode error, that's Spotify's rule, not a bug — use the
CSV/paste import instead, or subscribe if you want it.

### F. Apple Music playlists

**Library → Import from Apple Music** → allow access → pick from
your library playlists, or paste an Apple Music playlist link.

⚠️ Apple Music import uses MusicKit, which may need to be enabled
for your bundle ID in the Apple Developer portal — that generally
requires a **paid** Apple Developer account. On free signing it may
fail with a clear message; the CSV/paste import is the fallback.

### G. Just explore

Home has **charts by country**, Quick Picks, moods/genres and
**Search** — these play official **30-second previews** (labelled
"Preview"), and **Podcasts** streams full episodes from their RSS
feeds. No setup needed.

### H. Transfer with TuneMyMusic (any service, via CSV)

**Library → Transfer with TuneMyMusic** (also a **TuneMyMusic**
section inside each playlist). TuneMyMusic has no import/auto-sync
API, so it works as a bridge — free for up to **500 tracks** on
their free plan:

1. **Bring music in:** on **tunemymusic.com**, transfer from
   Spotify / Apple Music / YouTube Music / Deezer / etc., then
   export the result as **CSV or TXT**.
2. Back in Nocturne: **Library → Import Apollo Backup (CSV / JSON /
   ZIP)** or **Import Playlist (CSV / Paste)** → pick that file.
3. **Send music out:** per playlist, **Export CSV**
   (`playlist,title,artist,video_id,youtube_url,artwork_url,type`)
   or **Copy tracklist** (`Artist - Title` lines) — free — then
   upload/paste it on TuneMyMusic to rebuild the playlist on
   another service. The TuneMyMusic sheet can export all playlists
   as one CSV too.
4. **Share link (optional):** **Create share link** uses
   TuneMyMusic's official share-music API and returns a link anyone
   can open to save your playlist to their service. It needs a
   **TuneMyMusic Premium API key**: paste yours in **Settings →
   Connections → TuneMyMusic share links**. The key is stored in
   the iPhone Keychain only, never in backups. No key = use the
   free CSV route; the app says so plainly.

</details>

## Step 5 (optional) — Full songs in-app: how it works

<details>
<summary>Show details</summary>

Songs with an exact YouTube link play the **full official video
inside Nocturne** through YouTube's official embed player: queue,
next/previous, seek bar, synced lyrics and a **Video / Artwork**
toggle in the player all work.

Honest limits, because it's YouTube's player:

- **Ads may play** — they're YouTube's, nothing is ad-stripped.
- **Background / lock-screen playback of embeds is restricted by
  YouTube** and may pause when you leave the app. Local files and
  podcasts keep true background playback.
- A few videos have **embedding disabled** by their owner; those
  show an **Open in YouTube** button instead.

Prefer the old behaviour? **Settings → Playback → Play full songs
in app** off = tapping a song opens YouTube instead.

</details>

## Step 6 (optional) — Widgets & Live Activity

<details>
<summary>Show details</summary>

- **Home Screen widgets:** long-press Home Screen → **+** → search
  **Nocturne** → **Now Playing** (small/medium, with working
  play/pause/next buttons) or **Playlists** (tap to jump into a
  playlist).
- **Lock Screen widgets:** customise the Lock Screen → add the
  Nocturne accessory widget.
- **Live Activity / Dynamic Island:** starts automatically when a
  track plays, with artwork, progress and play/pause + next.
  Toggle: **Settings → Playback → Live Activity**. If it never
  appears, check iPhone **Settings → Nocturne → Live Activities**
  is allowed, and that you signed the NocturneWidgets target with
  the same team + App Group (Step 2).

</details>

## Step 7 (optional) — YouTube auto-sync

<details>
<summary>Show details</summary>

Make songs you add to a playlist in Nocturne also appear in the
matching YouTube Music playlist. This needs your own free Google
Cloud project (no billing):

1. Go to **console.cloud.google.com**, sign in with **the Google
   account that owns your YouTube playlists** (important — see
   Personal mode below), and create a project, e.g. `Nocturne`.
2. **APIs & Services → Library** → enable **YouTube Data API v3**.
3. **APIs & Services → OAuth consent screen** → choose **Personal**
   mode (creator-only). Do **not** choose External/Testing — Google
   expires those logins after 7 days and sync silently stalls.
   Personal mode only works when the project creator is the
   playlist owner, which is why step 1's account matters.
4. **APIs & Services → Credentials → Create credentials → OAuth
   client ID → iOS** → bundle ID = your app bundle ID from Step 2.
5. Copy the **Client ID**. In Xcode, open `GridMusic/Info.plist` →
   **URL Types** → the Google entry's scheme is
   `com.googleusercontent.apps.REPLACE-WITH-YOUR-CLIENT-ID-PREFIX` —
   replace the placeholder part with the prefix of your Client ID
   (the part before `.apps.googleusercontent.com`), i.e. the scheme
   is your Client ID reversed. Rebuild/run the app once.
6. In Nocturne: **Settings → Connections → YouTube** → paste the
   Client ID → **Connect YouTube** → approve.
7. Link a playlist: open it in Library → **YouTube Music** section
   → paste your YouTube playlist link/ID → turn sync on.

From then on, manually adding a song to a linked playlist queues it
(works offline / before connecting) and adds it to YouTube via the
official API. **Deletions are never synced** — removing a song in
Nocturne never removes it from YouTube, so nothing can be lost by
accident. Bulk imports don't sync either; only manual adds do.

</details>

## CarPlay (prepared, needs Apple's permission)

<details>
<summary>Show details</summary>

The CarPlay interface code is in the app but switched off: Apple
only allows CarPlay audio apps with the
`com.apple.developer.carplay-audio` entitlement, granted on request
to **paid** developer accounts. Enabling it before it's granted
breaks signing. If you get it granted:

1. Request access at developer.apple.com → CarPlay (audio app type,
   your bundle ID).
2. In Xcode, set the GridMusic target's **Code Signing
   Entitlements** to `GridMusic/CarPlay.entitlements`.
3. Add to `GridMusic/Info.plist`, inside
   `UIApplicationSceneManifest` → `UISceneConfigurations`, a
   `CPTemplateApplicationSceneSessionRoleApplication` array with one
   dict: `UISceneConfigurationName` = `CarPlay`,
   `UISceneDelegateClassName` =
   `$(PRODUCT_MODULE_NAME).CarPlaySceneDelegate`.
4. Build, connect to CarPlay — Nocturne appears in the app list.
   Until then, **AirPlay** from the player works today.

</details>

## Troubleshooting

<details>
<summary>Show details</summary>

- **"Untrusted Developer" / app won't open:** Settings → General →
  VPN & Device Management → trust your certificate (Step 3.5).
- **App stopped opening after a week:** free signing expired —
  connect to the Mac and press **▶ Run** again. Data is kept.
- **Signing errors / "bundle ID is taken":** change the bundle IDs
  (Step 2, all three places) to something unique, same team on both
  targets, Automatically manage signing on.
- **Build errors mentioning `glassEffect`:** your Xcode is older
  than 26 — update Xcode from the Mac App Store.
- **Developer Mode missing:** connect the iPhone to the Mac with
  Xcode open once, then Settings → Privacy & Security →
  Developer Mode.
- **Widgets show placeholders:** sign NocturneWidgets with the same
  team, check the App Group name matches in both entitlements files
  and `SharedWidgetData.swift`, then play a track once.
- **Spotify Connect fails:** check the redirect URI is exactly
  `nocturne://spotify-callback`, the Client ID is pasted with no
  spaces, and remember the Spotify Premium development-mode limit.
- **Apple Music import fails:** likely the MusicKit/paid-account
  limit — use CSV/paste import.
- **A song won't play in-app:** embedding may be disabled for that
  video — use the **Open in YouTube** button, or import the file.
- **TuneMyMusic share link fails:** it needs a TuneMyMusic Premium
  API key saved in Settings → Connections; without one (or if the
  key is rejected), use Export CSV / Copy tracklist — both free.
  Importing always goes through their website + CSV export, as
  TuneMyMusic has no import API.
- **YouTube sync not adding:** check Settings → Connections shows
  Connected, the playlist is linked with sync on, and you used
  Personal mode with the playlist owner's account.

</details>

## Privacy

Your library, playlists, favourites and history live **on your
phone** (a JSON file in the app folder). There is no Nocturne
account or server. Spotify/Google tokens and the optional TuneMyMusic API key are
stored in the iPhone **Keychain**; Client IDs are public identifiers, not secrets.
Searches, charts, lyrics and embeds talk to Apple, LRCLIB and
YouTube respectively, the same as using those services directly.
Backup export (Settings → Backup & Restore) covers playlists/
favourites/history/settings — not the audio files themselves.

## Honest limitations

- Catalogue search/charts are **30-second previews**, not full
  tracks. Full songs = your files, podcasts, or the YouTube embed.
- **EQ applies to local files only** (Apple's stream player has no
  EQ hook).
- Endless Music / Smart Shuffle matching is **same-artist based**,
  not a recommendation engine.
- Free Apple ID signing expires every **7 days** (press Run again).


### Ads, downloads and background playback

- **Ads**: Nocturne itself has no ads. Ads inside the YouTube embed
  player are YouTube's and cannot be removed. Turn on
  **Settings → Playback & Ads → Prefer ad-free playback (artwork)**
  to use the ad-free preview/podcast stream + artwork wherever a
  song offers both. Local files, downloads and previews are ad-free.
- **Downloads**: podcast episodes and direct audio-file links you
  own can be downloaded for offline playback (long-press a track →
  Download for Offline Playback, or the download button in the
  player). Catalogue, YouTube, Spotify and Apple Music songs cannot
  be downloaded.
- **Background**: local files, downloaded episodes, podcasts and
  previews keep playing in the background with lock-screen controls.
  YouTube embeds may pause in the background (YouTube's restriction);
  use Picture-in-Picture from the video controls to keep an embed
  playing over other apps. In Artwork view, tap the artwork or the
  round play/pause button to control playback.
