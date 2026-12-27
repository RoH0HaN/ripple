// GENERATED from PRIVACY.md and TERMS.md in the repository root.
// Edit those files, not this one, so GitHub and the app always match.

const privacyPolicyText = r'''
# Privacy Policy

**Effective date:** 27 December 2026

Ripple is a music player for Android made by Rohan Debnath ("I", "me"). This policy explains what information Ripple uses, where it goes, and the choices you have. If you have a question, email **rohan251@outlook.com**.

## The short version

- **Your music stays on your phone.** Ripple has no server that stores your songs.
- **You only share data when you use Listen Together or Jam**, which need a Google sign-in.
- **No ads, no tracking, no analytics.** I never sell or rent your information. If Ripple crashes, a crash report is sent so I can fix it.

## Information that stays on your phone

To play your music, Ripple reads the audio files on your phone and keeps a small local database with song details, cover thumbnails, favourites, playlists, saved positions, your settings, and which songs you play or skip and at what time of day (to make your mix; you can erase this from the mix's ⋯ menu). Ripple doesn't send this database to me or anyone else (the sections below say what is shared when you use lyrics, Listen Together or Jam), and it is removed from your phone when you uninstall Ripple.

**Android's backup:** if backup is switched on in your phone's settings, Android may save a copy of this database to **your own Google account**, or move it to your new phone when you set it up, so you don't lose your playlists. The music itself, your sign-in and covers are not included. This copy is between you and Google; I can't see it. You can switch it off or delete it in your phone's settings, under Google → Backup.

## Information used for Listen Together

Listen Together is optional. To use it you sign in with Google.

- **Your Google account:** your name, email address, profile photo and a Google account ID are handled by Google Firebase Authentication.
- **Linking:** when you link with someone, Firebase Firestore stores a record with both of your account IDs, names and photos and the date you linked. The 6-character invite code, with your name and photo, works for 10 minutes and is then deleted automatically, normally within two hours. Unlinking deletes the link record.
- **Sessions:** while you listen together, the two phones exchange connection details through Firestore, including network addresses such as IP addresses. These are deleted when the session ends. If Ripple is closed before it can do that, they are deleted automatically, normally within two days.
- **The music itself:** your partner's phone is first told the song's title, artist and length. If they already have the same song in their own library, it plays their copy and the file is **not sent**. Otherwise the song, its cover and any lyrics file next to it are sent **directly to your partner's phone**, encrypted, and are not stored on any server of mine. On your partner's phone they are kept only in temporary files, which are cleared when the next song arrives or a new session starts. To make songs change without a pause, the next song in the queue may be sent early, the same way.
- **The shared queue:** the phone that started the session sends the list of upcoming songs (titles, artists, small covers, and who added each song) directly to the other phone, so you both see the same Up Next. Your partner can add songs to it: a song they add is sent directly to your phone (only if you don't already have it) and kept there as a temporary file, which is removed when the session ends (or, if it's playing at that moment, at your next session).
- **Relay (long-distance mode):** if a direct connection is blocked and you have Premium, the encrypted connection is passed through Cloudflare's TURN relay. Cloudflare handles the encrypted traffic and your network address; it can't read the music.

## Information used for Jam

Jam is optional and lets up to 5 phones listen to the same music. It needs a Google sign-in.

- **Starting a Jam:** Firestore stores the Jam's 6-character code with the host's account ID, name and profile photo.
- **Joining a Jam:** Firestore stores each guest's account ID, name and profile photo under that Jam, so the host can see who joined. The phones then exchange connection details through Firestore, including network addresses such as IP addresses.
- **Who sees what:** everyone in a Jam sees the names and photos of the others in it.
- **The shared queue:** the host's phone sends the list of upcoming songs (titles, artists, small covers, and who added each song) directly to each guest's phone, so everyone sees the same Up Next.
- **Deleting it:** when the host ends the Jam, its record and every guest's details are deleted. When a guest leaves or is removed, their details are deleted. Anything left behind by a phone that lost its connection is never shown to anyone after 12 hours, and is deleted automatically, normally within two days.
- **The music itself:** works as in Listen Together. The host's phone sends each song (or the guest plays their own copy if they have it) directly to each guest's phone, encrypted: over the local network, or over the internet when the phones aren't on the same Wi-Fi. A song a guest adds is sent directly to the host's phone and kept only as a temporary file there. To make songs change without a pause, the next song in the queue may be sent early, the same way. Jam never uses a relay and never stores music on a server.

## Invite notifications

So that invites reach you even when Ripple is closed, Ripple gets a push address for your phone from Google Firebase Cloud Messaging and sends it to my server, which stores it with your account ID (up to 5 phones per account). When your linked partner starts a session, my server sends your phone a small message containing their name. Signing out removes your phone's push address, and addresses of uninstalled apps are deleted automatically.

## Crash reports

If Ripple crashes or hits a serious error, Google Firebase Crashlytics sends a crash report: what went wrong and where in the code, your phone model, Android version, Ripple version, and a random installation ID. It doesn't include your name, email, music or files. I use these reports only to find and fix bugs, and Crashlytics deletes them after 90 days.

## Premium and promo codes

When you redeem a promo code, my server (a Cloudflare Worker) stores your account ID, the date your Premium ends, which code you used and when. Promo codes are sold directly by email. Ripple itself never asks for or stores card or bank details.

## Other services Ripple uses

- **LRCLIB** (lrclib.net): to find lyrics, Ripple sends the song's title, artist, album and length. Lyrics found are saved on your phone.
- **GitHub:** Ripple checks GitHub Releases for new versions and downloads updates from there.
- **Google Firebase** (Authentication, Cloud Messaging and Crashlytics, which are global Google services, and Firestore, with data stored in India in the Mumbai region) and **Cloudflare** (Workers and Realtime TURN) process data on my behalf as described above.

Each of these services may see your phone's network address when Ripple connects to it, and has its own privacy policy.

## Notifications and permissions

- **Music and audio access:** to find and play your songs.
- **Camera:** only when you choose to scan a Jam QR code. The camera picture is read on your phone and is never saved or sent anywhere.
- **Notifications:** for playback controls and Listen Together invites.
- **Install apps:** only when you choose to install an update.

## How long information is kept

- **Link records:** until either person unlinks.
- **Invite codes:** normally up to two hours.
- **Session details:** until the session ends, or normally within two days if it wasn't ended properly.
- **Jam details:** until the Jam ends or you leave it, or normally within two days if it wasn't ended properly.
- **Premium records:** for as long as your Premium lasts, and afterwards as a record of the codes you used.
- **Push addresses:** until you sign out, uninstall Ripple, or the address expires.
- **Crash reports:** 90 days.
- **Android's backup of your playlists and settings:** until you delete it from your Google account, or Google removes it.
- **Your Firebase account:** until you delete it.

## Your choices and rights

You can use Ripple as a music player without signing in. You can sign out and unlink at any time.

**Delete your account:** in Ripple, open **Settings → About → Delete account**. This immediately deletes your sign-in account and everything my server stores about you: your link (for both of you), any session, invite codes, Premium, wrong-code records and push addresses. Your music, playlists and favourites stay on your phone until you uninstall Ripple.

To see or correct the information connected to your account, or if you can't delete it in the app, email **rohan251@outlook.com** from the address you signed in with, and I will reply within 30 days. These rights include those under India's Digital Personal Data Protection Act, 2023.

## Security

Connections to Firebase, Cloudflare and GitHub use encryption, and Listen Together and Jam connections are encrypted end to end between the phones. Premium and promo code data can only be changed by my server, never by the app. No system is perfectly secure, but I work to protect your information.

## Age

Ripple is meant for people aged 18 and over. If you are under 18, use Ripple only with a parent's or guardian's permission.

## Changes to this policy

If this policy changes, the new version will be published here and in the app, with a new effective date.

## Contact

Rohan Debnath · **rohan251@outlook.com**
''';

const termsOfServiceText = r'''
# Terms of Service

**Effective date:** 24 December 2026

These terms apply to the Ripple app made by Rohan Debnath ("I", "me"). By installing or using Ripple you agree to them. If you don't agree, please don't use Ripple.

## Using Ripple

You may install the official Ripple app from its GitHub Releases page and use it for your own personal, non-commercial use. Ripple's code, design and artwork belong to me. You may not copy, modify, resell or redistribute the app or its code, or build other apps from it, without my written permission (see the LICENSE file).

## Your account

Listen Together and Jam require a Google account. You're responsible for what happens through your account. Use your own account, and keep your device secure.

## Your music

Ripple plays files that are already on your phone. You are responsible for having the right to play the music you use with Ripple.

Listen Together sends a copy of the song you're playing to the one person you've linked with, so that you can listen at the same time, and lets them send songs to your phone for the shared queue. Jam does the same for up to 4 people. Use both only for private listening with people you know, and only with music you have the right to share. Don't use Ripple to distribute, sell or publish music, or to play music for the public.

## Premium and promo codes

- **What Premium gives you:** Premium turns on long-distance mode, which sends Listen Together through a relay when a direct connection is blocked. One active Premium covers both people in a linked pair.
- **How you get it:** Premium is activated with a promo code. Promo codes are sold directly by me. Email **rohan251@outlook.com**. The current price is **₹39 per user per month**; each monthly code gives 30 days of Premium. The price may change, but the price you agreed to when you bought your code is the one that applies.
- **How a code works:** each code gives Premium for the number of days stated when you get it (30 days for a monthly code). Premium does not renew by itself: for another month, get a new code. It can be used once per account and must be redeemed before it expires. Codes can't be exchanged for money.
- **Refunds:** once a code has been redeemed it can't be refunded, except where the law requires it. If a code you bought doesn't work, email me and I'll fix it or replace it.
- **Misuse:** I may cancel codes, or end Premium, that were obtained or used dishonestly, for example by guessing codes, reselling them, or posting them publicly.

## Things you must not do

- Try to get Premium without a valid code, or interfere with Ripple's servers, for example by automated requests, overloading them, or getting around their checks.
- Use Ripple to harass anyone, including with unwanted Listen Together invites.
- Use Ripple to break the law or anyone else's rights.

## Services Ripple depends on

Ripple uses services from Google (Firebase), Cloudflare, GitHub and LRCLIB. I can't guarantee they will always be available. Listen Together, Jam, long-distance mode, lyrics or updates may sometimes not work, and I may change or stop features of Ripple.

## No warranty

Ripple is provided "as is" and "as available", without warranties of any kind, to the extent the law allows.

## Limitation of liability

To the extent the law allows, I'm not liable for any indirect or consequential loss, or for loss of data, arising from your use of Ripple. If I am liable for anything, my total liability is limited to the amount you paid me for Premium in the 12 months before the claim.

## Ending your use

You can stop using Ripple at any time by signing out and uninstalling it. I may suspend Listen Together, Jam or Premium for an account that breaks these terms.

## Changes to these terms

If these terms change, the new version will be published here and in the app, with a new effective date. Continuing to use Ripple after that means you accept the new terms.

## Governing law

These terms are governed by the laws of India, and disputes are subject to the jurisdiction of the courts in India.

## Contact

Rohan Debnath · **rohan251@outlook.com**
''';
