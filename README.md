<div align="center">

<img src="docs/readme/hero.jpg" alt="Ripple: your music, in liquid glass. Listen together, in sync, miles apart." width="100%" />

<br />

[![Download APK](https://img.shields.io/badge/Download%20APK-latest-b9a8ff?style=for-the-badge&logo=android&logoColor=white)](https://github.com/RoH0HaN/ripple/releases/latest)

[![Latest release](https://img.shields.io/github/v/release/RoH0HaN/ripple?style=flat-square&label=version&color=b9a8ff)](https://github.com/RoH0HaN/ripple/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/RoH0HaN/ripple/total?style=flat-square&color=7fe7d6&label=downloads)](https://github.com/RoH0HaN/ripple/releases)
![Android 8.0+](https://img.shields.io/badge/Android-8.0%2B-3ddc84?style=flat-square&logo=android&logoColor=white)
![Free](https://img.shields.io/badge/price-free-ffb38a?style=flat-square)

### A beautiful music player for the songs on your phone,<br />and the easiest way to listen together with someone far away.

</div>

<br />

<table>
  <tr>
    <td width="33%" valign="top">
      <h3>🎨 Feels like iOS</h3>
      Liquid glass everywhere. The tab bar shrinks as you scroll, the background glows in each song's colours, and buttons spring under your finger.
    </td>
    <td width="33%" valign="top">
      <h3>💞 Listen together</h3>
      Link with one person and hear the same song at the same moment on two phones. They don't even need to have the song.
    </td>
    <td width="33%" valign="top">
      <h3>🔒 Yours</h3>
      Your music never leaves your phone for a server. No ads, no tracking, and no account needed to play music.
    </td>
  </tr>
</table>

## 📱 A look inside

<img src="docs/readme/gallery.jpg" alt="Ripple screens: Library, Now Playing, synced lyrics, Up Next, song menu, Listen Together and Settings" width="100%" />

## 💞 Listen Together

<img src="docs/readme/together.jpg" alt="Two phones playing the same song, in sync" width="100%" />

<table>
  <tr>
    <td width="33%" valign="top"><b>1 · Link once</b><br />Sign in with Google and share a 6-character code with your person.</td>
    <td width="33%" valign="top"><b>2 · Invite</b><br />Tap <i>Start listening together</i>. They get a notification with a <b>Join</b> button.</td>
    <td width="33%" valign="top"><b>3 · Listen</b><br />The song plays on both phones, in sync. Either of you can pause, skip or seek.</td>
  </tr>
</table>

The phones connect **directly to each other** and the connection is encrypted. Ripple keeps them in sync by measuring the difference between the two phones' clocks and gently speeding the second phone up or slowing it down, by amounts you can't hear, until it matches.

## 🌍 Long-distance mode · Premium

Most mobile networks block direct connections between phones. **Long-distance mode** sends the music through a secure relay, so Listen Together works **anywhere**: on mobile data, on college Wi-Fi, even in another city.

> [!TIP]
> **Get Premium for just ₹50 per user per month.**
> Email **[rohan251@outlook.com](mailto:rohan251@outlook.com)** to get your promo code, then open **Settings → Listen Together → Redeem a promo code** and turn on **Long-distance mode**.
>
> Each code gives **30 days** of Premium, and one Premium covers **both** people in a pair.

Without Premium, Listen Together still works whenever the two phones can reach each other directly, for example on most home Wi-Fi.

## 🎧 Everything a music player should do

<table>
  <tr>
    <td width="50%" valign="top">
      <b>Your library</b><br />
      Songs, favourites, playlists, albums, artists and folders, with search.<br /><br />
      <b>Plays in the background</b><br />
      Controls in the notification and on the lock screen, with album art.<br /><br />
      <b>Up Next</b><br />
      Drag to reorder, swipe away to remove, <i>Play next</i> and <i>Add to queue</i>.
    </td>
    <td width="50%" valign="top">
      <b>Synced lyrics</b><br />
      Line by line, from your <code>.lrc</code>/<code>.ttml</code> files or looked up online.<br /><br />
      <b>Remembers your place</b><br />
      In long files like podcasts and DJ mixes, and reopens your last session.<br /><br />
      <b>Updates itself</b><br />
      New versions appear in <i>Settings → Updates</i>. One tap installs them.
    </td>
  </tr>
</table>

## ⬇️ Install

1. Download **`ripple-x.y.z.apk`** from the [**latest release**](https://github.com/RoH0HaN/ripple/releases/latest).
2. Open it. If Android asks, allow installing apps from your browser or file manager.
3. Open Ripple and allow access to your music. That's it.

> Works on **Android 8.0 and newer**. Listen Together needs a Google account.

## 🔒 Privacy & terms

Your songs stay on your phone. When you listen together, the song goes **directly** to the one person you linked with. Ripple has no ads and no analytics, and never sells your data.

📄 [**Privacy Policy**](PRIVACY.md) · 📄 [**Terms of Service**](TERMS.md). Both are also in the app, under **Settings → About**.

<details>
<summary><b>🛠 For developers</b></summary>

<br />

Built with **Flutter**, **Riverpod**, **drift**, **just_audio** and **audio_service**, plus **[liquid_glass_widgets](https://pub.dev/packages/liquid_glass_widgets)** for the design. Listen Together uses **flutter_webrtc**, Firebase Auth and Firestore. A **Cloudflare Worker** handles Premium and promo codes and gives out passwords for Cloudflare's TURN relay. Lyrics come from **[LRCLIB](https://lrclib.net)**.

```mermaid
flowchart LR
    A["📱 Host"] <-->|"song + sync, direct and encrypted"| B["📱 Partner"]
    A -.->|"invite and connection details"| F[("Firebase Firestore")]
    F -.-> B
    A -.->|"relay password (Premium)"| W["Cloudflare Worker"]
    A <-->|"only when direct is blocked"| T["Cloudflare TURN relay"]
    T <--> B
```

Releases are built and signed by GitHub Actions. To publish one, run `./scripts/release.sh 1.0.7 "What changed"`.

</details>

## License

**© 2026 Rohan Debnath. All rights reserved.** The source is public so you can see how Ripple works, but it is **not** open source: you may not copy, modify, reuse or redistribute it without written permission. See [LICENSE](LICENSE).

<div align="center">
<br />

**Questions, Premium or feedback?** 📧 [rohan251@outlook.com](mailto:rohan251@outlook.com)

<sub>Made with ♪ in India by <a href="https://github.com/RoH0HaN">Rohan Debnath</a></sub>

</div>
