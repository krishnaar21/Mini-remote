import Foundation
import OSLog
import UIKit

/**
 * Settings › Troubleshooting log: while it's on, what the app does (connects, keys sent, errors,
 * messages shown) is written to a text file on the iPhone. Stop hands the file to the share
 * sheet; nothing leaves the phone otherwise. The iOS twin of Android's Trace.kt.
 *
 * Never written: text typed to the TV (only its length), pairing tokens, certificate pins or
 * MAC addresses. Lines are written on a background queue, and the file stops growing at
 * 2 MB so a forgotten recording can't fill the phone.
 */
final class Trace: ObservableObject {
    static let shared = Trace()
    private static let maxBytes = 2 * 1024 * 1024
    private let q = DispatchQueue(label: "trace")
    private let dir: URL
    private var file: URL { dir.appendingPathComponent("current.txt") }
    private var full = false
    private let stamp: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm:ss.SSS"; return f }()

    /** Read on the main thread (the Settings row and the pill follow them). */
    @Published private(set) var recording = false
    @Published private(set) var since = Date()
    @Published private(set) var size = 0
    /** Hides pairing keys: iOS puts the full address in network errors, and Samsung's has the token in it. */
    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "(token|client-key)(=|%3D|\"\\s*:\\s*\")[^&\\s\"',}>)]+", with: "$1$2[hidden]", options: [.regularExpression, .caseInsensitive])
    }
    /** Read off the main thread by log(). */
    private var on = false

    private init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("logs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let d = UserDefaults.standard
        if d.bool(forKey: "trace.on"), FileManager.default.fileExists(atPath: file.path) {
            on = true; recording = true
            since = Date(timeIntervalSince1970: d.double(forKey: "trace.since"))
            size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
            full = size >= Self.maxBytes
            log("app", "Started again (recording continues) · \(Self.appLine())")
        }
        // An Objective-C exception is the one crash an app can still write down.
        NSSetUncaughtExceptionHandler { e in
            Trace.shared.writeNow("CRASH \(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.prefix(40).joined(separator: "\n"))
        }
    }

    func start(header: String) {
        q.sync {
            FileManager.default.createFile(atPath: file.path, contents: Data())
            full = false
        }
        since = Date(); size = 0; recording = true; on = true
        UserDefaults.standard.set(true, forKey: "trace.on")
        UserDefaults.standard.set(since.timeIntervalSince1970, forKey: "trace.since")
        log("app", "Recording started · \(Self.appLine())\n\(header)")
    }

    /** Stops recording (main thread); returns when it began, for [export]. */
    func stop() -> Date {
        if on { log("app", "Recording stopped") }
        on = false; recording = false
        UserDefaults.standard.set(false, forKey: "trace.on")
        return since
    }

    /** Writes the file to share: this recording plus the app's own system log. Off the main thread. */
    func export(started: Date) -> URL? {
        return q.sync { () -> URL? in
            guard var text = try? String(contentsOf: file, encoding: .utf8), !text.isEmpty else { return nil }
            if let sys = Self.systemLog(since: started) { text += "\n\n===== System log (this app only) =====\n" + Self.clean(sys) }
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyyMMdd-HHmm"
            let share = dir.appendingPathComponent("share", isDirectory: true)
            try? FileManager.default.removeItem(at: share)
            try? FileManager.default.createDirectory(at: share, withIntermediateDirectories: true)
            let out = share.appendingPathComponent("MiniRemote-log-\(f.string(from: started)).txt")
            return (try? text.write(to: out, atomically: true, encoding: .utf8)) != nil ? out : nil
        }
    }

    /** Throws the recording away. */
    func discard() {
        on = false; recording = false; size = 0
        UserDefaults.standard.set(false, forKey: "trace.on")
        q.async { [dir, file] in try? FileManager.default.removeItem(at: file); try? FileManager.default.removeItem(at: dir.appendingPathComponent("share")) }
    }

    /** One line: "12:03:04.512 [tag] text". Does nothing when not recording. */
    func log(_ tag: String, _ text: String) {
        guard on else { return }
        let line = "\(stamp.string(from: Date())) [\(tag)] \(text)"
        q.async { self.writeNow(line) }
    }

    /** An error with its type and description. */
    func error(_ tag: String, _ what: String, _ e: Error) {
        guard on else { return }
        let ns = e as NSError
        log(tag, "\(what): \(String(describing: type(of: e))) \(Self.clean(String(describing: e)).prefix(300)) (\(ns.domain) \(ns.code))")
    }

    private func writeNow(_ line: String) {
        guard !full, let h = try? FileHandle(forWritingTo: file) else { return }
        defer { try? h.close() }
        let end = (try? h.seekToEnd()) ?? 0
        let data = Data((line + "\n").utf8)
        if Int(end) + data.count > Self.maxBytes {
            full = true
            try? h.write(contentsOf: Data("… log is full (2 MB): stop and share it, then start again if you need more.\n".utf8))
        } else { try? h.write(contentsOf: data) }
        let n = Int((try? h.offset()) ?? 0)
        DispatchQueue.main.async { self.size = n }
    }

    static func appLine() -> String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        var u = utsname(); uname(&u)
        let model = withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return "Mini Remote \(v) · iOS \(UIDevice.current.systemVersion) · \(model)"
    }

    /** This app's own lines from the system log since the recording began. */
    private static func systemLog(since: Date) -> String? {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier),
              let entries = try? store.getEntries(at: store.position(date: since)) else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "HH:mm:ss.SSS"
        let lines = entries.compactMap { $0 as? OSLogEntryLog }.suffix(1500).map { "\(f.string(from: $0.date)) \($0.subsystem) \($0.composedMessage)" }
        let text = lines.joined(separator: "\n")
        return text.isEmpty ? nil : String(text.suffix(400_000))
    }
}
