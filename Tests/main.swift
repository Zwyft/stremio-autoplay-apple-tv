import Foundation

func makeStream(_ name: String, _ title: String, url: String? = "https://example.com/video.mp4", infoHash: String? = nil, filename: String? = nil) -> StreamSource {
    return StreamSource(
        addonName: "Torrentio",
        name: name,
        title: title,
        url: url.flatMap { URL(string: $0) },
        infoHash: infoHash,
        fileIdx: nil,
        filename: filename,
        subtitles: []
    )
}

let magnet = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264 1.9 GB 👤 200", url: "magnet:?xt=urn:btih:abc123", infoHash: "abc123")
check(magnet.isDirect == false, "magnet URL is not a direct stream")
check(good.isDirect == true, "https URL is a direct stream")

func check(_ condition: Bool, _ label: String) {
    if !condition {
        fputs("FAIL: \(label)\n", stderr)
        exit(1)
    }
    print("ok: \(label)")
}

let good = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264.AAC 1.9 GB 👤 200")
let cam = makeStream("Torrentio\n1080p", "Movie.2024.1080p.HDTS.x264 2.0 GB 👤 500")
let ts = makeStream("Torrentio\n1080p", "Movie.2024.1080p.TS.x264 2.0 GB 👤 500")
let telesync = makeStream("Torrentio\n1080p", "Movie.2024.1080p.TELESYNC.x264 2.0 GB 👤 500")
let french = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.TRUEFRENCH.x264 2.0 GB 👤 500")
let fourK = makeStream("Torrentio\n4K", "Movie.2024.2160p.WEB-DL.H264 8.0 GB 👤 500")
let av1 = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.AV1 1.9 GB 👤 500")
let dvOnly = makeStream("Torrentio\n1080p", "Movie.2024.1080p.DV.Dolby.Vision.HEVC 1.9 GB 👤 500")
let torrentOnly = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264 1.9 GB 👤 500", url: nil, infoHash: "abc123")
let hevc = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.HEVC.AAC 1.9 GB 👤 200")
let hdr = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.HDR.H264 1.9 GB 👤 200")
let dts = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264.DTS 1.9 GB 👤 200")

let ranked = StreamPicker.rank(streams: [good, cam, ts, telesync, french, fourK, av1, dvOnly, torrentOnly, hevc, hdr, dts], runtimeMinutes: 110)
check(ranked.first(where: { $0.stream.title == good.title })?.eligible == true, "good stream is eligible")
check(ranked.first(where: { $0.stream.title == cam.title })?.eligible == false, "CAM is rejected")
check(ranked.first(where: { $0.stream.title == ts.title })?.eligible == false, "TS is rejected")
check(ranked.first(where: { $0.stream.title == telesync.title })?.eligible == false, "TELESYNC is rejected")
check(ranked.first(where: { $0.stream.title == french.title })?.eligible == false, "French-only stream is rejected")
check(ranked.first(where: { $0.stream.title == fourK.title })?.eligible == false, "4K stream is rejected for a 1080p TV")
check(ranked.first(where: { $0.stream.title == av1.title })?.eligible == false, "AV1 stream is rejected")
check(ranked.first(where: { $0.stream.title == dvOnly.title })?.eligible == false, "Dolby Vision stream is rejected")
check(ranked.first(where: { $0.stream.title == hdr.title })?.eligible == false, "HDR stream is rejected")
check(ranked.first(where: { $0.stream.title == dts.title })?.eligible == true, "DTS stream is eligible for VLC playback")
check(ranked.first(where: { $0.stream.title == torrentOnly.title })?.eligible == false, "Torrent-only stream is not auto-picked")
let picked = StreamPicker.pickBest(streams: [cam, ts, telesync, french, fourK, av1, dvOnly, torrentOnly, good, hevc], runtimeMinutes: 110)
check(picked?.stream.title == good.title, "best direct 1080p English stream is picked")
let hOnly = StreamPicker.pickBest(streams: [hevc], runtimeMinutes: 110)
check(hOnly?.stream.title == hevc.title, "HEVC 8-bit is allowed")
let none = StreamPicker.pickBest(streams: [cam, ts, telesync, french, fourK, av1, dvOnly, torrentOnly], runtimeMinutes: 110)
check(none == nil, "no playable stream returns nil")
let englishNamed = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264.ENG 1.9 GB 👤 200")
check(englishNamed.combinedText.contains("ENG"), "English tag is readable")
print("picker tests passed")
