# Stremio Autoplay for Apple TV

Stremio Autoplay for tvOS 26. This build is for Jake Farmer's Apple TV HD (4th generation, A1625, A8, 1080p, tvOS 26.6.1). It is unsigned, for a jailbroken Apple TV.

This repo is separate from the Android TV app at `Zwyft/stremio-autoplay-tv`.

## Build

The build runs in GitHub Actions on a macOS runner. It uses XcodeGen to make the Xcode project and `xcodebuild` to build the unsigned tvOS app.

Open the [Actions](https://github.com/Zwyft/stremio-autoplay-apple-tv/actions) tab, open the newest `tvOS build` run, and download the `StremioAutoplay-tvOS-unsigned` artifact. It has:

- `StremioAutoplay-tvOS-unsigned.app.zip` - unsigned `.app` bundle.
- `StremioAutoplay-tvOS-unsigned.tipa` - the same app as a `.tipa`.
- `StremioAutoplayTV-Xcode-project.zip` - the generated Xcode project.
- `SHA256SUMS.txt` - SHA-256 checksums.

Version tags (`v*`) also attach these files to a GitHub Release.

## Install on the Apple TV

See the install steps in this README after the first successful build.

## Limits on tvOS

- Playback uses AVPlayer. It plays direct HTTP(S) video links (MP4, MOV and HLS) and live HLS channels.
- Raw torrent streams (`infoHash` only) do not play on tvOS. Use a debrid addon, such as Torrentio with Real-Debrid, to get direct links.
- AVPlayer does not play MKV files. Streams whose only direct link is an MKV may not play.
- Live TV and Sports use iptv-org. Sports is the iptv-org Sports category, limited to English-speaking countries. It is not the Nuvio Live Sports addon.

## License

GPL-3.0. This project is independent and is not affiliated with Stremio.
