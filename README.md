<p align="center">
  <img src="docs/icon.png" width="128" alt="HeyListen! app icon">
</p>

<h1 align="center">HeyListen!</h1>

<p align="center">
  <b>SponsorBlock and ad muting for the YouTube app on your TV, in a native macOS menu bar app.</b><br>
  Sponsor reads get skipped, ads get muted or skipped, and you search, queue and control playback from your Mac. No phone, no Docker, no server.
</p>

<table align="center">
  <tr>
    <td align="center" valign="top"><img src="docs/screenshots/real-app.png" width="270" alt="HeyListen! running in the macOS menu bar"></td>
    <td align="center" valign="top"><img src="docs/screenshots/search-light.png" width="270" alt="HeyListen! search tab, light mode"></td>
    <td align="center" valign="top"><img src="docs/screenshots/upnext-dark.png" width="270" alt="HeyListen! Up Next tab, dark mode"></td>
  </tr>
  <tr>
    <td align="center"><sub>In the menu bar</sub></td>
    <td align="center"><sub>Search (light)</sub></td>
    <td align="center"><sub>Up Next (dark)</sub></td>
  </tr>
</table>

---

## Why HeyListen!?

Watching YouTube on the TV means sitting through sponsor reads and ads, and reaching for your phone every time you want to queue something.

- **Sponsors skipped automatically.** Sponsor reads, intros, outros, self-promotion and more are skipped using [SponsorBlock](https://sponsor.ajay.app)'s crowd-sourced data, with the segments shown right on the seek bar.
- **Ads muted or skipped.** When an ad starts on the TV, HeyListen! presses "Skip Ad" as soon as it's allowed. Until then it mutes the TV and restores your volume afterwards.
- **A native app, not a server.** [iSponsorBlockTV](https://github.com/dmunozv04/iSponsorBlockTV) pioneered SponsorBlock on TVs, but it runs headless: a Python service or Docker container you set up from the terminal and leave running. HeyListen! does the same job as a regular Mac app. Download it, type the code from your TV, done. And you get a full remote with it.
- **Your phone stays in your pocket.** Search, play, queue and change volume from the menu bar while you're at your Mac.

## What it does

HeyListen! pairs with the YouTube app on your TV the same way the YouTube phone app does: through **"Link with TV code"** (YouTube's *Lounge* protocol). Then it sits in your menu bar as a remote:

- **SponsorBlock**: automatically skips sponsor reads, intros, outros, self-promotion and more (categories are configurable).
- **Ads**: mutes native YouTube ads and clicks "Skip Ad" when it's available.
- **Now playing**: title, channel, thumbnail, seek bar with SponsorBlock segments marked in orange, previous / play-pause / next.
- **Volume**: a Control Center–style vertical volume slider; click the speaker to mute.
- **Search** YouTube right from the menu bar, or paste a YouTube link / video ID.
- **Play now, play next, or add to the queue** from any search result.
- **Up Next**: your queue, plus an optional *Recently Played* history.
- **Light and dark mode**, no Dock icon, optional launch at login.

The name is a nod to Navi, the fairy from *The Legend of Zelda* who keeps shouting "Hey, listen!", because under the hood the app holds a connection open and *listens* to everything your TV does.

## Requirements

- macOS 15 (Sequoia) or later
- Xcode 16 or later (to build it, see below)
- Any TV with the YouTube app's **Link with TV code** option. Tested on **Apple TV** and **Samsung smart TVs**. Other YouTube TV apps (other smart TVs, consoles, streaming sticks) use the same protocol and should work too.

## Download

Grab the latest `HeyListen-vX.Y.zip` from the **[Releases page](https://github.com/Luciano-Gert/HeyListen/releases/latest)**, unzip it, and move `HeyListen.app` to your Applications folder. It runs on Apple Silicon and Intel Macs.

> [!IMPORTANT]
> HeyListen! isn't signed with a paid Apple Developer certificate, so macOS blocks it the first time:
> 1. Open the app. macOS says it can't be opened. Click **Done**.
> 2. Go to **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to HeyListen.
> 3. Confirm with **Open Anyway** and your password. You only have to do this once.
>
> Or, in Terminal: `xattr -dr com.apple.quarantine /Applications/HeyListen.app`

## Build from source

If you'd rather build it yourself:

```bash
git clone https://github.com/Luciano-Gert/HeyListen.git
cd HeyListen
xcodebuild -project HeyListen.xcodeproj -scheme HeyListen -configuration Release -derivedDataPath build build
cp -R build/Build/Products/Release/HeyListen.app ~/Applications/
open ~/Applications/HeyListen.app
```

Or open `HeyListen.xcodeproj` in Xcode and press **Run**.

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). If you change the project structure, run `xcodegen generate`.

## Usage

1. On your TV, open **YouTube › Settings › Link with TV code**.
2. Click the TV icon in your menu bar and type the code shown on the TV.
3. That's it. Search for something, hit ▶, and it plays on the TV.

| Button | What it does |
|---|---|
| ▶ | Play now on the TV |
| ↪ | Play next, right after the current video |
| + | Add to the end of Up Next |

Settings (the sliders icon) has SponsorBlock categories, ad handling, launch at login, the "Recently Played" toggle, diagnostic logs, and **Forget Device** to unpair.

## How it works

- **Pairing**: the TV code is exchanged for a `screenId` and `loungeToken` via `youtube.com/api/lounge/pairing/get_screen`. The code itself is never stored. The credentials are kept in the app's sandboxed preferences, and pairing again always gets fresh ones.
- **Lounge session**: the app binds to `youtube.com/api/lounge/bc/bind` with the same client parameters as iSponsorBlockTV, then keeps a long-poll stream open for TV events (`nowPlaying`, `onStateChange`, `onVolumeChanged`, ad events, `autoplayUpNext`, …). It reconnects automatically after network changes or sleep, and sends a clean disconnect on quit.
- **Queue**: TV receivers don't support adding to their own queue over this protocol, so Up Next is kept by the app. When the TV finishes a video or autoplays its own pick, HeyListen! plays your next queued video instead.
- **Titles for TV-started videos**: the TV only reports a video ID, so titles are looked up via YouTube's public oEmbed endpoint.
- **SponsorBlock**: segments are fetched with SponsorBlock's privacy-preserving lookup. Only the first 4 characters of the video ID's SHA-256 hash are sent. A local timer schedules each skip precisely.
- **Ads**: on `adPlaying` / `onAdStateChange`, the app sends `skipAd` when the ad allows it, otherwise it mutes and restores your volume afterwards.

### Privacy & security

- No accounts, no analytics, no third-party dependencies, no web views.
- The app is sandboxed and can only make HTTPS requests to `youtube.com`, `sponsor.ajay.app` and `i.ytimg.com`. This is enforced in code (`NetworkGateway`), including redirects.
- Logs never contain the lounge token, session IDs, pairing codes or search text.

### Known limitations

- The queue lives in the app. If you quit HeyListen!, the TV goes back to its own autoplay.
- Commands travel *Mac → YouTube's servers → TV*, so expect roughly a second of delay (e.g. for volume). That relay is how the protocol works.
- Some TVs occasionally drop Lounge sessions (`loungeScreenDisconnected`). Re-pairing or restarting the TV's YouTube app usually fixes it.
- This uses unofficial YouTube endpoints that could change at any time.

## Project layout

```
HeyListen/
├── App/           App entry, menu bar item & popover, preferences, logging
├── Lounge/        Lounge protocol: pairing, session/long-poll client, chunk parser, models
├── Queue/         Local Up Next queue + Recently Played history
├── Search/        YouTube search (HTML ytInitialData parser) + oEmbed lookups
├── Security/      NetworkGateway (host allowlist), CredentialStore
├── SponsorBlock/  Segment lookup, skip engine, ad handler
├── State/         Observable player state, Lounge event router
└── Views/         SwiftUI views (player, merged search/tab bar, results, queue, settings, pairing)
HeyListenTests/    Unit tests + README screenshot generator
Tools/             App icon generator
```

### Development

```bash
# Run the tests
xcodebuild test -project HeyListen.xcodeproj -scheme HeyListen -destination 'platform=macOS'

# Regenerate the README screenshots (rendered from the real views with fictional sample data)
TEST_RUNNER_HEYLISTEN_SCREENSHOTS=1 xcodebuild test -project HeyListen.xcodeproj -scheme HeyListen \
  -destination 'platform=macOS' -only-testing:HeyListenTests/ScreenshotTests
cp ~/Library/Containers/com.luciano.HeyListen/Data/tmp/screenshots/*.png docs/screenshots/

# Regenerate the app icon
swift Tools/MakeAppIcon.swift icon_1024.png
```

Logs: **Settings › Diagnostic Logs**, or `~/Library/Containers/com.luciano.HeyListen/Data/Library/Logs/HeyListen/heylisten.log`, or live:

```bash
log stream --predicate 'subsystem == "com.luciano.HeyListen"' --level debug
```

## Credits

HeyListen! stands on the shoulders of these projects. Thank you!

- **[iSponsorBlockTV](https://github.com/dmunozv04/iSponsorBlockTV)** by [@dmunozv04](https://github.com/dmunozv04) (GPL-3.0): the original "SponsorBlock for YouTube on TV" project. HeyListen!'s Lounge connection parameters, ad-muting/skip approach and SponsorBlock integration were ported to Swift from it.
- **[pyytlounge](https://github.com/FabioGNR/pyytlounge)** by [@FabioGNR](https://github.com/FabioGNR) (GPL-3.0): the Python YouTube Lounge API library iSponsorBlockTV is built on, and the best reference for how the Lounge protocol works.
- **[SponsorBlock](https://sponsor.ajay.app)** by [@ajayyy](https://github.com/ajayyy) and its community: the API and the crowd-sourced segment data. SponsorBlock data is licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/).
- Built with **[Claude Code](https://claude.com/claude-code)** (see the note below).

<sub>**About how this was built:** HeyListen! was vibe coded. The author described the features, tested every build on a real TV and gave feedback, and [Claude Code](https://claude.com/claude-code) wrote the code. It has unit tests but hasn't been reviewed line by line by a human, so expect some rough edges and please [open an issue](https://github.com/Luciano-Gert/HeyListen/issues) if something breaks.</sub>

## License

[GPL-3.0](LICENSE), the same license as iSponsorBlockTV and pyytlounge, which this project builds on.

## Disclaimer

HeyListen! is an unofficial hobby project. It is not affiliated with, endorsed by, or sponsored by YouTube, Google, Apple, or Nintendo. YouTube is a trademark of Google LLC. *The Legend of Zelda* and Navi are trademarks of Nintendo; the name is only a fan homage. The app icon is an original drawing.
