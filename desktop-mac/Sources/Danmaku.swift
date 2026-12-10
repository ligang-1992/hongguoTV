// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit
import CoreText

struct TimedComment: Decodable, Identifiable { let id: String; let text: String; let timeMS: Int }
struct TimedCommentPage: Decodable { let seriesID: String; let episodeID: String; let startMS: Int; let nextMS: Int; let items: [TimedComment] }

/// 弹幕视觉参数；预渲染与绘制共用，避免两处数值漂移。
enum DanmakuStyle {
    static let fontSize: CGFloat = 22
    static let lineHeight: CGFloat = 36
    static let top: CGFloat = 62
    static let lanes = 4
    static let travelMS = 10000
    static let outline: CGFloat = 1.25
    /// 单条弹幕最长字符数；超出部分截断，避免生成超宽纹理。
    static let characterLimit = 120
}

@MainActor final class MacDanmaku: ObservableObject {
    @Published var enabled = UserDefaults.standard.object(forKey: "danmakuEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enabled, forKey: "danmakuEnabled"); if !enabled { clear() } }
    }
    @Published private(set) var pages: [Int: TimedCommentPage] = [:]
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    static let travelMS = DanmakuStyle.travelMS
    private var scheduled: [(item: TimedComment, lane: Int)] = []
    /// 与 scheduled 对齐的开始时间，用于每帧二分定位可见区间。
    private var starts: [Int] = []
    private var key = ""
    private var generation = UUID()
    private var task: Task<Void, Never>?
    private var failedAt = Date.distantPast
    let fetch: (String, String, Int, Int) async throws -> TimedCommentPage
    init(fetch: @escaping (String, String, Int, Int) async throws -> TimedCommentPage) { self.fetch = fetch }

    func clear() {
        task?.cancel(); generation = UUID(); pages = [:]; scheduled = []; starts = []
        loading = false; error = nil; key = ""; failedAt = .distantPast
    }
    func retry() { failedAt = .distantPast; error = nil }
    func update(series: String, episode: String, time: Double, duration: Double) {
        let nextKey = series + "/" + episode
        if key != nextKey { clear(); key = nextKey }
        guard enabled, !loading, time.isFinite, duration.isFinite, time >= 0, duration > time, duration <= 86400, Date().timeIntervalSince(failedAt) >= 15 else { return }
        let position = Int(time * 1000), end = Int(duration * 1000)
        let current = position / 30000 * 30000
        var desired = [current]
        if position - current < Self.travelMS && current > 0 { desired.append(current - 30000) }
        if current + 30000 - position < 10000 && current + 30000 < end { desired.append(current + 30000) }
        guard let start = desired.first(where: { pages[$0] == nil }) else { return }
        let id = generation
        loading = true
        task = Task {
            defer { if generation == id { loading = false } }
            do {
                let page = try await fetch(series, episode, start, end)
                guard !Task.isCancelled, generation == id else { return }
                guard page.seriesID == series, page.episodeID == episode, page.startMS == start, page.nextMS > start, page.nextMS <= end,
                      page.items.allSatisfy({ $0.timeMS >= start && $0.timeMS < page.nextMS }) else { throw URLError(.cannotParseResponse) }
                pages[start] = page; error = nil
                while pages.count > 8, let oldest = pages.keys.max(by: { abs($0 - current) < abs($1 - current) }) { pages.removeValue(forKey: oldest) }
                rebuildSchedule()
            } catch { if !Task.isCancelled, generation == id { self.error = "弹幕暂时无法读取"; failedAt = Date() } }
        }
    }
    // Sort and reserve lanes only when data changes, never on the animation frame path.
    private func rebuildSchedule() {
        var available = Array(repeating: -1, count: DanmakuStyle.lanes), seen = Set<String>()
        scheduled = []
        for item in pages.values.flatMap(\.items).sorted(by: { $0.timeMS == $1.timeMS ? $0.id < $1.id : $0.timeMS < $1.timeMS }) {
            guard seen.insert(item.id).inserted, let lane = available.firstIndex(where: { $0 <= item.timeMS }) else { continue }
            available[lane] = item.timeMS + Self.travelMS
            scheduled.append((item, lane))
        }
        starts = scheduled.map { $0.item.timeMS }
    }

    /// 可见弹幕在时间轴上是连续区间：start <= position < start + travel。
    /// 每帧只做两次二分查找，不再遍历全部已加载弹幕。
    func visible(at time: Double) -> ArraySlice<(item: TimedComment, lane: Int)> {
        guard enabled, time.isFinite, time >= 0, time <= 86400 else { return scheduled[0..<0] }
        let window = Self.window(starts: starts, at: Int(time * 1000))
        return scheduled[window]
    }

    static func window(starts: [Int], at position: Int, travel: Int = DanmakuStyle.travelMS) -> Range<Int> {
        guard !starts.isEmpty, travel > 0 else { return 0..<0 }
        return upperBound(starts, position - travel)..<upperBound(starts, position)
    }

    private static func upperBound(_ values: [Int], _ target: Int) -> Int {
        var low = 0, high = values.count
        while low < high {
            let mid = (low + high) / 2
            if values[mid] <= target { low = mid + 1 } else { high = mid }
        }
        return low
    }
}

/// 把每条弹幕预渲染成一张位图：描边只画一次，动画帧里只做位图拷贝。
final class DanmakuTextureCache: @unchecked Sendable {
    struct Texture {
        let image: CGImage
        let size: CGSize
        let scale: CGFloat
    }

    static let shared = DanmakuTextureCache()
    private var storage: [String: Texture] = [:]
    private var order: [String] = []
    private let lock = NSLock()
    private let limit = 200

    func texture(for text: String) -> Texture? {
        let key = Self.displayText(text)
        guard !key.isEmpty else { return nil }
        lock.lock()
        if let hit = storage[key] { lock.unlock(); return hit }
        lock.unlock()
        guard let made = Self.render(key) else { return nil }
        lock.lock()
        if storage[key] == nil {
            storage[key] = made
            order.append(key)
            while order.count > limit, let oldest = order.first {
                order.removeFirst()
                storage.removeValue(forKey: oldest)
            }
        }
        let result = storage[key]
        lock.unlock()
        return result
    }

    private static func displayText(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return flat.count > DanmakuStyle.characterLimit ? String(flat.prefix(DanmakuStyle.characterLimit)) + "…" : flat
    }

    private static func render(_ text: String) -> Texture? {
        let font = NSFont.systemFont(ofSize: DanmakuStyle.fontSize, weight: .bold)
        let white = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
        let black = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.black])
        let line = CTLineCreateWithAttributedString(white)
        let blackLine = CTLineCreateWithAttributedString(black)
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let height = ascent + descent + leading
        guard width > 0, height > 0, width < 6000 else { return nil }

        let scale: CGFloat = 2
        let padding: CGFloat = 3
        let pixelWidth = Int(ceil((width + padding * 2) * scale))
        let pixelHeight = Int(ceil((height + padding * 2) * scale))
        guard pixelWidth > 0, pixelHeight > 0, pixelWidth <= 8192, pixelHeight <= 512,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.setShouldAntialias(true)
        context.setAllowsAntialiasing(true)

        let baseline = padding + descent
        for dx in [-DanmakuStyle.outline, 0, DanmakuStyle.outline] {
            for dy in [-DanmakuStyle.outline, 0, DanmakuStyle.outline] where dx != 0 || dy != 0 {
                context.textPosition = CGPoint(x: padding + dx, y: baseline + dy)
                CTLineDraw(blackLine, context)
            }
        }
        context.textPosition = CGPoint(x: padding, y: baseline)
        CTLineDraw(line, context)

        guard let image = context.makeImage() else { return nil }
        return Texture(image: image,
                       size: CGSize(width: CGFloat(pixelWidth) / scale, height: CGFloat(pixelHeight) / scale),
                       scale: scale)
    }
}

struct DanmakuOverlay: View {
    @ObservedObject var model: Model
    @ObservedObject var danmaku: MacDanmaku
    @State private var anchorMedia = 0.0
    @State private var anchorHost = CACurrentMediaTime()
    @State private var anchorRate = 0.0
    /// 暂停时停止 60 帧时间线，避免静态画面持续重绘。
    @State private var animating = false
    private let textures = DanmakuTextureCache.shared
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !danmaku.enabled || !animating || model.pictureInPicture)) { _ in
            let time = anchorMedia + (CACurrentMediaTime() - anchorHost) * anchorRate
            let rows = danmaku.visible(at: time).compactMap { row -> (lane: Int, texture: DanmakuTextureCache.Texture, startMS: Int)? in
                guard let texture = textures.texture(for: row.item.text) else { return nil }
                return (row.lane, texture, row.item.timeMS)
            }
            Canvas { context, size in
                for row in rows {
                    let fraction = min(1, max(0, (time * 1000 - Double(row.startMS)) / Double(MacDanmaku.travelMS)))
                    let origin = CGPoint(x: size.width - (size.width + row.texture.size.width) * fraction,
                                         y: DanmakuStyle.top + Double(row.lane) * DanmakuStyle.lineHeight)
                    context.draw(Image(decorative: row.texture.image, scale: row.texture.scale), at: origin, anchor: .topLeading)
                }
            }
        }.clipped().allowsHitTesting(false).accessibilityHidden(true)
            .opacity(model.pictureInPicture ? 0 : 1)
            .task(id: model.commentKey) {
                // Network prefetch is independent of animation. It needs only four checks per second.
                while !Task.isCancelled {
                    let position = model.player.currentTime().seconds
                    let host = CACurrentMediaTime(), rate = Double(model.player.rate)
                    if animating != (rate > 0) { animating = rate > 0 }
                    if position.isFinite && (rate != anchorRate || abs(position - (anchorMedia + (host - anchorHost) * anchorRate)) > 0.15) {
                        anchorMedia = position; anchorHost = host; anchorRate = rate
                    }
                    if !model.playbackBusy, let detail = model.detail, let index = model.episode, detail.episodes.indices.contains(index) {
                        danmaku.update(series: detail.series.id, episode: detail.episodes[index], time: position, duration: model.player.currentItem?.duration.seconds ?? 0)
                    }
                    do { try await Task.sleep(nanoseconds: 250_000_000) } catch { break }
                }
            }
    }
}

struct DanmakuControl: View {
    @ObservedObject var danmaku: MacDanmaku
    var body: some View {
        HStack(spacing: 8) {
            Toggle("弹幕", isOn: $danmaku.enabled).toggleStyle(.switch).controlSize(.small)
            if danmaku.enabled, let error = danmaku.error { Button("重试") { danmaku.retry() }.help(error) }
        }.help("按视频时间同步的真实弹幕；暂停、拖动和倍速同步")
    }
}