# LTTube and LT Music for iPhone

Two apps: **LTTube** (ad-free YouTube) and **LT Music** (ad-free YouTube Music), using your own Google account. Install either or both. Works on its own: no computer needed after it's installed.

## Install (from a Windows PC, free)

1. On the PC, install **iTunes** (from apple.com, not the Microsoft Store version) and **Sideloadly** (sideloadly.io).
2. Download **LTTube.ipa** and/or **LTMusic.ipa** from this repo's **Releases** page (the newest "iPhone apps" build).
3. Plug in your iPhone, unlock it, tap **Trust**.
4. Open Sideloadly, drag the .ipa into it (one app at a time), type your Apple ID email, press **Start**, and sign in with your Apple ID when asked.
5. On the iPhone: **Settings → General → VPN & Device Management →** your Apple ID **→ Trust**.
6. iOS 16+: **Settings → Privacy & Security → Developer Mode → On** (the phone restarts).

A free Apple ID signs apps for **7 days**. Re-run Sideloadly with the iPhone plugged in once a week to refresh it (your sign-in and settings are kept). A paid Apple Developer account ($99/year) makes it last a year. A free Apple ID can have up to 3 sideloaded apps at once, so LTTube and LT Music both fit.

## Using it

- **You tab → Sign in with Google** (one time). Google's real sign-in page opens inside the app.
- If you have several YouTube channels: **You → Switch channel**.
- Videos play with the screen locked, in Picture in Picture, and on AirPlay. Sponsor segments are skipped (SponsorBlock).
- Music: Listen Now, Library (Playlists, Artists, Albums, Liked Songs, Recently Played), playlists you can create, rename and delete, Play Next / Add to Queue, lyrics, repeat and shuffle.

## Building

Every push to `main` that changes `ios/` builds both unsigned .ipa files on GitHub's Macs (`.github/workflows/ios.yml`) and publishes them as an "ios-<build>" release (never marked latest, so the Fire TV updates are unaffected).
