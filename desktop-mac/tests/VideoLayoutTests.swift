// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit

@main struct VideoLayoutTests {
    @MainActor static func main() async throws {
        // 尺寸未知或无效时回退 16:9，避免准备阶段布局跳动
        assert(VideoLayout.aspectRatio(width: 0, height: 0) == 16.0 / 9.0, "未知尺寸必须回退 16:9")
        assert(VideoLayout.aspectRatio(width: 0, height: 1280) == 16.0 / 9.0, "无效宽度必须回退 16:9")
        assert(!VideoLayout.isPortrait(width: 0, height: 1280), "无效尺寸不算竖版")
        print("未知尺寸回退 16:9: PASS")

        // 横版按视频真实宽高比，宽银幕和 4:3 都能贴合容器
        assert(!VideoLayout.isPortrait(width: 1920, height: 1080), "1920x1080 应判为横版")
        assert(VideoLayout.aspectRatio(width: 1920, height: 1080) == 16.0 / 9.0, "1920x1080 为 16:9")
        assert(!VideoLayout.isPortrait(width: 1280, height: 720), "1280x720 应判为横版")
        assert(VideoLayout.aspectRatio(width: 1280, height: 720) == 16.0 / 9.0, "1280x720 为 16:9")
        assert(abs(VideoLayout.aspectRatio(width: 1920, height: 800) - 2.4) < 0.0001, "宽银幕按真实比例")
        assert(abs(VideoLayout.aspectRatio(width: 1440, height: 1080) - 4.0 / 3.0) < 0.0001, "4:3 按真实比例")
        print("横版按真实宽高比: PASS")

        // 竖版按真实宽高比（常见 9:16），保证竖屏容器显示
        assert(VideoLayout.isPortrait(width: 720, height: 1280), "720x1280 应判为竖版")
        assert(abs(VideoLayout.aspectRatio(width: 720, height: 1280) - 720.0 / 1280.0) < 0.0001, "竖版按真实宽高比")
        assert(VideoLayout.isPortrait(width: 1080, height: 1920), "1080x1920 应判为竖版")
        assert(abs(VideoLayout.aspectRatio(width: 1080, height: 1920) - 1080.0 / 1920.0) < 0.0001, "竖版按真实宽高比")
        print("竖版按真实宽高比: PASS")

        // 正方形按真实比例
        assert(!VideoLayout.isPortrait(width: 1080, height: 1080), "正方形不算竖版")
        assert(VideoLayout.aspectRatio(width: 1080, height: 1080) == 1, "正方形按 1:1")
        print("正方形按真实比例: PASS")

        // 竖屏高度按窗口可用高度自适应，并夹在 480~720 之间；无效值回退 560
        assert(VideoLayout.portraitMaxHeight(availableHeight: 0) == 560, "无效可用高度回退 560")
        assert(VideoLayout.portraitMaxHeight(availableHeight: 600) == 480, "小窗口保底 480")
        assert(VideoLayout.portraitMaxHeight(availableHeight: 900) == 558, "常规屏幕按 62% 取高度")
        assert(VideoLayout.portraitMaxHeight(availableHeight: 1600) == 720, "大屏上限 720")
        print("竖屏高度自适应: PASS")

        // Model 层随 videoSize 变化驱动容器比例，切集重置后回到 16:9
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = Model(resourcesURL: nil, library: LocalLibrary(file: directory.appendingPathComponent("library.json")), restoreSession: false, bridgeURL: URL(string: "http://127.0.0.1:9/test/"))
        defer { model.shutdown() }
        assert(!model.videoIsPortrait && model.videoAspectRatio == 16.0 / 9.0, "初始未加载时容器为 16:9")
        model.videoSize = CGSize(width: 1080, height: 1920)
        assert(model.videoIsPortrait, "竖版尺寸应驱动 videoIsPortrait")
        assert(abs(model.videoAspectRatio - 1080.0 / 1920.0) < 0.0001, "竖版尺寸应驱动容器比例")
        model.videoSize = CGSize(width: 1920, height: 1080)
        assert(!model.videoIsPortrait && model.videoAspectRatio == 16.0 / 9.0, "横版尺寸回到 16:9")
        print("Model 容器比例随画面尺寸变化: PASS")

        print("横竖版容器布局测试全部通过")
    }
}
