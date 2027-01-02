import Foundation

/// What the target TV can show and decode. These values are for the Apple TV HD
/// (4th generation, A1625, A8): 1080p SDR, H.264 and HEVC up to 1080p, no HDR,
/// no Dolby Vision, no AV1 or VP9. The bitrate caps match the Android app's
/// low-memory TV rules.
struct TVCaps {
    let maxResolution: Int
    let supportsHDR: Bool
    let supportsDV: Bool
    let supportsAV1: Bool
    let supportsVP9: Bool
    let supportsHEVC: Bool
    let supportsHEVC10: Bool
    let supportsH264: Bool
    let lowRAM: Bool

    static let appleTVHD = TVCaps(
        maxResolution: 1080,
        supportsHDR: false,
        supportsDV: false,
        supportsAV1: false,
        supportsVP9: false,
        supportsHEVC: true,
        supportsHEVC10: true,
        supportsH264: true,
        lowRAM: true
    )

    func bitrateCap(resolution: Int) -> Double {
        if lowRAM {
            return resolution >= 2160 ? 10.0 : (resolution >= 1000 ? 12.0 : 6.0)
        }
        if resolution >= 2160 { return 80.0 }
        if resolution >= 1000 { return 35.0 }
        return 12.0
    }
}

struct RankedStream: Identifiable {
    let stream: StreamSource
    let score: Double
    let eligible: Bool
    let playable: Bool
    let resolution: Int
    let needMbps: Double
    let capMbps: Double
    let summary: String
    let facts: String
    let meta: String
    let warning: String?

    var id: UUID { stream.id }
    var tvCapMbps: Double {
        StreamPicker.tv.bitrateCap(resolution: resolution == 0 ? 720 : resolution)
    }
    var tier: Int {
        switch resolution {
        case 1080: return 0
        case 720: return 1
        case 480: return 2
        case 0: return 3
        default: return 4
        }
    }
}

/// Result of a short range request to a direct stream URL.
struct StreamProbeResult: Equatable {
    enum Kind: Equatable {
        /// The server sent video data and the download speed was measured.
        case ok(speedMbps: Double)
        /// The server answered but did not send a usable sample (for example Range is blocked).
        case unsupported
        /// The server could not be reached, returned an error, or sent an error page.
        case dead
    }

    let kind: Kind
    let bytesRead: Int
    let httpStatus: Int?

    init(kind: Kind, bytesRead: Int = 0, httpStatus: Int? = nil) {
        self.kind = kind
        self.bytesRead = bytesRead
        self.httpStatus = httpStatus
    }

    var speedMbps: Double? {
        if case .ok(let speed) = kind { return speed }
        return nil
    }

    var isDead: Bool {
        if case .dead = kind { return true }
        return false
    }
}

/// A line speed measured by a full stream probe.
struct SavedLineSpeed: Equatable {
    let mbps: Double
    let measuredAt: Date

    func isFresh(now: Date = Date(), maxAge: TimeInterval = LineSpeedCache.maxAge) -> Bool {
        let age = now.timeIntervalSince(measuredAt)
        return age >= 0 && age < maxAge
    }
}

/// Keeps the last measured line speed for a short time so Play can skip the
/// full speed probe and only check stream health.
enum LineSpeedCache {
    static let speedKey = "lastLineSpeedMbps"
    static let dateKey = "lastLineSpeedAt"
    static let maxAge: TimeInterval = 30 * 60

    static func save(_ mbps: Double, at date: Date = Date(), defaults: UserDefaults = .standard) {
        guard mbps.isFinite, mbps > 0 else { return }
        defaults.set(mbps, forKey: speedKey)
        defaults.set(date.timeIntervalSince1970, forKey: dateKey)
    }

    static func load(now: Date = Date(), defaults: UserDefaults = .standard) -> SavedLineSpeed? {
        guard defaults.object(forKey: speedKey) != nil, defaults.object(forKey: dateKey) != nil else { return nil }
        let mbps = defaults.double(forKey: speedKey)
        let stamp = defaults.double(forKey: dateKey)
        guard mbps.isFinite, mbps > 0, stamp > 0 else { return nil }
        let saved = SavedLineSpeed(mbps: mbps, measuredAt: Date(timeIntervalSince1970: stamp))
        return saved.isFresh(now: now) ? saved : nil
    }

    static func clear(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: speedKey)
        defaults.removeObject(forKey: dateKey)
    }
}

enum StreamPicker {
    static let tv = TVCaps.appleTVHD
    static let speedHeadroom = 1.15

    // MARK: Text rules, ported from the Android app's best.c

    private static let camWords: Set<String> = [
        "cam", "camrip", "hdcam", "hqcam", "hdts", "ts", "telesync", "telecine",
        "telecide", "scr", "screener", "dvdscr", "predvd", "camts"
    ]
    private static let camPhrases: [String] = [
        "cam rip", "hd cam", "hq cam", "hd ts", "tele sync", "dvd scr", "pre dvd", "cam recording"
    ]
    private static let junkWords: Set<String> = [
        "1xbet", "betting", "telegram", "password", "passwd", "zip", "rar", "exe",
        "apk", "fake", "spam", "malware", "phishing", "porn", "xxx", "onlyfans", "sample"
    ]
    private static let hardSubWords: Set<String> = [
        "hardcoded", "hardsub", "hardsubs", "hardsubbed", "hc", "hcsub", "esub",
        "esubs", "korsub", "burned", "burnt"
    ]
    private static let hardSubPhrases: [String] = [
        "hard coded", "hard sub", "burned in", "burnt in", "burn in", "kor sub", "double sub", "dub sub"
    ]
    private static let englishWords: Set<String> = ["english", "eng"]
    private static let otherLanguageWords: Set<String> = [
        "french", "fre", "fra", "vf", "vff", "vfq", "vfi", "truefrench", "francais",
        "spanish", "spa", "esp", "castellano", "latino", "espanol",
        "german", "ger", "deu", "deutsch", "italian", "ita", "italiano",
        "portuguese", "por", "dublado", "portugues", "russian", "rus",
        "ukrainian", "ukr", "polish", "pol", "lektor", "turkish", "tur",
        "arabic", "ara", "dutch", "nld", "hindi", "hin", "japanese", "jpn",
        "korean", "kor", "chinese", "chi", "mandarin", "swedish", "swe",
        "hebrew", "heb", "hungarian", "hun", "magyar", "czech", "cze", "cesky",
        "slovak", "slk", "slovensky", "romanian", "ron", "greek", "ell",
        "bulgarian", "serbian", "srpski", "croatian", "hrvatski", "dansk",
        "norsk", "suomi", "indonesian", "vietnamese", "persian", "farsi"
    ]
    private static let otherLanguageFlags: [String] = [
        "🇫🇷", "🇪🇸", "🇲🇽", "🇩🇪", "🇮🇹", "🇧🇷", "🇵🇹", "🇷🇺", "🇺🇦", "🇵🇱", "🇹🇷",
        "🇸🇦", "🇳🇱", "🇮🇳", "🇯🇵", "🇰🇷", "🇨🇳", "🇸🇪", "🇮🇱", "🇭🇺", "🇨🇿", "🇸🇰",
        "🇷🇴", "🇬🇷", "🇧🇬", "🇷🇸", "🇭🇷", "🇩🇰", "🇳🇴", "🇫🇮", "🇮🇩", "🇻🇳", "🇮🇷"
    ]
    private static let englishFlags: [String] = ["🇬🇧", "🇺🇸", "🇨🇦", "🇦🇺", "🇮🇪", "🇳🇿"]

    private static let sizeRegex = try? NSRegularExpression(pattern: "([0-9]+(?:[.,][0-9]+)?)\\s*(GiB|GB|MiB|MB)", options: [.caseInsensitive])
    private static let seedAfterRegex = try? NSRegularExpression(pattern: "seed(?:er)?s?\\s*[:=]?\\s*([0-9]+)", options: [.caseInsensitive])
    private static let seedBeforeRegex = try? NSRegularExpression(pattern: "([0-9]+)\\s*seeds?", options: [.caseInsensitive])

    private static func normalized(_ text: String) -> String {
        let lower = text.lowercased()
        var out = ""
        out.reserveCapacity(lower.count)
        for ch in lower {
            if "._-[](){}".contains(ch) {
                out.append(" ")
            } else {
                out.append(ch)
            }
        }
        return out
    }

    private static func words(_ normalized: String) -> Set<String> {
        return Set(normalized.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "\r" }).map(String.init))
    }

    private static func hasAnyWord(_ tokens: Set<String>, _ list: Set<String>) -> Bool {
        return !tokens.isDisjoint(with: list)
    }

    private static func hasPhrase(_ text: String, _ list: [String]) -> Bool {
        return list.contains { text.contains($0) }
    }

    static func resolutionLabel(_ text: String) -> String {
        let lower = text.lowercased()
        let tokens = words(normalized(text))
        if lower.contains("2160p") || tokens.contains("4k") || tokens.contains("uhd") { return "4K" }
        if lower.contains("1440p") || tokens.contains("2k") { return "1440p" }
        if lower.contains("1080p") || tokens.contains("fhd") { return "1080p" }
        if lower.contains("720p") { return "720p" }
        if lower.contains("576p") || lower.contains("480p") || tokens.contains("sd") { return "SD" }
        return ""
    }

    static func resolutionValue(_ label: String) -> Int {
        switch label {
        case "4K": return 2160
        case "1440p": return 1440
        case "1080p": return 1080
        case "720p": return 720
        case "SD": return 480
        default: return 0
        }
    }

    private static func sizeMB(_ text: String) -> Double {
        guard let regex = sizeRegex else { return 0 }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), match.numberOfRanges >= 3 else { return 0 }
        let numberText = ns.substring(with: match.range(at: 1)).replacingOccurrences(of: ",", with: ".")
        let unit = ns.substring(with: match.range(at: 2)).uppercased()
        guard let value = Double(numberText) else { return 0 }
        return unit.hasPrefix("G") ? value * 1024 : value
    }

    private static func seeds(_ text: String) -> Int? {
        if let range = text.range(of: "👤") {
            let tail = text[range.upperBound...]
            var digits = ""
            for ch in tail {
                if ch == " " && digits.isEmpty { continue }
                if ch.isNumber { digits.append(ch) } else if !digits.isEmpty { break } else if ch != " " { break }
            }
            if let value = Int(digits) { return value }
        }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        for regex in [seedAfterRegex, seedBeforeRegex] {
            if let regex = regex, let match = regex.firstMatch(in: text, range: full), match.numberOfRanges > 1 {
                if let value = Int(ns.substring(with: match.range(at: 1))) { return value }
            }
        }
        return nil
    }

    private static func audioLabel(_ lower: String, _ tokens: Set<String>) -> String {
        var audio = ""
        if lower.contains("truehd") {
            audio = "TrueHD"
        } else if hasDTS(lower) || tokens.contains("dts") {
            audio = "DTS"
        } else if tokens.contains("ddp") || lower.contains("dd+") || lower.contains("eac3") || lower.contains("e-ac3") || lower.contains("e-ac-3") || lower.contains("dolby digital plus") {
            audio = "EAC3"
        } else if tokens.contains("dd") || tokens.contains("ac3") || tokens.contains("ac-3") || lower.contains("dolby digital") || hasCodecChannels(lower, "dd") {
            audio = "AC3"
        } else if tokens.contains("aac") || hasCodecChannels(lower, "aac") || lower.contains("aac2") {
            audio = "AAC"
        } else if tokens.contains("opus") {
            audio = "Opus"
        } else if tokens.contains("flac") {
            audio = "FLAC"
        } else if tokens.contains("mp3") {
            audio = "MP3"
        }
        if lower.contains("atmos") {
            audio = audio.isEmpty ? "Atmos" : audio + " Atmos"
        }
        return audio
    }

    private static func hasDTS(_ lower: String) -> Bool {
        guard lower.contains("dts") else { return false }
        let tokens = words(normalized(lower))
        return tokens.contains("dts") || lower.contains("dts hd") || lower.contains("dts-hd") || lower.contains("dts x") || lower.contains("dts-x")
    }

    private static func hasCodecChannels(_ lower: String, _ codec: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: "(?<![a-z0-9])" + codec + " ?[257] ?[01](?![a-z0-9])", options: [.caseInsensitive]) else { return false }
        let ns = lower as NSString
        return regex.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)) != nil
    }

    private static func tvCap(_ resolution: Int) -> Double {
        tv.bitrateCap(resolution: resolution)
    }

    // MARK: Ranking

    static func rank(streams: [StreamSource], runtimeMinutes: Double?, lineMbps: Double = 100) -> [RankedStream] {
        let runtime = max(1, runtimeMinutes ?? 110)
        return streams.map { stream in
            evaluate(stream: stream, runtimeMinutes: runtime, lineMbps: lineMbps)
        }.sorted { lhs, rhs in
            if lhs.eligible != rhs.eligible { return lhs.eligible && !rhs.eligible }
            if lhs.playable != rhs.playable { return lhs.playable && !rhs.playable }
            if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.needMbps < rhs.needMbps
        }
    }

    static func pickBest(streams: [StreamSource], runtimeMinutes: Double?, lineMbps: Double = 100) -> RankedStream? {
        let ranked = rank(streams: streams, runtimeMinutes: runtimeMinutes, lineMbps: lineMbps)
        let eligible = ranked.filter { $0.eligible && $0.playable }
        let withinCap = eligible.filter { fitsCap($0, lineMbps: lineMbps) }
        let pool = withinCap.isEmpty ? eligible : withinCap
        return pool.sorted { lhs, rhs in
            if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
            if withinCap.isEmpty {
                if lhs.needMbps != rhs.needMbps { return lhs.needMbps < rhs.needMbps }
            }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.needMbps < rhs.needMbps
        }.first
    }

    /// True when the stream bitrate plus headroom fits both the TV decoder limit
    /// and the measured (or assumed) line speed.
    static func fitsCap(_ candidate: RankedStream, lineMbps: Double, headroom: Double = speedHeadroom) -> Bool {
        let cap = min(lineMbps, candidate.tvCapMbps)
        return candidate.needMbps * headroom <= cap
    }

    /// Direct streams that can play on this TV, in the order autoplay should try them:
    /// best resolution and score first, then lower bitrate as a tie breaker.
    static func playableOrder(from ranked: [RankedStream]) -> [RankedStream] {
        ranked
            .filter { $0.eligible && $0.playable && $0.stream.isDirect && $0.stream.url != nil }
            .sorted { lhs, rhs in
                if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.needMbps < rhs.needMbps
            }
    }

    static func autoPlayOrder(streams: [StreamSource], runtimeMinutes: Double?, lineMbps: Double = 100) -> [RankedStream] {
        playableOrder(from: rank(streams: streams, runtimeMinutes: runtimeMinutes, lineMbps: lineMbps))
    }

    /// Best probed stream that was reachable and whose bitrate fits the measured speed.
    static func fittingCandidate(in candidates: [RankedStream], probes: [UUID: StreamProbeResult], headroom: Double = speedHeadroom) -> RankedStream? {
        for candidate in candidates {
            guard let speed = probes[candidate.id]?.speedMbps, speed > 0 else { continue }
            guard candidate.needMbps * headroom <= speed else { continue }
            guard candidate.needMbps * headroom <= candidate.tvCapMbps else { continue }
            return candidate
        }
        return nil
    }

    /// When no stream fits the measured speed, pick a reachable stream with the
    /// lowest bitrate first. It has the best chance to play without stutter.
    /// If no stream was measured, use the best unprobed stream, then a server
    /// that blocked the Range probe, then nil.
    static func reachableFallback(in candidates: [RankedStream], probes: [UUID: StreamProbeResult], headroom: Double = speedHeadroom) -> RankedStream? {
        var bestMeasured: RankedStream?
        for candidate in candidates {
            guard probes[candidate.id]?.speedMbps != nil else { continue }
            guard candidate.needMbps * headroom <= candidate.tvCapMbps else { continue }
            if let current = bestMeasured {
                if candidate.needMbps < current.needMbps { bestMeasured = candidate }
            } else {
                bestMeasured = candidate
            }
        }
        if let bestMeasured = bestMeasured { return bestMeasured }
        if let unprobed = candidates.first(where: { probes[$0.id] == nil }) { return unprobed }
        return candidates.first { probes[$0.id]?.kind == .unsupported }
    }

    /// Order for Player fallback attempts: measured reachable streams first (lowest
    /// bitrate first), then unprobed streams in rank order, then servers that
    /// blocked the probe, then streams that failed the probe.
    static func fallbackOrder(from candidates: [RankedStream], probes: [UUID: StreamProbeResult], excluding chosenID: UUID?, limit: Int) -> [RankedStream] {
        let rest = candidates.filter { $0.id != chosenID }
        let measured = rest.filter { probes[$0.id]?.speedMbps != nil }.sorted { lhs, rhs in
            if lhs.needMbps != rhs.needMbps { return lhs.needMbps < rhs.needMbps }
            if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
            return lhs.score > rhs.score
        }
        let unprobed = rest.filter { probes[$0.id] == nil }
        let unsupported = rest.filter { probes[$0.id]?.kind == .unsupported }
        let dead = rest.filter { probes[$0.id]?.isDead == true }
        return Array((measured + unprobed + unsupported + dead).prefix(max(0, limit)))
    }

    private static func evaluate(stream: StreamSource, runtimeMinutes: Double, lineMbps: Double) -> RankedStream {
        let raw = stream.combinedText
        let lower = raw.lowercased()
        let normalizedText = normalized(raw)
        let tokens = words(normalizedText)
        let resLabel = resolutionLabel(raw)
        let resolution = resolutionValue(resLabel)
        let hdrInfo = hdrFlags(lower, tokens)
        let audio = audioLabel(lower, tokens)
        let mb = sizeMB(raw)
        let hasDirect = stream.isDirect
        let seeds = seeds(raw)
        // VLCKit decodes DTS and TrueHD, so those sound tracks do not block playback.
        let cap = hasDirect ? lineMbps : min(lineMbps, seeds.map { 2 + Double($0) * 0.8 } ?? 4)

        var resLabelForFacts = resLabel.isEmpty ? "SD" : resLabel
        if !resLabel.isEmpty && resLabel != "SD" { resLabelForFacts = resLabel }
        var factParts: [String] = []
        factParts.append(resLabelForFacts)
        if !hdrInfo.label.isEmpty { factParts.append(hdrInfo.label) }
        if !audio.isEmpty { factParts.append(audio) }
        let langGiven = hasOtherLanguage(lower, tokens)
        if !langGiven && hasEnglish(lower, tokens) {
            factParts.append("EN")
        }
        let facts = factParts.joined(separator: "  ·  ")

        var metaParts: [String] = []
        if mb > 0 {
            metaParts.append(mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : "\(Int((mb).rounded())) MB")
        }
        if hasDirect {
            metaParts.append("Direct")
        } else if let seeds = seeds {
            metaParts.append("\(seeds) seeds")
        } else {
            metaParts.append("Torrent")
        }
        let meta = metaParts.joined(separator: "  ·  ")

        var summaryParts: [String] = []
        if !resLabel.isEmpty { summaryParts.append(resLabel) }
        if !hdrInfo.label.isEmpty { summaryParts.append(hdrInfo.label) }
        if !audio.isEmpty { summaryParts.append(audio) }
        if mb > 0 {
            summaryParts.append(mb >= 1024 ? String(format: "%.1f GB", mb / 1024) : "\(Int((mb).rounded())) MB")
        }
        summaryParts.append(hasDirect ? "Direct" : (seeds.map { "\($0) seeds" } ?? "Torrent"))
        let summary = summaryParts.joined(separator: "  ·  ")

        let bits = bitsFor(text: lower, tokens: tokens)
        let need = mb > 0 ? mb * 8 / (runtimeMinutes * 60) : defaultBitrate(resolution: resolution)
        let score = score(
            text: lower, tokens: tokens, resolution: resolution, hdr: hdrInfo,
            audio: audio, mb: mb, need: need, seeds: seeds,
            direct: hasDirect, langGiven: langGiven
        )

        // The checks below follow best.c: what cannot play is never picked.
        if isCam(text: normalizedText, tokens: tokens) {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: false, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "Camera recording")
        }
        if isJunk(tokens: tokens) {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: false, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "Junk or fake release")
        }
        if isHardSub(text: normalizedText, tokens: tokens) {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: false, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "Subtitles are burned into the picture")
        }
        if langGiven && !hasEnglish(lower, tokens) {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: false, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "Not English audio")
        }
        if !hasDirect {
            let warning = (seeds ?? 0) < 8 ? "Torrent only; needs a debrid addon. Few seeds." : "Torrent only; needs a debrid addon"
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: false, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: warning)
        }
        if hasDirect && uncached(lower) {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "Not cached yet: slow to start")
        }
        if resolution > tv.maxResolution && resolution != 0 {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "Above your TV's 1080p")
        }
        if bits.hi10 {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "10-bit H.264 is not supported by this TV")
        }
        if bits.av1 && !tv.supportsAV1 {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "This TV cannot play AV1 video")
        }
        if bits.vp9 && !tv.supportsVP9 {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "This TV cannot play VP9 video")
        }
        if bits.hevc10 && !tv.supportsHEVC10 {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "This TV cannot play HEVC 10-bit video")
        }
        if bits.hevc && !bits.ten && !tv.supportsHEVC {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "This TV cannot play HEVC video")
        }
        if bits.avc && !tv.supportsH264 {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "This TV cannot play H.264 video")
        }
        if hdrInfo.dv && !tv.supportsDV {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "Dolby Vision; this TV has no Dolby Vision")
        }
        if hdrInfo.hdr && !tv.supportsHDR {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "HDR; this TV has no HDR")
        }
        let tvCap = tvCap(resolution == 0 ? 720 : resolution)
        if mb > 0 && need * speedHeadroom > tvCap {
            return RankedStream(stream: stream, score: -9999, eligible: false, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: "Too heavy for this TV")
        }
        return RankedStream(stream: stream, score: score, eligible: true, playable: true, resolution: resolution, needMbps: need, capMbps: cap, summary: summary, facts: facts, meta: meta, warning: nil)
    }

    private struct HdrInfo {
        let dv: Bool
        let hdr: Bool
        let label: String
    }

    private struct Bits {
        let av1: Bool
        let vp9: Bool
        let hevc: Bool
        let hevc10: Bool
        let avc: Bool
        let hi10: Bool
        let ten: Bool
    }

    private static func hdrFlags(_ lower: String, _ tokens: Set<String>) -> HdrInfo {
        let dv = tokens.contains("dv") || tokens.contains("dovi") || lower.contains("dolby vision") || lower.contains("dolbyvision")
        let hdr10Plus = lower.contains("hdr10+") || lower.contains("hdr10 plus") || lower.contains("hdr10plus") || tokens.contains("hdr10p")
        let hdr10 = tokens.contains("hdr10") || lower.contains("hdr 10")
        let plainHdr = tokens.contains("hdr") || tokens.contains("hdr10") || tokens.contains("hlg") || lower.contains("hdr 10") || hdr10Plus || hdr10
        var labels: [String] = []
        if dv { labels.append("DV") }
        if hdr10Plus { labels.append("HDR10+") }
        else if hdr10 { labels.append("HDR10") }
        else if plainHdr && !dv { labels.append("HDR") }
        return HdrInfo(dv: dv, hdr: plainHdr, label: labels.joined(separator: " "))
    }

    private static func bitsFor(text lower: String, tokens: Set<String>) -> Bits {
        let ten = tokens.contains("10bit") || tokens.contains("10bits") || lower.contains("10 bit") || tokens.contains("main10") || lower.contains("main 10") || tokens.contains("hi10") || tokens.contains("hi10p")
        var hevc = tokens.contains("x265") || tokens.contains("hevc") || tokens.contains("h265") || lower.contains("h 265")
        let avc = tokens.contains("x264") || tokens.contains("h264") || lower.contains("h 264") || tokens.contains("avc")
        let av1 = tokens.contains("av1") || tokens.contains("av01")
        let vp9 = tokens.contains("vp9") || lower.contains("vp 9")
        // 10-bit H.264 (Hi10P) cannot decode on this TV and must not be treated
        // as HEVC. A bare "10bit" tag with no codec still defaults to HEVC.
        let hi10 = (tokens.contains("hi10") || tokens.contains("hi10p") || (ten && avc)) && !hevc
        if ten && !hevc && !avc { hevc = true }
        return Bits(av1: av1, vp9: vp9, hevc: hevc, hevc10: hevc && ten, avc: avc, hi10: hi10, ten: ten)
    }

    private static func score(text lower: String, tokens: Set<String>, resolution: Int, hdr: HdrInfo, audio: String, mb: Double, need: Double, seeds: Int?, direct: Bool, langGiven: Bool) -> Double {
        let rr = resolution == 0 ? 720 : resolution
        var score: Double
        switch rr {
        case 2160: score = 400
        case 1440: score = 340
        case 1080: score = 300
        case 720: score = 200
        default: score = 80
        }
        if resolution == 0 { score -= 40 }
        if lower.contains("remux") { score += 30 }
        else if lower.contains("bluray") || lower.contains("blu ray") || lower.contains("bdrip") || lower.contains("brrip") { score += 24 }
        else if lower.contains("webdl") || lower.contains("web dl") || lower.contains("webrip") || tokens.contains("web") { score += 20 }
        else if lower.contains("hdtv") { score += 4 }
        if hdr.dv {
            score += tv.supportsDV ? 30 : (hdr.hdr ? (tv.supportsHDR ? 8 : -40) : 0)
        } else if hdr.hdr {
            score += tv.supportsHDR ? 20 : -60
        }
        let bits = bitsFor(text: lower, tokens: tokens)
        if bits.avc && tv.lowRAM { score += 6 } else if bits.hevc && !bits.ten { score += 2 }
        if audio.contains("TrueHD") || audio.contains("DTS") {
            score += 16
        } else if audio.contains("EAC3") {
            score += 14
        } else if audio.contains("AC3") {
            score += 12
        } else if audio.contains("AAC") {
            score += 8
        } else if audio.contains("Opus") || audio.contains("FLAC") {
            score -= 15
        }
        if audio.contains("Atmos") { score += 2 }
        if langGiven {
            score += hasEnglish(lower, tokens) ? 45 : -160
        } else if hasEnglish(lower, tokens) {
            score += 60
        }
        if mb > 0 {
            score += min(18, need / (rr >= 2160 ? 20 : rr >= 1440 ? 10 : rr >= 1000 ? 6 : 3) * 8)
        }
        if direct {
            score += 40
        } else {
            if let seeds = seeds {
                score += min(45, 7 * log2(Double(seeds + 1))) - 35
            } else {
                score -= 80
            }
        }
        return score
    }

    private static func defaultBitrate(resolution: Int) -> Double {
        switch resolution {
        case 2160: return 22
        case 1440: return 12
        case 1080: return 8
        case 720: return 4
        default: return 2
        }
    }

    private static func isCam(text: String, tokens: Set<String>) -> Bool {
        return hasAnyWord(tokens, camWords) || hasPhrase(text, camPhrases)
    }

    private static func isJunk(tokens: Set<String>) -> Bool {
        return hasAnyWord(tokens, junkWords)
    }

    private static func isHardSub(text: String, tokens: Set<String>) -> Bool {
        return hasAnyWord(tokens, hardSubWords) || hasPhrase(text, hardSubPhrases)
    }

    private static func hasEnglish(_ lower: String, _ tokens: Set<String>) -> Bool {
        return hasAnyWord(tokens, englishWords) || englishFlags.contains { lower.contains($0) }
    }

    private static func hasOtherLanguage(_ lower: String, _ tokens: Set<String>) -> Bool {
        return hasAnyWord(tokens, otherLanguageWords) || otherLanguageFlags.contains { lower.contains($0) }
    }

    private static func uncached(_ lower: String) -> Bool {
        return lower.contains("download]") || lower.contains("uncached") || lower.contains("needs to download") || lower.contains("⏳")
    }
}
