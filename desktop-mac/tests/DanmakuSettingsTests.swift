// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main struct DanmakuSettingsTests {
    @MainActor static func main() {
        let suite = "DanmakuSettingsTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Missing defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = DanmakuSettings(defaults: defaults)
        assert(settings.fontSize == 22 && settings.opacity == 1 && settings.speed == 10 && settings.lanes == 4)
        assert(settings.blockedWords.isEmpty)

        settings.fontSize = 25
        assert(settings.fontSize == 26, "字号只能取 18/22/26 中最接近的一档")
        settings.fontSize = 17
        assert(settings.fontSize == 18)
        settings.opacity = 0.1
        assert(settings.opacity == 0.4, "不透明度下限 40%")
        settings.opacity = 1.5
        assert(settings.opacity == 1)
        settings.speed = 2
        assert(settings.speed == 7, "滚动时长下限 7 秒")
        settings.speed = 20
        assert(settings.speed == 15)
        settings.lanes = 1
        assert(settings.lanes == 2, "行数下限 2")
        settings.lanes = 9
        assert(settings.lanes == 4)

        settings.blockedText = " 剧透 , 广告，剧透\nABC；abc、 "
        assert(settings.blockedWords == ["剧透", "广告", "abc"], "屏蔽词去重、去空白、不区分大小写")
        let many = (0..<60).map { "词\($0)" }.joined(separator: ",")
        settings.blockedText = many
        assert(settings.blockedWords.count == 50, "屏蔽词最多保留 50 个")

        settings.blockedText = "剧透,广告"
        let restored = DanmakuSettings(defaults: defaults)
        assert(restored.fontSize == 18 && restored.speed == 15 && restored.lanes == 4)
        assert(restored.blockedWords == ["剧透", "广告"], "设置需要跨实例恢复")
        assert(restored.config == settings.config, "配置结构用于触发轨道重排")

        restored.reset()
        assert(restored.fontSize == 22 && restored.opacity == 1 && restored.speed == 10 && restored.lanes == 4)
        assert(restored.blockedText.isEmpty && restored.blockedWords.isEmpty)
        print("Danmaku settings clamping, keyword parsing, persistence and reset: PASS")
    }
}