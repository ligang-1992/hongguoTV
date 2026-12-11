// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 本机诊断日志：固定容量轮转，写入后台串行队列，避免阻塞界面。
/// 只记录定位问题所需的最小信息，不记录账号凭据、扫码内容或请求正文。
final class Diagnostics: @unchecked Sendable {
    static let shared = Diagnostics()

    enum Level: String {
        case info = "INFO"
        case warn = "WARN"
        case error = "ERROR"
    }

    let directory: URL
    let maxBytes: Int
    private let queue = DispatchQueue(label: "com.hongguotv.mac.diagnostics", qos: .utility)
    private let stamp: ISO8601DateFormatter

    init(directory: URL? = nil, maxBytes: Int = 512 * 1024) {
        let fallback = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HongguoTVMac/logs", isDirectory: true)
        self.directory = (directory ?? fallback).standardizedFileURL
        self.maxBytes = max(4096, maxBytes)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        stamp = formatter
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    var fileURL: URL { directory.appendingPathComponent("app.log") }
    var backupURL: URL { directory.appendingPathComponent("app.log.1") }

    func info(_ message: String) { write(message, level: .info) }
    func warn(_ message: String) { write(message, level: .warn) }
    func error(_ message: String) { write(message, level: .error) }

    func write(_ message: String, level: Level = .info) {
        let clean = message.replacingOccurrences(of: "\n", with: " ⏎ ").prefix(2000)
        let line = "\(stamp.string(from: Date())) [\(level.rawValue)] \(clean)\n"
        guard let data = line.data(using: .utf8) else { return }
        queue.async { [self] in append(data) }
    }

    /// 等待已排队的日志落盘；测试与退出前使用。
    func flush() { queue.sync {} }

    func tail(_ lines: Int) -> [String] {
        guard lines > 0 else { return [] }
        var result: [String] = []
        queue.sync {
            guard let data = try? Data(contentsOf: fileURL),
                  let text = String(data: data, encoding: .utf8) else { return }
            result = text.split(separator: "\n", omittingEmptySubsequences: true).suffix(lines).map(String.init)
        }
        return result
    }

    func reset() {
        queue.sync {
            try? FileManager.default.removeItem(at: fileURL)
            try? FileManager.default.removeItem(at: backupURL)
        }
    }

    /// 复制给开发者的诊断摘要：版本、系统架构与最近日志，不含账号信息。
    func summary(lines: Int = 200) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        let system = ProcessInfo.processInfo.operatingSystemVersion
        var output = [
            "果映TV \(version) (build \(build)) · macOS \(system.majorVersion).\(system.minorVersion).\(system.patchVersion) · \(architecture)",
            "日志：\(fileURL.path)",
            ""
        ]
        output.append(contentsOf: tail(lines))
        return output.joined(separator: "\n")
    }

    private var architecture: String {
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return machine.isEmpty ? "unknown" : machine
    }

    private func append(_ data: Data) {
        let manager = FileManager.default
        let path = fileURL.path
        let size = (try? manager.attributesOfItem(atPath: path)[.size] as? NSNumber)?.intValue ?? 0
        if size + data.count > maxBytes {
            try? manager.removeItem(at: backupURL)
            if manager.fileExists(atPath: path) { try? manager.moveItem(at: fileURL, to: backupURL) }
        }
        if !manager.fileExists(atPath: path) { manager.createFile(atPath: path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: fileURL) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}