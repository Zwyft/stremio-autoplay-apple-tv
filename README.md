# Stremio Autoplay for Apple TV

Stremio Autoplay for tvOS 26, built for the Apple TV HD (4th generation, A1625, A8, 1080p, tvOS 26.6.1). It is an unsigned build for a jailbroken Apple TV.

This is a new Swift codebase. It is separate from the Android TV app at [`Zwyft/stremio-autoplay-tv`](https://github.com/Zwyft/stremio-autoplay-tv).

**Press Play. The best stream starts by itself.**

## Download the unsigned build

1. Open the [Actions](https://github.com/Zwyft/stremio-autoplay-apple-tv/actions) tab.
2. Open the newest successful `tvOS build` run.
3. Download the `StremioAutoplay-tvOS-unsigned` artifact.
4. Unzip it. It contains:
   - `StremioAutoplay-tvOS-unsigned.tipa` - the app as a `.tipa` (a zip with `Payload/StremioAutoplay.app`).
   - `StremioAutoplay-tvOS-unsigned.app.zip` - the same unsigned `.app` bundle.
   - `StremioAutoplayTV-Xcode-project.zip` - the generated Xcode project and `project.yml`.
   - `SHA256SUMS.txt` - SHA-256 checksums.
   - `README.md` - this file.

Version tags (`v*`) also attach the same files to a GitHub Release.

## Install on the Apple TV HD

The build is unsigned. The Apple TV must be in its jailbroken state (palera1n rootful). The steps below use SSH on port 44, which palera1n provides. Adjust the IP address and port for your setup. These steps were not run on Jake's Apple TV during the build.

1. On the Apple TV, open the palera1n loader and install a package manager (Sileo or Zebra), then OpenSSH. Install **AppSync Unified** from Karen's repo (`https://cydia.akemi.ai/`) and the `appinst` command-line installer if they are available for tvOS 26.6.1.
2. On the Windows PC, open PowerShell or Git Bash in the folder with the downloaded `.tipa`.
3. Copy the `.tipa` to the Apple TV:

   ```bash
   scp -P 44 StremioAutoplay-tvOS-unsigned.tipa root@APPLE_TV_IP:/var/mobile/Documents/
   ```

   Use the root password set during palera1n setup.
4. Connect to the Apple TV and install the app:

   ```bash
   ssh -p 44 root@APPLE_TV_IP
   appinst /var/mobile/Documents/StremioAutoplay-tvOS-unsigned.tipa
   ```

5. If the icon does not appear on the Home screen, run `uicache -a`, then respring or reboot and re-jailbreak.
6. Open **Stremio Autoplay**.

If `appinst` or AppSync Unified is not available for tvOS 26.6.1, use another unsigned installer for a rootful jailbreak. The `.app` is inside the `.tipa` at `Payload/StremioAutoplay.app`.

## Features

- **Stremio sign-in** with email and password, or with a Stremio API token. The app loads the account's library and addons.
- **Guest mode**: browse with the default Cinemeta, Torrentio and OpenSubtitles addons without an account.
- **Home, Library, Live TV, Sports and Settings** tabs in a dark, purple-accented TV interface for the Siri Remote.
- **One-press Play**: fetches streams from the loaded addons, ranks them, and starts the best direct English stream for this Apple TV.
- **Choose stream**: shows every stream with facts, size, source and a clear warning on streams that will not play automatically.
- **Stream rules**, ported from the Android app's `best.c`:
  - Skips CAM, CAMRip, HDCAM, HQCam, TS, HDTS, TELESYNC, TeleCine, SCR, DVDSCR, pre-DVD and fake/junk releases.
  - Skips copies with burned-in subtitles.
  - English only: streams that name only another language are skipped for auto-play.
  - Apple TV HD limits: 1080p SDR, H.264 and HEVC; skips 4K, HDR-only penalties, Dolby Vision-only, AV1, VP9 and 10-bit H.264 (Hi10P).
  - Bitrate cap: 12 Mbps at 1080p and 6 Mbps at 720p. Direct files need 15% line headroom.
  - Prefers direct debrid files over torrent-only streams, the TV's own 1080p tier, BluRay/Remux/WEB sources, healthy English audio, and more bitrate for the same picture.
- **Player**: AVPlayer with Siri Remote controls. Subtitles are **off by default**. The **Subtitles** button in the player loads English subtitles (from the stream or OpenSubtitles) and shows them as an overlay. Press it again to turn them off.
- **Live TV**: free channels from iptv-org for the United States by default, with a country switch in Settings (US, UK, Canada, Australia, Ireland, New Zealand, South Africa, Singapore).
- **TV guide**: three hours of programs across, now and next under each channel, current program outlined. Open it from the Live TV header or from the player while a channel plays. Select a program to watch that channel.
- **Sports**: a separate section using the iptv-org Sports category, limited to English-speaking countries. Sports has guide data only when the playlist lists it.
- **No Ko-fi pop-ups or QR codes** anywhere in the app.

## Limits on tvOS (not faked)

- **Raw torrents do not play.** AVPlayer cannot use an `infoHash`. A Torrentio stream needs a debrid service, such as Real-Debrid, configured in the addon so it returns a direct HTTP(S) link. Torrent-only streams stay in the list with a "Torrent only" label but cannot be auto-played.
- **MKV may not play.** AVPlayer plays direct MP4, MOV and HLS links and live HLS channels. It does not play MKV files. A direct MKV link from a debrid addon may fail in the player.
- **Sports is not Nuvio Live Sports.** The Android app uses the Nuvio Live Sports addon. This tvOS app uses the public iptv-org Sports category instead.
- **Live channels can be offline.** iptv-org lists free public streams; some channels are dead at any time. Use Reload or pick another channel.
- **TV guide data depends on the playlist.** The iptv-org US playlist names the epg.kanya.io US guide. Channels without a matching guide id show "No TV guide data".
- **No in-app self-update.** Install a new artifact from GitHub Actions or Releases over the old app.
- **Line speed is not measured.** The picker uses 100 Mbps as the line estimate, plus the TV's bitrate caps.

## Build

The build runs in GitHub Actions on a macOS 26 Intel runner with Xcode 26 and the tvOS 26 SDK. It uses XcodeGen to generate the Xcode project and `xcodebuild` to build the unsigned app.

```bash
xcodegen generate
xcodebuild \
  -project StremioAutoplayTV.xcodeproj \
  -scheme StremioAutoplayTV \
  -configuration Release \
  -sdk appletvos \
  -destination 'generic/platform=tvOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" DEVELOPMENT_TEAM="" \
  build
```

The workflow also compiles and runs `Tests/StreamPickerTests.swift` with `swiftc` before the app build. The test checks CAM, TS, TELESYNC, non-English, 4K, AV1, Dolby Vision-only and torrent-only rejection, and checks that the best direct 1080p English stream is picked.

## Project layout

- `StremioAutoplayTV/App` - app entry point and the observable app model.
- `StremioAutoplayTV/Core` - Stremio API, stream picker, subtitle parser, iptv-org and XMLTV guide parser.
- `StremioAutoplayTV/UI` - SwiftUI screens and player.
- `StremioAutoplayTV/Resources` - Info.plist and asset catalog.
- `Tests` - stream picker rule tests.
- `.github/workflows/tvos-build.yml` - macOS build and artifact workflow.
- `project.yml` - XcodeGen project definition.

## Credits and license

GPL-3.0. The icon is based on the Stremio Autoplay Android TV icon. The app uses the public Stremio API, Cinemeta, and the user's Stremio addons, plus iptv-org and its US guide. Stremio is a trademark of its owner. This project is independent and is not affiliated with, endorsed by or sponsored by Stremio.
