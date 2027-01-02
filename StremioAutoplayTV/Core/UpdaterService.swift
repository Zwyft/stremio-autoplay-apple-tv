import Foundation
import CryptoKit
import Darwin

struct AppUpdate: Equatable {
    let version: String
    let debURL: URL
    let sha256: String
    let size: Int

    var releasePageURL: URL? {
        URL(string: "https://github.com/Zwyft/stremio-autoplay-apple-tv/releases/tag/v\(version)")
    }
}

enum UpdateError: LocalizedError, Equatable {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

/// Shared by the app (check and status UI) and the root background helper
/// (download, verify and install with dpkg).
enum UpdaterService {
    static let packageID = "app.stremioorigin.appletv"
    static let daemonLabel = "app.stremioorigin.appletv.updater"
    static let repoBaseURL = URL(string: "https://zwyft.github.io/stremio-autoplay-apple-tv/")!
    static let packagesURL = URL(string: "https://zwyft.github.io/stremio-autoplay-apple-tv/Packages")!
    static let installedPlistPath = "/Applications/StremioAutoplay.app/Info.plist"
    static let helperPath = "/usr/libexec/stremio-autoplay-updater"
    static let daemonPlistPath = "/Library/LaunchDaemons/app.stremioorigin.appletv.updater.plist"
    static let lockPath = "/tmp/stremio-autoplay-updater.lock"
    static let workDirectory = "/tmp/stremio-autoplay-updater"
    static let userAgent = "StremioAutoplayTV-Updater"

    struct PackageEntry: Equatable {
        let version: String
        let filename: String
        let sha256: String
        let size: Int
    }

    static func parsePackages(_ text: String, package: String = packageID) -> PackageEntry? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        for block in blocks {
            var fields: [String: String] = [:]
            for line in block.split(separator: "\n", omittingEmptySubsequences: true) {
                let raw = String(line)
                guard let colon = raw.firstIndex(of: ":") else { continue }
                let key = raw[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = raw[raw.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if fields[key] == nil { fields[key] = value }
            }
            guard fields["package"] == package else { continue }
            guard let version = fields["version"],
                  let filename = fields["filename"],
                  let sha256 = fields["sha256"],
                  let sizeText = fields["size"],
                  let size = Int(sizeText) else { continue }
            return PackageEntry(version: version, filename: filename, sha256: sha256.lowercased(), size: size)
        }
        return nil
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> Int {
        let left = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let right = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(left.count, right.count)
        for index in 0..<count {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        compareVersions(candidate, current) > 0
    }

    static func latestUpdate(packagesText: String, baseURL: URL = repoBaseURL, currentVersion: String) -> AppUpdate? {
        guard let entry = parsePackages(packagesText), isNewer(entry.version, than: currentVersion) else { return nil }
        guard let debURL = URL(string: entry.filename, relativeTo: baseURL)?.absoluteURL else { return nil }
        return AppUpdate(version: entry.version, debURL: debURL, sha256: entry.sha256, size: entry.size)
    }

    static func fetchLatestUpdate(currentVersion: String, session: URLSession = .shared) async throws -> AppUpdate? {
        var request = URLRequest(url: packagesURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw UpdateError.message("The Sileo source did not answer.")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw UpdateError.message("The Sileo source sent an answer the updater could not read.")
        }
        return latestUpdate(packagesText: text, currentVersion: currentVersion)
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func verifyDownload(at url: URL, update: AppUpdate) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        let fileSize = (attributes[.size] as? NSNumber)?.intValue ?? 0
        if update.size > 0 && fileSize != update.size {
            throw UpdateError.message("The update size does not match the Sileo source.")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest.lowercased() == update.sha256.lowercased() else {
            throw UpdateError.message("The update checksum does not match. The download was not installed.")
        }
    }

    static func downloadVerified(update: AppUpdate, to destination: URL, session: URLSession = .shared) async throws {
        var request = URLRequest(url: update.debURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 180)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (tempURL, response) = try await session.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw UpdateError.message("The update download failed.")
        }
        let manager = FileManager.default
        if manager.fileExists(atPath: destination.path) { try? manager.removeItem(at: destination) }
        try manager.moveItem(at: tempURL, to: destination)
        do {
            try verifyDownload(at: destination, update: update)
        } catch {
            try? manager.removeItem(at: destination)
            throw error
        }
    }

    static func installedVersion(at plistPath: String = installedPlistPath) -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: plistPath)),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let plist = object as? [String: Any],
              let version = plist["CFBundleShortVersionString"] as? String else { return nil }
        return version
    }

    /// The .deb installs the root helper and the LaunchDaemon. A side-loaded
    /// .tipa build has neither, even if it runs from /Applications.
    static var isBackgroundUpdaterInstalled: Bool {
        let manager = FileManager.default
        let path = Bundle.main.bundlePath
        let inApplications = path.hasPrefix("/Applications/") || path.hasPrefix("/var/jb/Applications/")
        let hasHelper = manager.isExecutableFile(atPath: helperPath) || manager.isExecutableFile(atPath: "/var/jb" + helperPath)
        let hasPlist = manager.fileExists(atPath: daemonPlistPath) || manager.fileExists(atPath: "/var/jb" + daemonPlistPath)
        return inApplications && hasHelper && hasPlist
    }

    static func install(debPath: URL) throws {
        let candidates = ["/usr/bin/dpkg", "/bin/dpkg", "/var/jb/usr/bin/dpkg", "/usr/local/bin/dpkg"]
        let executable = candidates.first { FileManager.default.isExecutableFile(atPath: $0) } ?? "dpkg"
        let status = spawnAndWait(executable, ["-i", debPath.path])
        guard status == 0 else {
            throw UpdateError.message("dpkg could not install the update (status \(status)).")
        }
        if let uicache = ["/usr/bin/uicache", "/bin/uicache", "/var/jb/usr/bin/uicache", "/usr/local/bin/uicache"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            _ = spawnAndWait(uicache, ["-a"])
        }
    }

    /// Start a detached command without waiting for it. Used after a verified
    /// update to reload the LaunchDaemon with the new plist and helper binary.
    private static func spawnDetached(_ executable: String, _ arguments: [String]) {
        let args = [executable] + arguments
        let cArgs = args.map { strdup($0) }
        var argv = cArgs + [nil]
        let environment = [
            "PATH=/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin",
            "HOME=/var/root",
            "LC_ALL=C"
        ]
        let cEnvironment = environment.map { strdup($0) }
        var envp = cEnvironment + [nil]
        defer {
            for pointer in cArgs { if let pointer = pointer { free(pointer) } }
            for pointer in cEnvironment { if let pointer = pointer { free(pointer) } }
        }
        var pid: pid_t = 0
        var attributes: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attributes)
        // Start a new session so bootout of the LaunchDaemon does not stop the
        // shell before it runs bootstrap with the new plist.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))
        let spawnResult: Int32 = executable.withCString { cExecutable in
            argv.withUnsafeMutableBufferPointer { argvBuffer in
                envp.withUnsafeMutableBufferPointer { envBuffer in
                    posix_spawn(&pid, cExecutable, nil, &attributes, argvBuffer.baseAddress, envBuffer.baseAddress)
                }
            }
        }
        posix_spawnattr_destroy(&attributes)
        if spawnResult != 0 {
            log("Could not start the background reload command (status \(spawnResult)).")
        }
    }

    /// Reload the LaunchDaemon after this helper has verified the new version.
    /// The postinst skips reload while the job is loaded, so dpkg is not stopped
    /// by bootout in the middle of a self-update. The detached shell waits one
    /// second, then bootout and bootstrap load the new plist and helper.
    private static func scheduleDaemonReloadIfNeeded() {
        guard geteuid() == 0 else { return }
        guard CommandLine.arguments.first == helperPath else { return }
        let command = "sleep 1; launchctl bootout system \(daemonPlistPath) >/dev/null 2>&1 || true; launchctl bootstrap system \(daemonPlistPath) >/dev/null 2>&1 || launchctl load -w \(daemonPlistPath) >/dev/null 2>&1 || true"
        spawnDetached("/bin/sh", ["-c", command])
    }

    private static func spawnAndWait(_ executable: String, _ arguments: [String]) -> Int32 {
        let args = [executable] + arguments
        let cArgs = args.map { strdup($0) }
        var argv = cArgs + [nil]
        let environment = [
            "PATH=/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin",
            "DEBIAN_FRONTEND=noninteractive",
            "HOME=/var/root",
            "LC_ALL=C"
        ]
        let cEnvironment = environment.map { strdup($0) }
        var envp = cEnvironment + [nil]
        defer {
            for pointer in cArgs { if let pointer = pointer { free(pointer) } }
            for pointer in cEnvironment { if let pointer = pointer { free(pointer) } }
        }
        var pid: pid_t = 0
        let spawnResult: Int32 = executable.withCString { cExecutable in
            argv.withUnsafeMutableBufferPointer { argvBuffer in
                envp.withUnsafeMutableBufferPointer { envBuffer in
                    posix_spawnp(&pid, cExecutable, nil, nil, argvBuffer.baseAddress, envBuffer.baseAddress)
                }
            }
        }
        guard spawnResult == 0 else { return -1 }
        var rawStatus: Int32 = 0
        while waitpid(pid, &rawStatus, 0) == -1 {
            if errno != EINTR { return -1 }
        }
        let sig = rawStatus & 0x7f
        if sig != 0 { return 128 + sig }
        return (rawStatus >> 8) & 0xff
    }

    static func log(_ message: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(stamp)] \(message)\n"
        if let data = line.data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
    }

    static func runBackground(auto: Bool, session: URLSession = .shared) async -> Int32 {
        let lockFD = open(lockPath, O_CREAT | O_RDWR, 0o644)
        if lockFD >= 0 && flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
            log("Another update check is already running.")
            close(lockFD)
            return 0
        }
        defer {
            if lockFD >= 0 {
                flock(lockFD, LOCK_UN)
                close(lockFD)
            }
        }

        let current = installedVersion() ?? "0"
        log("Current installed version: \(current)")
        do {
            guard let update = try await fetchLatestUpdate(currentVersion: current, session: session) else {
                log("Already up to date.")
                return 0
            }
            log("Update \(update.version) is available.")
            guard auto else { return 0 }
            guard geteuid() == 0 else {
                log("The updater is not running as root. The update was not installed.")
                return 2
            }
            let manager = FileManager.default
            try manager.createDirectory(atPath: workDirectory, withIntermediateDirectories: true)
            let debURL = URL(fileURLWithPath: workDirectory).appendingPathComponent("stremio-autoplay-tvos-\(update.version).deb")
            try await downloadVerified(update: update, to: debURL, session: session)
            log("Downloaded and verified \(debURL.lastPathComponent) (\(update.size) bytes).")
            try install(debPath: debURL)
            try? manager.removeItem(at: debURL)
            let after = installedVersion() ?? "unknown"
            guard after == update.version else {
                log("Installed version is \(after), expected \(update.version).")
                return 1
            }
            log("Installed version \(update.version). Close and reopen the app to use it.")
            scheduleDaemonReloadIfNeeded()
            return 0
        } catch {
            log("Update failed: \(error.localizedDescription)")
            return 1
        }
    }
}
