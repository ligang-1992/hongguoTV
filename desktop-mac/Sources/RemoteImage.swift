// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import AppKit
import SwiftUI
import CryptoKit
import ImageIO

/// 图片解码工具：按显示尺寸降采样，避免把整张原图解码进内存。
enum ImageDecoder {
    static func diskKey(for url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func downsample(data: Data, maxPixel: Int) -> NSImage? {
        guard maxPixel > 0,
              let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

/// 封面与头像加载：内存缓存 + 磁盘缓存 + 并发去重，同一张图只下载一次。
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()

    private let memory = NSCache<NSString, NSImage>()
    private let session: URLSession
    private let directory: URL?
    private let maxDiskBytes: Int
    private let io = DispatchQueue(label: "com.hongguotv.mac.image-io", qos: .utility)
    private let stateQueue = DispatchQueue(label: "com.hongguotv.mac.image-state")
    private var inflight: [String: (id: UUID, task: Task<Box, Never>)] = [:]
    private var writesSinceTrim = 0
    /// NSImage 到 macOS 14 才标注 Sendable；这里用一个显式装箱避免部署到 13 时的并发告警。
    private struct Box: @unchecked Sendable { let image: NSImage? }

    init(directory: URL? = nil, session: URLSession = .shared, maxDiskBytes: Int = 256 * 1024 * 1024, memoryLimit: Int = 160) {
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HongguoTVMac/images", isDirectory: true)
        self.session = session
        self.maxDiskBytes = max(0, maxDiskBytes)
        memory.countLimit = max(16, memoryLimit)
        memory.totalCostLimit = 128 * 1024 * 1024
        try? FileManager.default.createDirectory(at: self.directory!, withIntermediateDirectories: true)
    }

    func image(for url: URL, maxPixel: Int) async -> NSImage? {
        let key = "\(url.absoluteString)#\(max(maxPixel, 32))"
        if let cached = memory.object(forKey: key as NSString) { return cached }
        if let existing = withState({ inflight[key] }) { return await existing.task.value.image }
        let id = UUID()
        let task = Task<Box, Never> { [weak self] in
            guard let self else { return Box(image: nil) }
            let data = await self.loadData(for: url)
            guard let data else { return Box(image: nil) }
            let decoded = await Task.detached(priority: .utility) {
                Box(image: ImageDecoder.downsample(data: data, maxPixel: maxPixel))
            }.value
            if let image = decoded.image { self.memory.setObject(image, forKey: key as NSString, cost: Self.cost(image)) }
            return decoded
        }
        withState { inflight[key] = (id, task) }
        let image = await task.value.image
        withState { if inflight[key]?.id == id { inflight[key] = nil } }
        return image
    }

    private func withState<T>(_ body: () -> T) -> T { stateQueue.sync(execute: body) }

    /// 触发一次同步清理，测试和磁盘受限时使用。
    func trimDiskNow() {
        io.sync { trimDisk() }
    }

    var diskDirectory: URL? { directory }

    private func loadData(for url: URL) async -> Data? {
        guard let file = diskFile(for: url) else { return nil }
        if let data = try? Data(contentsOf: file, options: .mappedIfSafe), !data.isEmpty {
            return data
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.cachePolicy = .returnCacheDataElseLoad
        do {
            let (data, response) = try await session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty, data.count <= 12 * 1024 * 1024 else { return nil }
            store(data, at: file)
            return data
        } catch {
            return nil
        }
    }

    private func diskFile(for url: URL) -> URL? {
        guard let directory else { return nil }
        let hash = ImageDecoder.diskKey(for: url)
        return directory.appendingPathComponent(String(hash.prefix(2)), isDirectory: true)
            .appendingPathComponent(hash)
    }

    private func store(_ data: Data, at file: URL) {
        io.async { [self] in
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
            writesSinceTrim += 1
            if writesSinceTrim >= 64 {
                writesSinceTrim = 0
                trimDisk()
            }
        }
    }

    private func trimDisk() {
        guard let directory, maxDiskBytes > 0 else { return }
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return }
        var entries: [(url: URL, size: Int, date: Date)] = []
        for file in files {
            if let values = try? file.resourceValues(forKeys: Set(keys)), values.isRegularFile == true {
                entries.append((file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast))
                continue
            }
            guard let children = try? FileManager.default.contentsOfDirectory(at: file, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { continue }
            for child in children {
                guard let values = try? child.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
                entries.append((child, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast))
            }
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > maxDiskBytes else { return }
        let target = maxDiskBytes / 4 * 3
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            guard total > target else { break }
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    private static func cost(_ image: NSImage) -> Int {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return 1 }
        return max(1, cgImage.bytesPerRow * cgImage.height)
    }
}

/// 带占位与失败回退的远程图片视图；同一 URL 复用一个缓存条目。
struct RemoteImage: View {
    let url: URL?
    var maxPixel: Int = 480
    var placeholder: String = "film"
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(Color.gray.opacity(0.18))
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: placeholder)
                    .resizable().scaledToFit().padding(12)
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: url) {
            image = nil
            guard let url else { return }
            image = await ImageCache.shared.image(for: url, maxPixel: maxPixel)
        }
    }
}