// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main struct DiagnosticsTests {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = Diagnostics(directory: directory, maxBytes: 4096)
        log.info("first")
        log.warn("second\nthird")
        log.flush()
        let tail = log.tail(10)
        assert(tail.count == 2, "Embedded newlines must be flattened into one line")
        assert(tail.last?.contains("WARN") == true)
        assert(tail.last?.contains("second") == true)

        for index in 0..<200 {
            log.info(String(repeating: "x", count: 60) + "\(index)")
        }
        log.flush()
        assert(FileManager.default.fileExists(atPath: log.backupURL.path), "Rotation must keep one backup")
        let size = (try FileManager.default.attributesOfItem(atPath: log.fileURL.path)[.size] as? NSNumber)?.intValue ?? 0
        assert(size <= 4096, "Active log must stay under the byte limit")
        assert(log.summary(lines: 5).contains("日志："))
        log.reset()
        assert(!FileManager.default.fileExists(atPath: log.fileURL.path))
        print("Diagnostics append, flattening, rotation and summary: PASS")
    }
}