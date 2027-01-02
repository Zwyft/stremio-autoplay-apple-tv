import Foundation

struct AutoPlayPlan {
    let chosen: RankedStream?
    let fallbacks: [RankedStream]
    let measuredMbps: Double?
    let usedSavedSpeed: Bool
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
}

/// Result of checking one direct stream with a short range request.
final class StreamProbeDelegate: NSObject, URLSessionDataDelegate {
    /// Do not count a short burst as a high line speed. A 512 KB burst in
    /// 50 ms counts as 0.4 s, which gives 10.5 Mbps instead of 83.9 Mbps.
    static let minSampleSeconds: TimeInterval = 0.4

    private let sampleBytes: Int
    private let minUsefulBytes: Int
    private let lock = NSLock()
    private var continuation: CheckedContinuation<StreamProbeResult, Never>?
    private var task: URLSessionDataTask?
    private var startTime = Date()
    private var firstByteTime: Date?
    private var bytesRead = 0
    private var statusCode: Int?
    private var contentType = ""
    private var finished = false

    init(sampleBytes: Int, minUsefulBytes: Int) {
        self.sampleBytes = sampleBytes
        self.minUsefulBytes = min(sampleBytes, max(1, minUsefulBytes))
    }

    func start(task: URLSessionDataTask, continuation: CheckedContinuation<StreamProbeResult, Never>) {
        lock.lock()
        self.task = task
        self.continuation = continuation
        self.startTime = Date()
        lock.unlock()
        task.resume()
    }

    func timeout() {
        finishFromCollectedBytes()
    }

    private func finish(_ result: StreamProbeResult) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let pending = continuation
        let running = task
        continuation = nil
        task = nil
        lock.unlock()
        running?.cancel()
        pending?.resume(returning: result)
    }

    private func speedMbps(bytes: Int, start: Date, first: Date?) -> Double {
        let begin = first ?? start
        let elapsed = max(Date().timeIntervalSince(begin), Self.minSampleSeconds)
        return Double(bytes) * 8.0 / elapsed / 1_000_000.0
    }

    /// Classify a probe from the bytes received so far. Used for a full sample,
    /// an early end of stream and the timeout, so all three use the same rules.
    private func finishFromCollectedBytes() {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        let count = bytesRead
        let status = statusCode
        let first = firstByteTime
        let start = startTime
        let type = contentType
        lock.unlock()

        if type.contains("mpegurl") && count > 0 {
            finish(StreamProbeResult(kind: .unsupported, bytesRead: count, httpStatus: status))
            return
        }
        if count >= minUsefulBytes {
            let speed = speedMbps(bytes: count, start: start, first: first)
            finish(StreamProbeResult(kind: .ok(speedMbps: speed), bytesRead: count, httpStatus: status))
            return
        }
        finish(StreamProbeResult(kind: .dead, bytesRead: count, httpStatus: status))
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            finish(StreamProbeResult(kind: .dead, bytesRead: 0, httpStatus: nil))
            completionHandler(.cancel)
            return
        }
        let code = http.statusCode
        let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        lock.lock()
        statusCode = code
        contentType = type
        lock.unlock()

        if !(200...299).contains(code) {
            // 403/405/416/501 often mean the server blocks Range probes but can
            // still play in VLC. Keep the stream as an unsupported backup.
            let kind: StreamProbeResult.Kind = [403, 405, 416, 501].contains(code) ? .unsupported : .dead
            finish(StreamProbeResult(kind: kind, bytesRead: 0, httpStatus: code))
            completionHandler(.cancel)
            return
        }
        if type.contains("text/html") || type.contains("application/json") || type.contains("text/plain") {
            finish(StreamProbeResult(kind: .dead, bytesRead: 0, httpStatus: code))
            completionHandler(.cancel)
            return
        }
        if type.contains("mpegurl") {
            finish(StreamProbeResult(kind: .unsupported, bytesRead: 0, httpStatus: code))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if firstByteTime == nil { firstByteTime = Date() }
        bytesRead += data.count
        let count = bytesRead
        lock.unlock()
        if count >= sampleBytes {
            finishFromCollectedBytes()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if error == nil {
            finishFromCollectedBytes()
        } else {
            lock.lock()
            let count = bytesRead
            let status = statusCode
            lock.unlock()
            finish(StreamProbeResult(kind: .dead, bytesRead: count, httpStatus: status))
        }
    }
}

enum StreamProbe {
    /// Read up to 2 MB, or stop at the timeout. The speed uses at least a
    /// 0.4 second window, so a short TCP burst cannot look like a fast line.
    static let sampleBytes = 2 * 1024 * 1024
    static let defaultTimeout: TimeInterval = 5.0
    static let defaultMinUsefulBytes = 256 * 1024

    /// A health check reads a smaller sample and does not update the line speed.
    /// It needs 192 KB within 4 seconds and at least 0.75 Mbps, so a server that
    /// only trickles bytes does not pass as healthy.
    static let healthSampleBytes = 256 * 1024
    static let healthMinUsefulBytes = 192 * 1024
    static let healthTimeout: TimeInterval = 4.0
    static let healthMinMbps: Double = 0.75

    static func probe(
        url: URL,
        timeout: TimeInterval = defaultTimeout,
        sampleBytes: Int = sampleBytes,
        minUsefulBytes: Int = defaultMinUsefulBytes
    ) async -> StreamProbeResult {
        let delegate = StreamProbeDelegate(sampleBytes: sampleBytes, minUsefulBytes: minUsefulBytes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout + 1
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 1
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "StreamProbe"
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: queue)

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = "GET"
        request.setValue("bytes=0-\(max(0, sampleBytes - 1))", forHTTPHeaderField: "Range")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        let task = session.dataTask(with: request)

        let timeoutTask = Task {
            try? await Task.sleep(nanoseconds: UInt64((timeout + 0.35) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            delegate.timeout()
        }
        let result = await withCheckedContinuation { continuation in
            delegate.start(task: task, continuation: continuation)
        }
        timeoutTask.cancel()
        session.invalidateAndCancel()
        return result
    }

    /// Check that a direct stream sends video data at a usable rate. The result
    /// does not change the saved line speed.
    static func healthCheck(url: URL) async -> StreamProbeResult {
        let result = await probe(
            url: url,
            timeout: healthTimeout,
            sampleBytes: healthSampleBytes,
            minUsefulBytes: healthMinUsefulBytes
        )
        guard let speed = result.speedMbps else { return result }
        guard speed >= healthMinMbps else {
            return StreamProbeResult(kind: .dead, bytesRead: result.bytesRead, httpStatus: result.httpStatus)
        }
        return result
    }
}

enum AutoPlayEngine {
    static let maxProbeCount = 8
    static let maxFallbacks = 3
    static let probeBudgetSeconds: TimeInterval = 12

    /// Probe direct streams one at a time, so one download does not steal speed
    /// from another. A recent line speed is reused for 30 minutes: then Play
    /// only checks stream health and skips the full speed sample. When no saved
    /// speed is available, the full probe measures the line speed and saves it.
    /// Stop at the first stream that fits the measured or saved speed. Blocked
    /// probes do not stop the scan. If every probe fails or the time budget ends,
    /// start the best playable stream and keep a fallback queue.
    @MainActor
    static func preparePlan(
        ranked: [RankedStream],
        cachedSpeed: SavedLineSpeed? = LineSpeedCache.load(),
        saveSpeed: @escaping (Double) -> Void = { LineSpeedCache.save($0) },
        healthProbe: @escaping (URL) async -> StreamProbeResult = { await StreamProbe.healthCheck(url: $0) },
        fullProbe: @escaping (URL) async -> StreamProbeResult = { await StreamProbe.probe(url: $0) },
        progress: @escaping (String) -> Void
    ) async -> AutoPlayPlan {
        let all = StreamPicker.playableOrder(from: ranked)
        guard !all.isEmpty else {
            return AutoPlayPlan(chosen: nil, fallbacks: [], measuredMbps: nil, usedSavedSpeed: false)
        }
        let candidates = Array(all.prefix(maxProbeCount))
        var probes: [UUID: StreamProbeResult] = [:]
        var speeds: [Double] = []
        let started = Date()
        var index = 0

        while index < candidates.count {
            if index > 0 && Date().timeIntervalSince(started) >= probeBudgetSeconds { break }
            let candidate = candidates[index]
            index += 1
            guard let url = candidate.stream.url else { continue }

            if let cachedSpeed = cachedSpeed {
                progress(index == 1 ? "Checking stream health…" : "Checking backup streams…")
                let health = await healthProbe(url)
                if Task.isCancelled { break }
                if health.speedMbps != nil {
                    // A healthy stream gets the saved line speed as its estimate,
                    // so selection and fallback order use the saved value.
                    probes[candidate.id] = StreamProbeResult(
                        kind: .ok(speedMbps: cachedSpeed.mbps),
                        bytesRead: health.bytesRead,
                        httpStatus: health.httpStatus
                    )
                } else {
                    probes[candidate.id] = health
                }
            } else {
                progress(index == 1 ? "Checking stream health and line speed…" : "Checking backup streams…")
                let result = await fullProbe(url)
                if Task.isCancelled { break }
                probes[candidate.id] = result
                if let speed = result.speedMbps { speeds.append(speed) }
            }

            if StreamPicker.fittingCandidate(in: candidates, probes: probes) != nil { break }
        }

        let freshMeasured = median(speeds)
        if let freshMeasured = freshMeasured {
            saveSpeed(freshMeasured)
        }
        let measured = cachedSpeed?.mbps ?? freshMeasured
        var chosen = StreamPicker.fittingCandidate(in: candidates, probes: probes)
        if chosen == nil {
            chosen = StreamPicker.reachableFallback(in: candidates, probes: probes)
        }
        if chosen == nil {
            chosen = candidates.first
        }
        let fallbacks = StreamPicker.fallbackOrder(from: all, probes: probes, excluding: chosen?.id, limit: maxFallbacks)
        progress("Starting the best stream…")
        return AutoPlayPlan(
            chosen: chosen,
            fallbacks: fallbacks,
            measuredMbps: measured,
            usedSavedSpeed: cachedSpeed != nil
        )
    }

    private static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }
}
