# Privacy Policy

**Effective date:** 21 December 2026

Ripple is a music player for Android made by Rohan Debnath ("I", "me"). This policy explains what information Ripple uses, where it goes, and the choices you have. If you have a question, email **rohan251@outlook.com**.

## The short version

- **Your music stays on your phone.** Ripple has no server that stores your songs.
- **You only share data when you use Listen Together**, which needs a Google sign-in.
- **No ads, no tracking, no analytics.** I never sell or rent your information.

## Information that stays on your phone

To play your music, Ripple reads the audio files on your phone and keeps a small local database with song details, cover thumbnails, favourites, playlists, saved positions and your settings. All of this stays on your phone and is removed when you uninstall Ripple.

## Information used for Listen Together

Listen Together is optional. To use it you sign in with Google.

- **Your Google account:** your name, email address, profile photo and a Google account ID are handled by Google Firebase Authentication.
- **Linking:** when you link with someone, Firebase Firestore stores a record with both of your account IDs, names and photos and the date you linked. The 6-character invite code is stored for up to 10 minutes. Unlinking deletes the link record.
- **Sessions:** while you listen together, the two phones exchange connection details through Firestore, including network addresses such as IP addresses. These are deleted when the session ends.
- **The music itself:** the song you play, its cover, title, artist and any lyrics file next to it are sent **directly to your partner's phone**, encrypted, and are not stored on any server of mine. On your partner's phone they are kept only in temporary files, which are cleared when the next song arrives or a new session starts.
- **Relay (long-distance mode):** if a direct connection is blocked and you have Premium, the encrypted connection is passed through Cloudflare's TURN relay. Cloudflare handles the encrypted traffic and your network address; it can't read the music.

## Premium and promo codes

When you redeem a promo code, my server (a Cloudflare Worker) stores your account ID, the date your Premium ends, which code you used and when. Promo codes are sold directly by email. Ripple itself never asks for or stores card or bank details.

## Other services Ripple uses

- **LRCLIB** (lrclib.net): to find lyrics, Ripple sends the song's title, artist, album and length. Lyrics found are saved on your phone.
- **GitHub:** Ripple checks GitHub Releases for new versions and downloads updates from there.
- **Google Firebase** (Authentication, a global Google service, and Firestore, with data stored in India in the Mumbai region) and **Cloudflare** (Workers and Realtime TURN) process data on my behalf as described above.

Each of these services may see your phone's network address when Ripple connects to it, and has its own privacy policy.

## Notifications and permissions

- **Music and audio access:** to find and play your songs.
- **Notifications:** for playback controls and Listen Together invites. These are created on your phone.
- **Install apps:** only when you choose to install an update.

## How long information is kept

- **Link records:** until either person unlinks.
- **Session details:** until the session ends.
- **Premium records:** for as long as your Premium lasts, and afterwards as a record of the codes you used.
- **Your Firebase account:** until you ask me to delete it.

## Your choices and rights

You can use Ripple as a music player without signing in. You can sign out and unlink at any time. To see, correct or delete the information connected to your account, email **rohan251@outlook.com** from the address you signed in with, and I will reply within 30 days. These rights include those under India's Digital Personal Data Protection Act, 2023.

## Security

Connections to Firebase, Cloudflare and GitHub use encryption, and Listen Together connections are encrypted end to end between the two phones. Premium and promo code data can only be changed by my server, never by the app. No system is perfectly secure, but I work to protect your information.

## Age

Ripple is meant for people aged 18 and over. If you are under 18, use Ripple only with a parent's or guardian's permission.

## Changes to this policy

If this policy changes, the new version will be published here and in the app, with a new effective date.

## Contact

Rohan Debnath · **rohan251@outlook.com**
