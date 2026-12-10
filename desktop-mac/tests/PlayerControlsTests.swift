// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit

@main struct PlayerControlsTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let playback = FullscreenPlayback(player: AVPlayer())
        playback.revealControls()
        assert(playback.controlsVisible)
        try await Task.sleep(nanoseconds: 2_900_000_000)
        assert(!playback.controlsVisible, "The complete HUD, including its background, must disappear")
        playback.revealControls(); assert(playback.controlsVisible)
        playback.panelOpen = true
        try await Task.sleep(nanoseconds: 2_900_000_000)
        assert(playback.controlsVisible, "Episode selection must keep the controls visible")
        playback.panelOpen = false; playback.revealControls()
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        let options = playback.window(window, willUseFullScreenPresentationOptions: [])
        assert(options.contains(.fullScreen) && options.contains(.autoHideDock) && options.contains(.autoHideMenuBar))
        playback.close()
        let view = AutoHidingPlayerView(frame: .zero)
        assert(!view.showsFullScreenToggleButton)
        assert(view.allowsPictureInPicturePlayback, "主播放器需要画中画入口")
        view.attach(playback.player); view.detach()

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = Model(resourcesURL: nil, library: LocalLibrary(file: directory.appendingPathComponent("library.json")), restoreSession: false, bridgeURL: URL(string: "http://127.0.0.1:9/test/"))
        defer { model.shutdown() }
        for _ in 0..<100 { if !model.busy { break }; try await Task.sleep(nanoseconds: 10_000_000) }
        assert(!model.busy, "Bridge request must settle before episode boundary checks")
        model.detail = Detail(series: Series(id: "s", title: "t", cover: "", description: "", badge: "全3集"), episodes: ["a", "b", "c"])

        model.preview = false; model.episode = 0; model.busy = false; model.message = ""
        model.skipEpisode(-1)
        assert(model.message == "已经是第 1 集", "First episode must refuse to skip backward")
        model.episode = 2; model.message = ""
        model.skipEpisode(1)
        assert(model.message == "已经是最后一集", "Last episode must refuse to skip forward")
        model.episode = 1; model.playbackBusy = true; model.message = ""
        model.skipEpisode(1)
        assert(model.message == "正在切换剧集，请稍候再试", "Switching must not overlap another playback request")
        model.playbackBusy = false
        // 目录加载使用 busy，不应再阻塞切集。
        model.episode = 0; model.busy = true; model.message = ""
        model.skipEpisode(1)
        assert(model.message != "正在切换剧集，请稍候再试", "Catalog loading must not block episode switching")
        for _ in 0..<100 {
            if !model.playbackBusy { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        model.busy = false
        model.preview = true; model.message = ""
        model.skipEpisode(1)
        assert(model.message.isEmpty, "Trial mode keeps up/down for related works, not episode skip")
        print("Complete full-screen HUD hiding, reveal and cleanup: PASS")
        print("Episode skip shortcut boundaries: PASS")
    }
}
