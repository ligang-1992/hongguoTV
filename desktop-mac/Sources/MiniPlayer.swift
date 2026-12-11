// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit

/// 迷你播放器：独立浮动小窗，复用同一个 AVPlayer；主窗口此时显示占位，避免两个 AVPlayerLayer 争抢画面。
@MainActor final class MiniPlayerController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private weak var model: Model?
    private weak var mainWindow: NSWindow?

    func show(model: Model) {
        self.model = model
        if mainWindow == nil { mainWindow = NSApp.keyWindow }
        if panel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 300),
                styleMask: [.titled, .closable, .resizable, .utilityWindow, .fullSizeContentView],
                backing: .buffered, defer: false
            )
            panel.title = "迷你播放器"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isMovableByWindowBackground = true
            panel.minSize = NSSize(width: 320, height: 220)
            panel.delegate = self
            panel.contentView = NSHostingView(rootView: MiniPlayerView(model: model, controller: self))
            _ = panel.setFrameAutosaveName("MiniPlayerWindow")
            if panel.frame.origin == .zero, let screen = NSScreen.main {
                let visible = screen.visibleFrame
                panel.setFrameOrigin(NSPoint(x: visible.maxX - panel.frame.width - 24, y: visible.minY + 24))
            }
            self.panel = panel
        } else {
            // 重新挂载视图，确保关闭时已释放旧的播放视图和键盘监视器。
            panel?.contentView = NSHostingView(rootView: MiniPlayerView(model: model, controller: self))
        }
        model.miniPlayer = true
        panel?.makeKeyAndOrderFront(nil)
    }

    func close() {
        model?.miniPlayer = false
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    func returnToMain() {
        close()
        mainWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        model?.miniPlayer = false
        panel?.contentView = nil
    }
}

struct MiniPlayerView: View {
    @ObservedObject var model: Model
    let controller: MiniPlayerController

    var body: some View {
        NativePlayer(player: model.player, model: model, fillsVideo: true, nativeControls: true)
            .background(Color.black)
            .overlay(alignment: .top) {
                HStack(spacing: 10) {
                    Button { model.togglePlayback() } label: {
                        Image(systemName: model.playing ? "pause.fill" : "play.fill")
                    }
                    Button { model.skipEpisode(-1) } label: { Image(systemName: "backward.end.fill") }
                        .disabled(model.preview || (model.episode ?? 0) <= 0 || model.playbackBusy)
                    Button { model.skipEpisode(1) } label: { Image(systemName: "forward.end.fill") }
                        .disabled(model.preview || model.playbackBusy || (model.episode ?? 0) + 1 >= (model.detail?.episodes.count ?? 0))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.detail?.series.title ?? "果映TV").font(.caption.bold()).lineLimit(1)
                        Text("第 \((model.episode ?? 0) + 1) 集\(model.preview ? " · 试播" : "")").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button { controller.returnToMain() } label: { Image(systemName: "arrow.up.right.square") }
                        .help("返回主窗口")
                    Button { model.closeMiniPlayer() } label: { Image(systemName: "xmark") }
                        .help("关闭迷你播放器")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(LinearGradient(colors: [.black.opacity(0.75), .black.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            }
    }
}

/// 迷你播放器打开时主窗口的占位，避免同一 AVPlayer 同时绑定两个播放视图。
struct MiniPlayerPlaceholder: View {
    @ObservedObject var model: Model
    var body: some View {
        ZStack {
            Color.black
            VStack(spacing: 10) {
                Image(systemName: "rectangle.compress.vertical").font(.system(size: 34)).foregroundStyle(.orange)
                Text("正在迷你播放器播放").foregroundStyle(.white.opacity(0.85))
                Button("关闭迷你播放器") { model.closeMiniPlayer() }.controlSize(.small)
            }
        }
    }
}

extension Model {
    func toggleMiniPlayer() {
        if miniPlayer { closeMiniPlayer(); return }
        fullscreenPlayback.close()
        miniPlayerController.show(model: self)
    }

    func closeMiniPlayer() {
        guard miniPlayer else { return }
        miniPlayerController.close()
    }
}