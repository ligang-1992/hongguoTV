// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import CoreGraphics

/// 影响弹幕排版与过滤的配置；变化时需要重排轨道。
struct DanmakuLayout: Equatable {
    var speed: Double
    var lanes: Int
    var blocked: [String]
    var travelMS: Int { max(1000, Int(speed * 1000)) }
}

/// 弹幕显示偏好：字号、不透明度、滚动速度、行数与屏蔽词，全部保存在本机。
@MainActor final class DanmakuSettings: ObservableObject {
    static let fontSizes: [CGFloat] = [18, 22, 26]
    private let defaults: UserDefaults

    @Published var fontSize: CGFloat {
        didSet {
            let clamped = Self.nearestFont(fontSize)
            if clamped != fontSize { fontSize = clamped }
            defaults.set(Double(fontSize), forKey: "danmakuFontSize")
        }
    }
    @Published var opacity: Double {
        didSet {
            let clamped = min(1, max(0.4, opacity))
            if clamped != opacity { opacity = clamped }
            defaults.set(opacity, forKey: "danmakuOpacity")
        }
    }
    @Published var speed: Double {
        didSet {
            let clamped = min(15, max(7, speed))
            if clamped != speed { speed = clamped }
            defaults.set(speed, forKey: "danmakuSpeed")
        }
    }
    @Published var lanes: Int {
        didSet {
            let clamped = min(4, max(2, lanes))
            if clamped != lanes { lanes = clamped }
            defaults.set(lanes, forKey: "danmakuLanes")
        }
    }
    @Published var blockedText: String {
        didSet {
            blockedWords = Self.parse(blockedText)
            defaults.set(blockedText, forKey: "danmakuBlocked")
        }
    }
    @Published private(set) var blockedWords: [String]

    var config: DanmakuLayout {
        DanmakuLayout(speed: speed, lanes: lanes, blocked: blockedWords)
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let savedFont = defaults.object(forKey: "danmakuFontSize") as? Double ?? 22
        fontSize = Self.nearestFont(CGFloat(savedFont))
        opacity = min(1, max(0.4, defaults.object(forKey: "danmakuOpacity") as? Double ?? 1))
        speed = min(15, max(7, defaults.object(forKey: "danmakuSpeed") as? Double ?? 10))
        lanes = min(4, max(2, defaults.integer(forKey: "danmakuLanes") == 0 ? 4 : defaults.integer(forKey: "danmakuLanes")))
        let savedBlocked = defaults.string(forKey: "danmakuBlocked") ?? ""
        blockedText = savedBlocked
        blockedWords = Self.parse(savedBlocked)
    }

    func reset() {
        fontSize = 22; opacity = 1; speed = 10; lanes = 4; blockedText = ""
    }

    static func nearestFont(_ value: CGFloat) -> CGFloat {
        fontSizes.min(by: { abs($0 - value) < abs($1 - value) }) ?? 22
    }

    /// 支持中英文逗号、分号、顿号和换行；去重后最多保留 50 个词。
    static func parse(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",，;；、\n\r")
        var result: [String] = []
        for piece in raw.components(separatedBy: separators) {
            let word = piece.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !word.isEmpty, word.count <= 30, !result.contains(word) else { continue }
            result.append(word)
            if result.count >= 50 { break }
        }
        return result
    }
}