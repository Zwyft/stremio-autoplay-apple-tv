import Foundation

struct SubtitleCue: Equatable {
    let start: TimeInterval
    let end: TimeInterval
    let text: String
}

enum SubtitleService {
    /// Reads SRT and WebVTT text into timed cues. Subtitles stay off until the
    /// player menu turns them on.
    static func parse(_ raw: String) -> [SubtitleCue] {
        var text = raw
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let blocks = text.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timing = lines[timingIndex]
            let pieces = timing.components(separatedBy: "-->")
            guard pieces.count == 2 else { continue }
            let start = timestamp(pieces[0])
            let endText = pieces[1].trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? ""
            let end = timestamp(endText)
            guard end > start else { continue }
            var bodyLines = Array(lines[(timingIndex + 1)...])
            while let last = bodyLines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                bodyLines.removeLast()
            }
            var body = bodyLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            body = body.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            body = body.replacingOccurrences(of: "\\{[^}]*\\}", with: "", options: .regularExpression)
            body = body.replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty {
                cues.append(SubtitleCue(start: start, end: end, text: body))
            }
        }
        return cues.sorted { $0.start < $1.start }
    }

    static func timestamp(_ raw: String) -> TimeInterval {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.split(separator: ":").map { Double($0) ?? 0 }
        if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        }
        if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        }
        return parts.first ?? 0
    }

    static func cue(at time: TimeInterval, in cues: [SubtitleCue]) -> SubtitleCue? {
        // Cues are sorted. Find the last cue that starts before or at time.
        var low = 0
        var high = cues.count - 1
        var found: SubtitleCue?
        while low <= high {
            let mid = (low + high) / 2
            if cues[mid].start <= time {
                found = cues[mid]
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        if let cue = found, time < cue.end { return cue }
        return nil
    }

    static func loadCues(from url: URL) async throws -> [SubtitleCue] {
        let text = try await StremioAPI.fetchSubtitleText(url: url)
        return parse(text)
    }
}
