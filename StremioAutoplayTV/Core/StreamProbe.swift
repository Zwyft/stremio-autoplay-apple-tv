import Foundation

struct AutoPlayPlan {
    let chosen: RankedStream?
    let fallbacks: [RankedStream]
    let measuredMbps: Double?
    let probedCount: Int
}

/// Result of checking one direct stream with a short range request.
final class StreamProbeDelegate: NSObject, URLSessionDataDelegate {
    private let sampleBytes: Int
    private let lock = NSLock()
    private var continuation: CheckedContinuation<StreamProbeResult, Never>?
    private var task: URLSessionDataTask?
    private var startTime = Date()
    private var firstByteTime: Date?
    private var bytesRead = 0
    private var statusCode: Int?
    private var contentType = ""
    private var finished = false

    init(sampleBytes: Int) {
        self.sampleBytes = sampleBytes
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
        lock.lock()
        let count = bytesRead
        let status = statusCode
        let first = firstByteTime
        let start = startTime
        let type = contentType
        lock.unlock()
        if count >= 64_000 {
            let speed = speedMbps(bytes: count, start: start, first: first)
            if speed > 0 {
                finish(StreamProbeResult(kind: .ok(speedMbps: speed), bytesRead: count, httpStatus: status))
                return
            }
        }
        if type.contains("mpegurl") && count > 0 {
            finish(StreamProbeResult(kind: .unsupported, bytesRead: count, httpStatus: status))
            return
        }
        finish(StreamProbeResult(kind: .dead, bytesRead: count, httpStatus: status))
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
        let elapsed = max(Date().timeIntervalSince(begin), 0.05)
        return Double(bytes) * 8.0 / elapsed / 1_000_000.0
    }

    private func finishFromSample() {
        lock.lock()
        let count = bytesRead
        let status = statusCode
        let first = firstByteTime
        let start = startTime
        lock.unlock()
        let speed = speedMbps(bytes: count, start: start, first: first)
        if speed > 0 {
            finish(StreamProbeResult(kind: .ok(speedMbps: speed), bytesRead: count, httpStatus: status))
        } else {
            finish(StreamProbeResult(kind: .dead, bytesRead: count, httpStatus: status))
        }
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
            finishFromSample()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let count = bytesRead
        let status = statusCode
        let first = firstByteTime
        let start = startTime
        let type = contentType
        lock.unlock()
        if error == nil {
            if count > 0 {
                if type.contains("mpegurl") {
                    finish(StreamProbeResult(kind: .unsupported, bytesRead: count, httpStatus: status))
                } else {
                    let speed = speedMbps(bytes: count, start: start, first: first)
                    if speed > 0 {
                        finish(StreamProbeResult(kind: .ok(speedMbps: speed), bytesRead: count, httpStatus: status))
                    } else {
                        finish(StreamProbeResult(kind: .dead, bytesRead: count, httpStatus: status))
                    }
                }
            } else {
                finish(StreamProbeResult(kind: .dead, bytesRead: 0, httpStatus: status))
            }
        } else {
            finish(StreamProbeResult(kind: .dead, bytesRead: count, httpStatus: status))
        }
    }
}

enum StreamProbe {
    static let sampleBytes = 512 * 1024
    static let defaultTimeout: TimeInterval = 5.0

    /// Ask for up to 512 KB of the video and time how fast it arrives. The request
    /// stops as soon as the sample is read, so autoplay does not download the file.
    static func probe(url: URL, timeout: TimeInterval = defaultTimeout, sampleBytes: Int = sampleBytes) async -> StreamProbeResult {
        let delegate = StreamProbeDelegate(sampleBytes: sampleBytes)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout + 1
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 4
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
}

enum AutoPlayEngine {
    static let maxProbeCount = 8
    static let batchSize = 4
    static let maxFallbacks = 3

    /// Probe the best direct streams, pick the best one whose bitrate fits the
    /// measured speed, and build a short fallback queue for playback errors.
    @MainActor
    static func preparePlan(ranked: [RankedStream], progress: @escaping (String) -> Void) async -> AutoPlayPlan {
        let all = StreamPicker.playableOrder(from: ranked)
        guard !all.isEmpty else {
            return AutoPlayPlan(chosen: nil, fallbacks: [], measuredMbps: nil, probedCount: 0)
        }
        let probeCandidates = Array(all.prefix(maxProbeCount))
        var probes: [UUID: StreamProbeResult] = [:]
        var speeds: [Double] = []
        var index = 0

        while index < probeCandidates.count {
            let batch = Array(probeCandidates[index..<min(index + batchSize, probeCandidates.count)])
            progress(index == 0 ? "Checking stream health and line speed…" : "Checking backup streams…")
            let results = await withTaskGroup(of: (UUID, StreamProbeResult).self) { group in
                for candidate in batch {
                    guard let url = candidate.stream.url else { continue }
                    let id = candidate.id
                    group.addTask {
                        let result = await StreamProbe.probe(url: url)
                        return (id, result)
                    }
                }
                var collected: [(UUID, StreamProbeResult)] = []
                for await item in group { collected.append(item) }
                return collected
            }
            for (id, result) in results {
                probes[id] = result
                if let speed = result.speedMbps { speeds.append(speed) }
            }
            index += batch.count

            if StreamPicker.fittingCandidate(in: probeCandidates, probes: probes) != nil {
                break
            }
            let batchResults = batch.compactMap { probes[$0.id] }
            let measuredInBatch = batchResults.contains { $0.speedMbps != nil }
            let unsupportedInBatch = batchResults.contains { $0.kind == .unsupported }
            if unsupportedInBatch && !measuredInBatch {
                break
            }
        }

        let measured = speeds.isEmpty ? nil : speeds.max()
        var chosen = StreamPicker.fittingCandidate(in: probeCandidates, probes: probes)
        if chosen == nil {
            chosen = StreamPicker.reachableFallback(in: probeCandidates, probes: probes)
        }
        let fallbacks = StreamPicker.fallbackOrder(from: all, probes: probes, excluding: chosen?.id, limit: maxFallbacks)
        progress("Starting the best stream…")
        return AutoPlayPlan(chosen: chosen, fallbacks: fallbacks, measuredMbps: measured, probedCount: probes.count)
    }
}
