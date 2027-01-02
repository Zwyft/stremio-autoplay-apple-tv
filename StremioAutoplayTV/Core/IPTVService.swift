import Foundation
import Compression

struct M3UPlaylist {
    let channels: [LiveChannel]
    let epgURLs: [URL]
}

struct IPTVCountry: Identifiable, Equatable {
    let code: String
    let name: String
    var id: String { code }
}

enum IPTVService {
    static let playlistBase = "https://iptv-org.github.io/iptv"

    static let countries: [IPTVCountry] = [
        IPTVCountry(code: "us", name: "United States"),
        IPTVCountry(code: "uk", name: "United Kingdom"),
        IPTVCountry(code: "ca", name: "Canada"),
        IPTVCountry(code: "au", name: "Australia"),
        IPTVCountry(code: "ie", name: "Ireland"),
        IPTVCountry(code: "nz", name: "New Zealand"),
        IPTVCountry(code: "za", name: "South Africa"),
        IPTVCountry(code: "sg", name: "Singapore")
    ]

    static func countryName(_ code: String) -> String {
        return countries.first(where: { $0.code == code })?.name ?? code.uppercased()
    }

    static func playlistURL(country: String) -> URL {
        return URL(string: "\(playlistBase)/countries/\(country).m3u")!
    }

    static var sportsPlaylistURL: URL {
        return URL(string: "\(playlistBase)/categories/sports.m3u")!
    }

    // MARK: Playlist

    static func fetchPlaylist(url: URL) async throws -> M3UPlaylist {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw StremioError.message("The channel list answered with error \(http.statusCode).")
        }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let playlist = parseM3U(text)
        if playlist.channels.isEmpty {
            throw StremioError.message("The channel list has no channels.")
        }
        return playlist
    }

    static func parseM3U(_ text: String) -> M3UPlaylist {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var epgURLs: [URL] = []
        var channels: [LiveChannel] = []
        var seen = Set<String>()
        var pending: [String: String]?
        var pendingName = ""
        var pendingGroup = "Live"

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXTM3U") {
                let attrs = attributes(in: line)
                for key in ["x-tvg-url", "url-tvg", "tvg-url"] {
                    if let value = attrs[key] {
                        for piece in value.components(separatedBy: ",") {
                            if let url = safeURL(piece.trimmingCharacters(in: .whitespacesAndNewlines)), !epgURLs.contains(url) {
                                epgURLs.append(url)
                            }
                        }
                    }
                }
                continue
            }
            if line.hasPrefix("#EXTINF") {
                pending = attributes(in: line)
                pendingGroup = pending?["group-title"] ?? "Live"
                if let comma = line.lastIndex(of: ",") {
                    pendingName = String(line[line.index(after: comma)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    pendingName = pending?["tvg-name"] ?? "Channel"
                }
                if pendingName.isEmpty { pendingName = pending?["tvg-name"] ?? "Channel" }
                continue
            }
            if line.hasPrefix("#") { continue }
            guard let url = safeURL(line), let attrs = pending else { continue }
            let lower = url.scheme?.lowercased() ?? ""
            guard lower == "http" || lower == "https" else { pending = nil; continue }
            let tvgId = attrs["tvg-id"] ?? ""
            let tvgName = attrs["tvg-name"] ?? ""
            var name = pendingName.isEmpty ? tvgName : pendingName
            if name.isEmpty { name = tvgId.isEmpty ? "Channel" : tvgId }
            let logo = safeURL(attrs["tvg-logo"])
            let id = LiveChannel.makeId(tvgId: tvgId, url: url.absoluteString)
            if !seen.contains(id) && channels.count < 5000 {
                seen.insert(id)
                channels.append(LiveChannel(id: id, tvgId: tvgId, name: name, logo: logo, group: pendingGroup, url: url))
            }
            pending = nil
            pendingName = ""
            pendingGroup = "Live"
        }
        return M3UPlaylist(channels: channels, epgURLs: epgURLs)
    }

    static func filterSportsChannels(_ channels: [LiveChannel]) -> [LiveChannel] {
        let regions = [".us", ".uk", ".ca", ".au", ".ie", ".nz", ".za", ".sg"]
        return channels.filter { channel in
            let id = channel.tvgId.lowercased()
            if id.isEmpty { return false }
            return regions.contains { region in
                if let range = id.range(of: region) {
                    let after = id[range.upperBound...]
                    return after.isEmpty || after.hasPrefix("@")
                }
                return false
            }
        }
    }

    // MARK: TV guide

    static func fetchGuide(epgURLs: [URL], channels: [LiveChannel]) async -> TVGuide {
        guard let listedURL = epgURLs.first else { return .empty }
        var needed = Set<String>()
        for channel in channels {
            if !channel.tvgId.isEmpty {
                needed.insert(channel.tvgId)
                if let at = channel.tvgId.firstIndex(of: "@") {
                    needed.insert(String(channel.tvgId[..<at]))
                }
            }
        }
        guard !needed.isEmpty else { return .empty }

        // The playlist points at guide.xml.gz. Try guide.xml first: it is plain
        // XML and needs no unpacking on the Apple TV.
        if listedURL.absoluteString.hasSuffix(".gz"),
           let plain = URL(string: String(listedURL.absoluteString.dropLast(3))) {
            if let data = await download(plain), let guide = parseGuideData(data, needed: needed), !guide.isEmpty {
                return guide
            }
        }
        if let raw = await download(listedURL) {
            var data = raw
            if data.count > 2, data[0] == 0x1f, data[1] == 0x8b {
                if let unpacked = gunzip(data) { data = unpacked }
            }
            if let guide = parseGuideData(data, needed: needed) {
                return guide
            }
        }
        return .empty
    }

    private static func download(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 75)
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
            return data
        } catch {
            return nil
        }
    }

    private static func parseGuideData(_ data: Data, needed: Set<String>) -> TVGuide? {
        // A quick check stops an HTML error page from going into the XML parser.
        let prefix = String(data: data.prefix(512), encoding: .utf8) ?? ""
        guard prefix.contains("<tv") || prefix.contains("<?xml") else { return nil }
        let delegate = XMLTVDelegate(needed: needed)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        if parser.parse() || !delegate.programs.isEmpty {
            return TVGuide(programsByChannel: delegate.programs, updatedAt: Date())
        }
        return nil
    }

    static func gunzip(_ data: Data) -> Data? {
        guard data.count > 18, data[0] == 0x1f, data[1] == 0x8b else { return nil }
        let flags = data[3]
        var offset = 10
        if flags & 0x04 != 0 {
            guard offset + 2 <= data.count else { return nil }
            let xlen = Int(data[offset]) | (Int(data[offset + 1]) << 8)
            offset += 2 + xlen
        }
        if flags & 0x08 != 0 {
            while offset < data.count && data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x10 != 0 {
            while offset < data.count && data[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { offset += 2 }
        guard offset < data.count - 8 else { return nil }
        let deflated = data.subdata(in: offset..<(data.count - 8))
        return inflate(deflated)
    }

    private static func inflate(_ data: Data) -> Data? {
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(stream) }
        let bufferSize = 64 * 1024
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { destination.deallocate() }
        var output = Data()
        var finalStatus = COMPRESSION_STATUS_OK
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            stream.pointee.src_ptr = base
            stream.pointee.src_size = data.count
            repeat {
                stream.pointee.dst_ptr = destination
                stream.pointee.dst_size = bufferSize
                finalStatus = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                if finalStatus == COMPRESSION_STATUS_OK || finalStatus == COMPRESSION_STATUS_END {
                    let count = bufferSize - stream.pointee.dst_size
                    if count > 0 { output.append(destination, count: count) }
                }
            } while finalStatus == COMPRESSION_STATUS_OK
        }
        return finalStatus == COMPRESSION_STATUS_END ? output : nil
    }

    private static let attributeRegex = try? NSRegularExpression(pattern: "([A-Za-z0-9_-]+)=\"([^\"]*)\"", options: [])

    private static func attributes(in line: String) -> [String: String] {
        guard let regex = attributeRegex else { return [:] }
        let ns = line as NSString
        var result: [String: String] = [:]
        for match in regex.matches(in: line, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges >= 3 {
            let key = ns.substring(with: match.range(at: 1)).lowercased()
            result[key] = ns.substring(with: match.range(at: 2))
        }
        return result
    }
}

private final class XMLTVDelegate: NSObject, XMLParserDelegate {
    let needed: Set<String>
    let now: Date
    let windowStart: Date
    let windowEnd: Date
    var programs: [String: [EPGProgram]] = [:]

    private var activeChannel: String?
    private var activeStart: Date?
    private var activeStop: Date?
    private var title = ""
    private var detail = ""
    private var inTitle = false
    private var inDetail = false

    private let spacedFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss Z"
        return formatter
    }()

    private let plainFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMddHHmmss"
        return formatter
    }()

    init(needed: Set<String>) {
        self.needed = needed
        self.now = Date()
        self.windowStart = now.addingTimeInterval(-2 * 3600)
        self.windowEnd = now.addingTimeInterval(10 * 3600)
        super.init()
    }

    private func parseDate(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let date = spacedFormatter.date(from: text) { return date }
        let first = text.components(separatedBy: " ").first ?? text
        return plainFormatter.date(from: first)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "programme" {
            let channel = attributeDict["channel"] ?? ""
            guard needed.contains(channel), let start = parseDate(attributeDict["start"] ?? ""), let stop = parseDate(attributeDict["stop"] ?? "") else {
                activeChannel = nil
                return
            }
            guard stop > windowStart && start < windowEnd else {
                activeChannel = nil
                return
            }
            activeChannel = channel
            activeStart = start
            activeStop = stop
            title = ""
            detail = ""
        } else if activeChannel != nil && elementName == "title" {
            inTitle = true
        } else if activeChannel != nil && elementName == "desc" {
            inDetail = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inTitle { title += string }
        if inDetail { detail += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if elementName == "title" {
            inTitle = false
        } else if elementName == "desc" {
            inDetail = false
        } else if elementName == "programme" {
            if let channel = activeChannel, let start = activeStart, let stop = activeStop {
                let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleanTitle.isEmpty {
                    let program = EPGProgram(
                        id: "\(channel)|\(start.timeIntervalSince1970)",
                        channelId: channel,
                        title: cleanTitle,
                        description: detail.trimmingCharacters(in: .whitespacesAndNewlines),
                        start: start,
                        stop: stop
                    )
                    programs[channel, default: []].append(program)
                }
            }
            activeChannel = nil
            activeStart = nil
            activeStop = nil
            title = ""
            detail = ""
            inTitle = false
            inDetail = false
        }
    }

    func parserDidEndDocument(_ parser: XMLParser) {
        for key in programs.keys {
            programs[key]?.sort { $0.start < $1.start }
        }
    }
}
