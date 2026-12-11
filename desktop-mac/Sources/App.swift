// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main struct HongguoMac: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = Model()
    var body: some Scene {
        Window("果映TV", id: "main") { ContentView(model: model)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in model.shutdown() }
        }
            .defaultSize(width: 1200, height: 820)
            .commands {
                CommandGroup(replacing: .newItem) {}
                CommandMenu("播放") {
                    Button("播放 / 暂停") { model.togglePlayback() }.keyboardShortcut(.space, modifiers: []).disabled(!model.showDetail || model.playbackBusy)
                    Button("上一部") { model.moveRecommendation(-1) }.keyboardShortcut(.upArrow, modifiers: []).disabled(!model.preview || model.busy)
                    Button("下一部") { model.moveRecommendation(1) }.keyboardShortcut(.downArrow, modifiers: []).disabled(!model.preview || model.busy)
                    Button("快退 10 秒") { model.skipPlayback(-10) }.keyboardShortcut(.leftArrow, modifiers: []).disabled(!model.showDetail)
                    Button("快进 10 秒") { model.skipPlayback(10) }.keyboardShortcut(.rightArrow, modifiers: []).disabled(!model.showDetail)
                    Button(model.muted ? "取消静音" : "静音") { model.toggleMute() }
                    Button(model.miniPlayer ? "关闭迷你播放器" : "迷你播放器") { model.toggleMiniPlayer() }
                        .keyboardShortcut("p", modifiers: [.command, .option])
                        .disabled(model.detail == nil)
                    Divider()
                    Button("上一集") { model.skipEpisode(-1) }.keyboardShortcut("[", modifiers: .command)
                        .disabled(model.preview || model.episode == nil || model.playbackBusy)
                    Button("下一集") { model.skipEpisode(1) }.keyboardShortcut("]", modifiers: .command)
                        .disabled(model.preview || model.episode == nil || model.playbackBusy)
                }
                CommandMenu("外观") {
                    Button(model.appearance == "system" ? "✓ 跟随系统" : "跟随系统") { model.appearance = "system" }
                    Button(model.appearance == "dark" ? "✓ 深色" : "深色") { model.appearance = "dark" }
                    Button(model.appearance == "light" ? "✓ 浅色" : "浅色") { model.appearance = "light" }
                }
            }
    }
    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }
}
