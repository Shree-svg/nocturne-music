# Apollo Music → Nocturne Music: Feature Parity

Nocturne Music is an original personal-use app inspired by Apollo Music's feature
set. It copies no Apollo code, assets or branding, cracks no paywall, and
streams/downloads no YouTube audio. Everything in Nocturne Music is unlocked by
design — there are no ads and no Premium tier.

Status key: **Implemented** = works in v1 · **Partial** = UI/local logic
works, with a stated limit · **Not possible** = cannot be done legitimately
in a personal sideloaded app.

## Player styles

| Apollo feature | Nocturne Music | Notes |
|---|---|---|
| Bold full-screen artwork player + gestures | Implemented | Swipe left/right = next/previous, swipe down = close, double-tap = favourite |
| Standard player | Implemented | Large flat artwork, plain source line under it |
| Material big controls | Implemented | Ink disc behind round artwork, oversized play button, flat background |
| Vinyl turntable + accent colours | Implemented | Spinning record; 20 muted, print-like accent colours (amber by default) applied app-wide |
| Retro pocket player, click wheel, centre press | Implemented | Drag wheel vertically to scroll the queue, centre button plays the highlighted track, MENU/prev/next/play-pause on the wheel |
| Retro 14 body colours, light/dark screen | Implemented | Colour dots + dark-screen toggle in the Retro player |
| Style-picker previews | Implemented | Settings → Player Style shows a preview card per style |

## Discover

| Apollo feature | Nocturne Music | Notes |
|---|---|---|
| Charts: top songs by country | Implemented | Apple Music RSS charts; country picker (India, US, UK, Pakistan, Bangladesh, Nepal, Sri Lanka, UAE, Canada, Australia). Tap = official 30-sec preview |
| Trending videos chart | Partial | No video chart — Nocturne Music is audio-only; top-songs chart covers the same need |
| Quick picks from listening history | Implemented | Catalogue previews from your most-played artists |
| Moods & genres | Implemented | 10 mood/genre tiles on Home |
| Home page user can rearrange | Implemented | Home toolbar button: drag to reorder sections, toggle each on/off |
| Podcasts search + episodes | Implemented | iTunes podcast search; full episodes stream from each podcast's RSS feed |
| Fast search + suggestions | Implemented | Live suggestions while typing |
| Recent searches | Implemented | Saved locally, clearable |

## Keep going

| Apollo feature | Nocturne Music | Notes |
|---|---|---|
| Endless music (similar songs continue) | Partial | When the queue ends, related catalogue previews / local tracks by the same artist are appended. Related = same-artist matching, not Apollo's YouTube autoplay mix |
| Smart Shuffle (mix related into queue) | Partial | Related previews/local tracks are interleaved into the upcoming queue; same matching limit as above |
| Background + lock-screen playback | Implemented | Background audio mode, Now Playing info, remote commands (play/pause/next/previous/seek/±15s) |
| Resume where you left off | Implemented | Queue, track and position persist across app restarts |
| Sleep timer | Implemented | 5–60 minutes, in the player |
| Playback speed | Implemented | 0.75×–2×, pitch-preserved for local files |

## Lyrics

| Apollo feature | Nocturne Music | Notes |
|---|---|---|
| Synced scrolling lyrics | Implemented | LRCLIB public API, cached on-device |
| Tap a line to seek | Implemented | For timed lyrics |
| Plain-lyrics fallback | Implemented | Shown unscrolled when no timed version exists |

## Library

| Apollo feature | Nocturne Music | Notes |
|---|---|---|
| Like songs | Implemented | Favourites, long-press or heart in player |
| Unlimited playlists | Implemented | Create as many as you like |
| Sort by title / artist | Implemented | Playlist options + local files |
| Drag to reorder | Implemented | Edit mode in playlist |
| Merge playlists | Implemented | Long-press a playlist → Merge Playlist |
| Listening history | Implemented | Last 100 tracks |
| Add device songs for offline | Implemented | Import audio files from Files; they play offline, full length, with EQ |
| Playlist import from CSV | Implemented | Library → Import Apollo Backup (CSV / JSON / ZIP), or Import Playlist (CSV / Paste) for pasted "Title,Artist" lines |
| Apollo backup import | Implemented | Accepts Apollo's backup .zip as shared (backup.json extracted on-device), backup.json, and CSV exports (`playlist,title,artist,video_id,youtube_url,artwork_url,type` plus header synonyms, comma/semicolon/tab, quoted fields, UTF-8/UTF-16/Latin-1). Preview before importing; playlists merge by name with dedupe, Favorite → Favourites, history → Listening History, artwork + exact YouTube link preserved, dark theme/colour/shuffle applied |
| Preloaded library | Not in shareable build | Starts empty; import your own Apollo backup/CSV, Spotify, Apple Music, paste or local files |
| Playlist import from Spotify | Implemented | Library → Import from Spotify: your playlists (paginated, artwork/counts) or paste a playlist link/URI/ID; preview then import as metadata with exact Spotify links, merge-by-name dedupe. Official Spotify Web API, OAuth PKCE; your "Nocturne Music" Spotify app already created 20 Dec 2026, Client ID prefilled in Settings → Connections (editable), tokens in Keychain. Spotify showed a Premium banner at creation, so Web API access may be limited until the account has Premium; in-app errors say so plainly |
| Playlist import from Apple Music | Partial | Library → Import from Apple Music via MusicKit: library playlists or paste a music.apple.com playlist link (pl.…), preview then import with exact Apple Music links. May need MusicKit enabled for the bundle ID (generally a paid developer account); free signing can fail authorisation, with paste-tracklist fallback |
| Playlist transfer via TuneMyMusic | Implemented (bridge + share API) | Library → Transfer with TuneMyMusic + per-playlist section: import bridge (transfer on tunemymusic.com, export CSV/TXT, import here; free plan up to 500 tracks), free Export CSV (`playlist,title,artist,video_id,youtube_url,artwork_url,type`) / Copy tracklist, Open TuneMyMusic. Create share link uses the official `POST api.tunemymusic.com/v2/api/share-music` endpoint (title/artist only) with the user's own Premium API key from Settings → Connections, Keychain-only, never in backups. No import/auto-sync API exists, so no live sync is claimed |
| Add song here → added to YouTube Music playlist | Implemented | Link any of your playlists by pasting its YouTube link/ID; nothing is pre-linked in the shareable build. Manual adds queue persistently (offline/before connecting OK) and sync via official YouTube Data API playlistItems.insert (50 quota units; auto-match search 100). 409 already-in-playlist = success, 401 refreshes once, quota/offline keeps queue with status. Deletions are NOT synced. Google OAuth PKCE with your own iOS Client ID + reversed-client-ID URL scheme added once in Xcode; tokens in Keychain |
| Featured playlist shortcut | Implemented | Shows your imported playlist once present; empty until then |

## Sound

| Apollo feature | Nocturne Music | Notes |
|---|---|---|
| 10-band equalizer | Partial | Fully working for imported local files (AVAudioUnitEQ). Streamed previews/podcasts use Apple's AVPlayer, which has no public EQ hook, so EQ does not affect streams |
| EQ presets | Implemented | Flat / Bass / Rock / Pop / Jazz / Vocal |
| Save custom sound settings | Implemented | Name and save your own EQ curves |
| Highest audio quality | Implemented | Local files play at original file quality; streams at source quality. Nothing is artificially capped |

## Fit your phone

| Apollo feature | Nocturne Music | Notes |
|---|---|---|
| Light / dark mode | Implemented | System / Light / Dark in Settings |
| Custom colours | Implemented | 20 muted accent colours; amber is the default |
| Custom background picture | Implemented | Pick a photo; used behind the player |
| Home-screen widgets (several styles) | Implemented | WidgetKit extension (`NocturneWidgets` target): Now Playing small/medium with interactive play/pause/next/previous (AppIntents), Playlists shortcut widget deep-linking into playlists, Lock Screen accessory widgets. Data via App Group `group.com.example.nocturne` |
| CarPlay | Prepared, not enabled | Full CarPlay scene code (playlist/recent lists, Now Playing) is in the app, but the `com.apple.developer.carplay-audio` entitlement must be granted by Apple first — enabling it before that breaks signing. `GridMusic/CarPlay.entitlements` + README steps to request and switch on. AirPlay works today |
| AirPlay | Implemented | Route picker in the player |
| App-icon variants incl. Vinyl | Implemented | Default (flat amber crescent + play triangle on ink) / Vinyl / Retro icons in Settings |
| Logo / branding | Implemented (original) | Flat amber crescent moon with a play triangle in its opening, on near-black ink. No gradient. All app-icon sizes and the in-app logo; Vinyl/Retro alternate icons kept. Home-screen name "Nocturne", full name Nocturne Music in-app. No Apollo assets/branding |
| Design | Implemented | Ink/paper surfaces, one amber accent, serif display titles, flat tiles and hairline dividers; colour comes from artwork. Liquid Glass (native glassEffect on iOS 26, quiet material fallback on iOS 17-25) is kept for floating chrome only — mini-player and player controls. Settings → Appearance → Liquid Glass toggle, default on. Needs Xcode 26 SDK to compile the native path |
| Holiday snow toggle | Implemented | Settings → Appearance |
| Backup & restore | Implemented | Export/import library JSON via Files/share sheet (audio files themselves are not inside the backup) |
| Dynamic Island / Live Activity | Implemented | ActivityKit now-playing Live Activity with artwork, progress, play/pause + next buttons; expanded/compact/minimal Dynamic Island. Settings → Playback → Live Activity toggle, default on |

## Money

| Apollo feature | Nocturne Music | Notes |
|---|---|---|
| Ads in free tier | Implemented (better) | No ads at all |
| Premium paywall (EQ, quality, styles, widgets) | Implemented (better) | Everything unlocked, nothing to buy |
| Full songs in-app | Implemented (official embed) | Songs with an exact YouTube link play the FULL official video inside Nocturne via YouTube's IFrame embed player (queue, seek, lyrics sync, video/artwork toggle). No scraping/downloading/ad removal: ads may play and background playback of embeds is YouTube-restricted. Apollo's stream-ripping remains deliberately not done |
