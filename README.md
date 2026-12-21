<div align="center">

<img src="assets/icon/ripple_icon.png" width="112" alt="Ripple icon" />

# Ripple

**A music player for the songs on your phone, with liquid glass design and Listen Together.**

Play your own music in an iOS-style liquid glass interface. Then start a session with someone far away and both of you hear the same song, in sync, on two phones.

[![Latest release](https://img.shields.io/github/v/release/RoH0HaN/ripple?style=flat-square&label=release&color=b9a8ff)](https://github.com/RoH0HaN/ripple/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/RoH0HaN/ripple/total?style=flat-square&color=7fe7d6)](https://github.com/RoH0HaN/ripple/releases)
![Android 8.0+](https://img.shields.io/badge/Android-8.0%2B-3ddc84?style=flat-square&logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-3.50-02569b?style=flat-square&logo=flutter&logoColor=white)
![All rights reserved](https://img.shields.io/badge/license-all%20rights%20reserved-lightgrey?style=flat-square)

[**Download the latest APK**](https://github.com/RoH0HaN/ripple/releases/latest) · [Features](#features) · [Listen Together](#listen-together) · [Build it yourself](#build-from-source)

</div>

<br />

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/library.jpg" width="200" alt="Library" /><br /><sub><b>Library</b></sub></td>
    <td align="center"><img src="docs/screenshots/now-playing.jpg" width="200" alt="Now Playing" /><br /><sub><b>Now Playing</b></sub></td>
    <td align="center"><img src="docs/screenshots/lyrics.jpg" width="200" alt="Synced lyrics" /><br /><sub><b>Synced lyrics</b></sub></td>
    <td align="center"><img src="docs/screenshots/together.jpg" width="200" alt="Listen Together" /><br /><sub><b>Listen Together</b></sub></td>
  </tr>
  <tr>
    <td align="center"><img src="docs/screenshots/up-next.jpg" width="200" alt="Up Next" /><br /><sub><b>Up Next</b></sub></td>
    <td align="center"><img src="docs/screenshots/song-menu.jpg" width="200" alt="Song menu" /><br /><sub><b>Song menu</b></sub></td>
    <td align="center"><img src="docs/screenshots/settings.jpg" width="200" alt="Settings" /><br /><sub><b>Settings</b></sub></td>
    <td></td>
  </tr>
</table>

## Features

### 🎧 Your music
- **Plays the music already on your phone.** Ripple finds your songs and sorts them into **songs, favourites, playlists, albums, artists and folders**, with search.
- **Background playback.** Controls in the notification and on the lock screen, with the album art.
- **Up Next.** Drag songs to reorder them, swipe one away to remove it, and use *Play next* or *Add to queue* from any song.
- **Remembers where you were** in long files such as podcasts, audiobooks or DJ mixes, and reopens your last session.

### 🎤 Lyrics
- **Synced, line by line.** Lyrics follow the song and you can see the next lines coming.
- Uses the `.ttml` or `.lrc` file next to a song when there is one, and otherwise looks the song up on [LRCLIB](https://lrclib.net).

### ✨ Liquid glass design
- An iOS 26-style interface built with [liquid_glass_widgets](https://pub.dev/packages/liquid_glass_widgets). The tab bar **shrinks as you scroll**, and the mini-player rides along on it.
- **The background glows in each song's album colours.** Light and dark themes, four accent colours, and iOS icons.
- Springy buttons, short sheets that grow from the bottom, and Now Playing you can **drag down to close**.

### 💞 Listen Together
- **Link your account with one person**, using a 6-character code.
- **Start a session and both phones play the same song, in sync.** The song is sent to the other phone, so they don't need to have it.
- **Invites arrive as a notification**, with *Join* and *Decline* buttons.
- **Both of you can control playback**, if the host allows it.
- **Long-distance mode** (Premium) makes Listen Together work even across mobile data and strict Wi-Fi. [See below.](#long-distance-mode)

### 🔄 Updates itself
- Ripple checks GitHub Releases and offers new versions in **Settings → Updates**. One tap downloads and installs them.

## Listen Together

The two phones connect **directly to each other** with [WebRTC](https://webrtc.org), and the music goes from phone to phone. Firebase is used only to introduce them, and a small Cloudflare Worker hands out relay passwords when they're needed.

```mermaid
flowchart LR
    A["📱 Your phone (host)"] <-->|"song + sync, direct and encrypted"| B["📱 Partner's phone"]
    A -.->|"invite and connection details"| F[("Firebase Firestore")]
    F -.-> B
    A -.->|"relay password (long-distance mode)"| W["Cloudflare Worker"]
    A <-->|"only when direct is blocked"| T["Cloudflare TURN relay"]
    T <--> B
```

How the two phones stay in sync:
1. **Measure the clock difference.** The phones exchange pings and work out how far apart their clocks are, keeping the fastest round trips because those are the most accurate.
2. **Share the position.** The host sends *"this position, at this time"* every 2 seconds, and immediately whenever someone plays, pauses or seeks.
3. **Correct gently.** If the partner's phone drifts, it speeds up or slows down by at most 4% (which you can't hear) until it catches up. It only jumps if it's more than 0.8 s off.

### Long-distance mode

Many mobile networks, especially in India, put phones behind *carrier-grade NAT*, which blocks direct connections between them. With **Long-distance mode** on, Ripple sends the music through [Cloudflare's TURN relay](https://developers.cloudflare.com/realtime/turn/) when a direct connection can't be made.

- Turn it on in **Settings → Listen Together**. With it off, Ripple only tries direct connections.
- It needs **Premium**. Premium can be activated with a **promo code**, and **one Premium covers both people** in a pair.
- Everything is checked on the server. The app can't grant itself Premium, and relay passwords expire after a few hours.

## Download

1. Download the newest **`ripple-x.y.z.apk`** from [Releases](https://github.com/RoH0HaN/ripple/releases/latest).
2. Open it. Android will ask you to allow installing apps from your browser or file manager; allow it.
3. Open Ripple and allow access to your music.

From then on, Ripple updates itself from **Settings → Updates**.

> Requires **Android 8.0 or newer**. Listen Together needs a Google account.

## Build from source

<details>
<summary><b>Steps</b></summary>

<br />

**You need:** Flutter **3.50**, JDK 21, and an Android phone or emulator.

```bash
git clone https://github.com/RoH0HaN/ripple.git
cd ripple
flutter pub get
flutter run
```

> These steps are for the author and approved contributors. The code is not licensed for reuse; see [License](#license).

Your build will work as a music player straight away. For **Listen Together** in your own build, you need your own backend:

1. **Firebase.** Create a project and add an Android app with the package name from `android/app/build.gradle.kts`. Replace `android/app/google-services.json` with yours. Turn on **Google sign-in** and **Firestore**, then deploy the rules with `firebase deploy --only firestore:rules`.
2. **Cloudflare Worker** (`ripple-worker/`). It's only needed for long-distance mode and promo codes. Deploy it with `npx wrangler deploy` after setting the secrets listed in `ripple-worker/wrangler.toml`, then point `kWorkerBase` in `lib/features/premium/premium_api.dart` at your Worker.

</details>

<details>
<summary><b>Releasing a new version (maintainers)</b></summary>

<br />

```bash
./scripts/release.sh 1.0.6 "What changed in this version"
```

This sets the version in `pubspec.yaml`, commits, tags `v1.0.6` and pushes. GitHub Actions then builds a signed APK and publishes the release, and the app offers it to everyone in **Settings → Updates**.

</details>

## Built with

| | |
|---|---|
| App | [Flutter](https://flutter.dev) · [Riverpod](https://riverpod.dev) · [drift](https://drift.simonbinder.eu) (local database) |
| Playback | [just_audio](https://pub.dev/packages/just_audio) · [audio_service](https://pub.dev/packages/audio_service) |
| Design | [liquid_glass_widgets](https://pub.dev/packages/liquid_glass_widgets) · Cupertino icons |
| Listen Together | [flutter_webrtc](https://pub.dev/packages/flutter_webrtc) · Firebase Auth & Firestore · [Cloudflare Workers](https://workers.cloudflare.com) & Realtime TURN |
| Lyrics | [LRCLIB](https://lrclib.net) |
| Releases | GitHub Actions · [ota_update](https://pub.dev/packages/ota_update) |

## Privacy

- **Your music stays on your phone.** Ripple has no server that stores songs. During Listen Together, the song you're playing goes **directly to your partner's phone**, through Cloudflare's relay only when needed. On their phone it's kept only in temporary files, which are cleared when the next song arrives or a new session starts.
- **What Firebase stores:** your name, email and photo from Google sign-in, who you're linked with, and short-lived session details. **What the Worker stores:** your Premium status and any promo codes you've used.
- Song titles are sent to [LRCLIB](https://lrclib.net) only to look up lyrics.

## License

**© 2026 Rohan Debnath. All rights reserved.**

The code is public so you can read how Ripple works. It is **not** open source: you may not copy, modify, reuse or redistribute it, or build other apps from it, without written permission. You're welcome to install and use the official app from [Releases](https://github.com/RoH0HaN/ripple/releases). See [LICENSE](LICENSE).

<div align="center">
<br />
<sub>Made with ♪ by <a href="https://github.com/RoH0HaN">Rohan Debnath</a></sub>
</div>
