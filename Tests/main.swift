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
let magnet = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264 1.9 GB 👤 200", url: "magnet:?xt=urn:btih:abc123", infoHash: "abc123")
check(magnet.isDirect == false, "magnet URL is not a direct stream")
check(good.isDirect == true, "https URL is a direct stream")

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
let hi10 = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.x264.10bit 1.9 GB 👤 200")
check(StreamPicker.rank(streams: [hi10], runtimeMinutes: 110).first?.eligible == false, "10-bit H.264 stream is rejected")
let hevc10 = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.HEVC.10bit 1.9 GB 👤 200")
check(StreamPicker.rank(streams: [hevc10], runtimeMinutes: 110).first?.eligible == true, "HEVC 10-bit stream is allowed")
let none = StreamPicker.pickBest(streams: [cam, ts, telesync, french, fourK, av1, dvOnly, torrentOnly], runtimeMinutes: 110)
check(none == nil, "no playable stream returns nil")
let englishNamed = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264.ENG 1.9 GB 👤 200")
check(englishNamed.combinedText.contains("ENG"), "English tag is readable")

// Speed fit, TV headroom and fallback ordering
let hdHeavy = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264.AAC 8.0 GB 👤 200")
let hdLight = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264.AAC 2.0 GB 👤 200")
let sdLight = makeStream("Torrentio\n720p", "Movie.2024.720p.WEB-DL.H264.AAC 1.5 GB 👤 200")
let heavyRanked = StreamPicker.rank(streams: [hdHeavy, hdLight, sdLight], runtimeMinutes: 110)
check(heavyRanked.first(where: { $0.stream.title == hdHeavy.title })?.eligible == true, "8 GB 1080p stream fits the TV cap with headroom")
let overHeavy = makeStream("Torrentio\n1080p", "Movie.2024.1080p.WEB-DL.H264.AAC 8.7 GB 👤 200")
check(StreamPicker.rank(streams: [overHeavy], runtimeMinutes: 110).first?.eligible == false, "stream over 12 Mbps with headroom is rejected")
let autoOrder = StreamPicker.autoPlayOrder(streams: [sdLight, hdLight, hdHeavy], runtimeMinutes: 110)
check(autoOrder.map { $0.stream.title } == [hdHeavy.title, hdLight.title, sdLight.title], "auto-play order puts the best stream first")
let lightRanked = autoOrder.first(where: { $0.stream.title == hdLight.title })!
check(StreamPicker.fitsCap(lightRanked, lineMbps: 3.0), "2 Mbps stream fits a 3 Mbps line with headroom")
check(!StreamPicker.fitsCap(lightRanked, lineMbps: 2.0), "2 Mbps stream does not fit a 2 Mbps line")
let pickSlow = StreamPicker.pickBest(streams: [hdHeavy, hdLight, sdLight], runtimeMinutes: 110, lineMbps: 3.0)
check(pickSlow?.stream.title == hdLight.title, "pickBest matches stream bitrate to line speed")
let probes = [
    hdHeavy.id: StreamProbeResult(kind: .ok(speedMbps: 5.0), bytesRead: 512 * 1024, httpStatus: 206),
    hdLight.id: StreamProbeResult(kind: .ok(speedMbps: 6.0), bytesRead: 512 * 1024, httpStatus: 206),
    sdLight.id: StreamProbeResult(kind: .ok(speedMbps: 10.0), bytesRead: 512 * 1024, httpStatus: 206)
]
check(StreamPicker.fittingCandidate(in: autoOrder, probes: probes)?.id == hdLight.id, "probe selection skips a stream heavier than the line")
let slowProbes = [
    hdHeavy.id: StreamProbeResult(kind: .ok(speedMbps: 2.0)),
    hdLight.id: StreamProbeResult(kind: .ok(speedMbps: 2.0)),
    sdLight.id: StreamProbeResult(kind: .ok(speedMbps: 2.0))
]
check(StreamPicker.fittingCandidate(in: autoOrder, probes: slowProbes) == nil, "no stream fits a 2 Mbps line")
check(StreamPicker.reachableFallback(in: autoOrder, probes: slowProbes)?.id == sdLight.id, "slow line falls back to the lowest bitrate reachable stream")
let deadProbes = [
    hdHeavy.id: StreamProbeResult(kind: .dead),
    hdLight.id: StreamProbeResult(kind: .unsupported),
    sdLight.id: StreamProbeResult(kind: .dead)
]
let mixedProbes = [
    hdHeavy.id: StreamProbeResult(kind: .dead),
    hdLight.id: StreamProbeResult(kind: .unsupported)
]
check(StreamPicker.fittingCandidate(in: autoOrder, probes: deadProbes) == nil, "dead probes do not pick a stream")
check(StreamPicker.reachableFallback(in: autoOrder, probes: deadProbes)?.id == hdLight.id, "range-blocked server is used after measured streams")
check(StreamPicker.reachableFallback(in: autoOrder, probes: mixedProbes)?.id == sdLight.id, "unprobed stream is tried before a range-blocked server")
check(StreamPicker.reachableFallback(in: autoOrder, probes: [:])?.id == hdHeavy.id, "no probes falls back to the best stream")
let deadFallback = StreamPicker.fallbackOrder(from: autoOrder, probes: deadProbes, excluding: hdLight.id, limit: 3)
check(deadFallback.map { $0.id } == [hdHeavy.id, sdLight.id], "fallback order keeps failed probe streams as a last resort")
let mixedFallback = StreamPicker.fallbackOrder(from: autoOrder, probes: mixedProbes, excluding: hdHeavy.id, limit: 1)
check(mixedFallback.map { $0.id } == [sdLight.id], "fallback order respects the limit and picks unprobed before range-blocked")

// Updater parsing, version compare and checksum tests
let packagesText = """
Package: app.stremioorigin.appletv
Version: 0.4.1
Architecture: appletvos-arm64
Filename: ./debs/stremio-autoplay-tvos_0.4.1_appletvos-arm64.deb
Size: 123456
SHA256: abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789
Description: Stremio Autoplay for Apple TV HD

"""
let entry = UpdaterService.parsePackages(packagesText)
check(entry?.version == "0.4.1", "updater reads the package version")
check(entry?.filename == "./debs/stremio-autoplay-tvos_0.4.1_appletvos-arm64.deb", "updater reads the deb filename")
check(entry?.size == 123456, "updater reads the deb size")
check(entry?.sha256 == "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789", "updater reads the SHA256")
check(UpdaterService.parsePackages(packagesText, package: "other.package") == nil, "updater ignores other packages")
check(UpdaterService.compareVersions("0.4.0", "0.3.9") > 0, "version 0.4.0 is newer than 0.3.9")
check(UpdaterService.compareVersions("0.4", "0.4.0") == 0, "version 0.4 equals 0.4.0")
check(UpdaterService.isNewer("0.5.0", than: "0.4.0"), "0.5.0 is a newer version")
check(!UpdaterService.isNewer("0.4.0", than: "0.4.0"), "same version is not newer")
let update = UpdaterService.latestUpdate(packagesText: packagesText, currentVersion: "0.4.0")
check(update?.version == "0.4.1", "updater finds a newer release")
check(update?.debURL.absoluteString == "https://zwyft.github.io/stremio-autoplay-apple-tv/debs/stremio-autoplay-tvos_0.4.1_appletvos-arm64.deb", "updater resolves the deb download URL")
check(UpdaterService.latestUpdate(packagesText: packagesText, currentVersion: "0.4.1") == nil, "updater does not offer the same version")
check(UpdaterService.latestUpdate(packagesText: "Package: other.package\nVersion: 9.9.9\n", currentVersion: "0.4.0") == nil, "updater ignores packages with another id")
check(UpdaterService.sha256Hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "SHA256 helper matches the test vector")
let sampleData = Data("stremio-update-test".utf8)
let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("updater-test-\(UUID().uuidString).deb")
try! sampleData.write(to: tempFile)
defer { try? FileManager.default.removeItem(at: tempFile) }
let sampleURL = URL(string: "https://example.com/update.deb")!
let goodUpdate = AppUpdate(version: "0.4.1", debURL: sampleURL, sha256: UpdaterService.sha256Hex(sampleData), size: sampleData.count)
do {
    try UpdaterService.verifyDownload(at: tempFile, update: goodUpdate)
    check(true, "download with matching size and SHA256 verifies")
} catch {
    check(false, "download with matching size and SHA256 verifies")
}
let wrongHash = AppUpdate(version: "0.4.1", debURL: sampleURL, sha256: String(repeating: "0", count: 64), size: sampleData.count)
do {
    try UpdaterService.verifyDownload(at: tempFile, update: wrongHash)
    check(false, "download with wrong SHA256 is rejected")
} catch {
    check(true, "download with wrong SHA256 is rejected")
}
let wrongSize = AppUpdate(version: "0.4.1", debURL: sampleURL, sha256: goodUpdate.sha256, size: sampleData.count + 1)
do {
    try UpdaterService.verifyDownload(at: tempFile, update: wrongSize)
    check(false, "download with wrong size is rejected")
} catch {
    check(true, "download with wrong size is rejected")
}

// Saved line speed cache tests
let suiteName = "LineSpeedCacheTests-\(UUID().uuidString)"
let cacheDefaults = UserDefaults(suiteName: suiteName)!
cacheDefaults.removePersistentDomain(forName: suiteName)
let measuredAt = Date(timeIntervalSince1970: 1_800_000_000)
check(LineSpeedCache.load(now: measuredAt, defaults: cacheDefaults) == nil, "no saved line speed returns nil")
LineSpeedCache.save(18.5, at: measuredAt, defaults: cacheDefaults)
let freshSpeed = LineSpeedCache.load(now: measuredAt.addingTimeInterval(600), defaults: cacheDefaults)
check(freshSpeed?.mbps == 18.5, "saved line speed loads within 10 minutes")
check(freshSpeed?.measuredAt == measuredAt, "saved line speed keeps its measurement time")
check(LineSpeedCache.load(now: measuredAt.addingTimeInterval(LineSpeedCache.maxAge - 1), defaults: cacheDefaults) != nil, "saved line speed is valid just before 30 minutes")
check(LineSpeedCache.load(now: measuredAt.addingTimeInterval(LineSpeedCache.maxAge), defaults: cacheDefaults) == nil, "saved line speed expires after 30 minutes")
check(LineSpeedCache.load(now: measuredAt.addingTimeInterval(-5), defaults: cacheDefaults) == nil, "saved line speed with a future time is ignored")
cacheDefaults.removePersistentDomain(forName: suiteName)
check(LineSpeedCache.load(now: measuredAt, defaults: cacheDefaults) == nil, "cleared line speed returns nil")
LineSpeedCache.save(0, at: measuredAt, defaults: cacheDefaults)
check(LineSpeedCache.load(now: measuredAt, defaults: cacheDefaults) == nil, "zero line speed is not saved")
LineSpeedCache.save(-4, at: measuredAt, defaults: cacheDefaults)
check(LineSpeedCache.load(now: measuredAt, defaults: cacheDefaults) == nil, "negative line speed is not saved")
cacheDefaults.removePersistentDomain(forName: suiteName)

// AutoPlayEngine saved line speed path
var healthCalls = 0
var fullCalls = 0
var savedSpeeds: [Double] = []
let savedSpeedPlan = await AutoPlayEngine.preparePlan(
    ranked: autoOrder,
    cachedSpeed: SavedLineSpeed(mbps: 5.0, measuredAt: Date()),
    saveSpeed: { savedSpeeds.append($0) },
    healthProbe: { _ in
        healthCalls += 1
        return StreamProbeResult(kind: .ok(speedMbps: 42.0), bytesRead: 256 * 1024, httpStatus: 206)
    },
    fullProbe: { _ in
        fullCalls += 1
        return StreamProbeResult(kind: .ok(speedMbps: 50.0))
    },
    progress: { _ in }
)
check(savedSpeedPlan.chosen?.id == hdLight.id, "saved line speed picks the stream that fits it")
check(healthCalls == 2 && fullCalls == 0, "fresh saved speed only runs health checks")
check(savedSpeeds.isEmpty, "fresh saved speed does not overwrite the stored speed")
check(savedSpeedPlan.usedSavedSpeed && savedSpeedPlan.measuredMbps == 5.0, "saved speed plan reports the saved speed")

var measuredHealthCalls = 0
var measuredFullCalls = 0
var measuredSavedSpeeds: [Double] = []
let fullProbePlan = await AutoPlayEngine.preparePlan(
    ranked: autoOrder,
    cachedSpeed: nil,
    saveSpeed: { measuredSavedSpeeds.append($0) },
    healthProbe: { _ in
        measuredHealthCalls += 1
        return StreamProbeResult(kind: .dead)
    },
    fullProbe: { _ in
        measuredFullCalls += 1
        return StreamProbeResult(kind: .ok(speedMbps: measuredFullCalls == 1 ? 5.0 : 6.0))
    },
    progress: { _ in }
)
check(fullProbePlan.chosen?.id == hdLight.id, "full probe picks the stream that fits measured speed")
check(measuredFullCalls == 2 && measuredHealthCalls == 0, "no saved speed runs the full speed probe")
check(measuredSavedSpeeds == [6.0], "fresh full measurement is saved")
check(!fullProbePlan.usedSavedSpeed && fullProbePlan.measuredMbps == 6.0, "full probe reports the median speed")

var deadHealthCalls = 0
var deadFullCalls = 0
let deadHealthPlan = await AutoPlayEngine.preparePlan(
    ranked: autoOrder,
    cachedSpeed: SavedLineSpeed(mbps: 5.0, measuredAt: Date()),
    saveSpeed: { _ in },
    healthProbe: { _ in
        deadHealthCalls += 1
        return StreamProbeResult(kind: .dead)
    },
    fullProbe: { _ in
        deadFullCalls += 1
        return StreamProbeResult(kind: .ok(speedMbps: 50.0))
    },
    progress: { _ in }
)
check(deadHealthPlan.chosen?.id == hdHeavy.id, "all dead health checks start the best playable stream")
check(deadHealthPlan.fallbacks.map { $0.id } == [hdLight.id, sdLight.id], "all dead health checks keep the fallback queue")
check(deadHealthCalls == 3 && deadFullCalls == 0, "saved speed path never runs the full probe")

// Up next episode order tests
let upNextEpisodes = [
    MetaVideo(id: "tt1:1:1", title: "One", overview: "", thumbnail: nil, season: 1, episode: 1, released: nil),
    MetaVideo(id: "tt1:1:2", title: "Two", overview: "", thumbnail: nil, season: 1, episode: 2, released: nil),
    MetaVideo(id: "tt1:2:1", title: "Three", overview: "", thumbnail: nil, season: 2, episode: 1, released: nil)
]
let seriesItem = CatalogItem(
    id: "tt1",
    type: "series",
    name: "Test Show",
    poster: nil,
    background: nil,
    logo: nil,
    description: "",
    releaseInfo: "",
    imdbRating: "",
    runtime: "",
    cast: [],
    genres: [],
    videos: upNextEpisodes
)
check(seriesItem.episodesAfter(upNextEpisodes[0]).map { $0.id } == ["tt1:1:2", "tt1:2:1"], "up next lists the remaining episodes in order")
check(seriesItem.episodesAfter(upNextEpisodes[1]).map { $0.id } == ["tt1:2:1"], "up next moves to the next season")
check(seriesItem.episodesAfter(upNextEpisodes[2]).isEmpty, "last episode has no up next episode")
check(seriesItem.episodesAfter(nil).isEmpty, "series with no current episode has no up next episode")
let missingEpisode = MetaVideo(id: "tt1:9:9", title: "Missing", overview: "", thumbnail: nil, season: 9, episode: 9, released: nil)
check(seriesItem.episodesAfter(missingEpisode).isEmpty, "episode outside the series has no up next episode")
let movieItem = CatalogItem(
    id: "tt2",
    type: "movie",
    name: "Test Movie",
    poster: nil,
    background: nil,
    logo: nil,
    description: "",
    releaseInfo: "",
    imdbRating: "",
    runtime: "",
    cast: [],
    genres: [],
    videos: upNextEpisodes
)
check(movieItem.episodesAfter(upNextEpisodes[0]).isEmpty, "movie has no up next episode")

// Fallback resume position tests
check(PlaybackResume.nextStartSeconds(failedAt: 754.2, previousStart: 0) == 754.2, "fallback keeps the failed stream time")
check(PlaybackResume.nextStartSeconds(failedAt: 0, previousStart: 754.2) == 754.2, "fallback keeps the last time if the next stream fails before it seeks")
check(PlaybackResume.nextStartSeconds(failedAt: 800, previousStart: 754.2) == 800, "fallback moves to a later failure time")
check(PlaybackResume.nextStartSeconds(failedAt: -5, previousStart: -10) == 0, "fallback ignores negative times")
check(PlaybackResume.nextStartSeconds(failedAt: .nan, previousStart: 30) == 30, "fallback ignores a missing failure time")
check(PlaybackResume.nextStartSeconds(failedAt: .infinity, previousStart: 0) == 0, "fallback ignores an infinite time")
check(PlaybackResume.milliseconds(for: 754.2) == 754200, "resume time converts to milliseconds")
check(PlaybackResume.milliseconds(for: 754.2006) == 754201, "resume time rounds to the nearest millisecond")
check(PlaybackResume.milliseconds(for: -3) == 0, "negative resume time converts to zero")
check(PlaybackResume.milliseconds(for: 9_000_000) == Int32.max, "very large resume time is clamped")
print("picker tests passed")
