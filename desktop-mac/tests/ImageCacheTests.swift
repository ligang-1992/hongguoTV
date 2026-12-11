// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import AppKit

@main struct ImageCacheTests {
    static func main() throws {
        let source = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        source.setFillColor(NSColor.red.cgColor)
        source.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        let png = NSBitmapImageRep(cgImage: source.makeImage()!).representation(using: .png, properties: [:])!

        guard let downsampled = ImageDecoder.downsample(data: png, maxPixel: 64),
              let cgImage = downsampled.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            fatalError("Downsampling a valid PNG must succeed")
        }
        assert(max(cgImage.width, cgImage.height) <= 64, "Downsampled image must respect maxPixel")
        assert(abs(Double(cgImage.width) / Double(cgImage.height) - 2) < 0.1, "Aspect ratio must be preserved")
        assert(ImageDecoder.downsample(data: Data("not-an-image".utf8), maxPixel: 64) == nil)

        let first = ImageDecoder.diskKey(for: URL(string: "https://example.com/a.jpg?v=1")!)
        let same = ImageDecoder.diskKey(for: URL(string: "https://example.com/a.jpg?v=1")!)
        let other = ImageDecoder.diskKey(for: URL(string: "https://example.com/a.jpg?v=2")!)
        assert(first == same && first != other && first.count == 64)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ImageCache(directory: directory, maxDiskBytes: 1024)
        let sub = directory.appendingPathComponent("ab")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        for index in 0..<5 {
            try Data(repeating: 0, count: 400).write(to: sub.appendingPathComponent("\(index)"))
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(index))],
                                                  ofItemAtPath: sub.appendingPathComponent("\(index)").path)
        }
        cache.trimDiskNow()
        let remaining = try FileManager.default.contentsOfDirectory(at: sub, includingPropertiesForKeys: nil).count
        assert(remaining <= 2, "Disk cache must trim oldest files down to the target size")
        print("Image downsampling, cache keys and disk trimming: PASS")
    }
}