// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVFoundation
import AppKit

/// 直接用 AVPlayerLayer 铺满容器，避免 AVPlayerView 自带的画面内边距在上下留黑。
@MainActor final class PlayerLayerHostView: NSView {
    let playerLayer = AVPlayerLayer()
    weak var model: Model?
    private var keyMonitor: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = playerLayer
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = NSColor.black.cgColor
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { removeKeyMonitor(); return }
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            guard event.keyCode == 36 || event.keyCode == 76 else { return event }
            guard event.window?.firstResponder is NSTextView == false else { return event }
            guard self.model?.detail != nil || self.playerLayer.player?.currentItem != nil else { return event }
            self.model?.fullscreenPlayback.show()
            return nil
        }
    }

    func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
    }

    func detach() {
        removeKeyMonitor()
        playerLayer.player = nil
    }
}

struct PlayerLayerView: NSViewRepresentable {
    let player: AVPlayer
    var model: Model? = nil

    func makeNSView(context: Context) -> PlayerLayerHostView {
        let view = PlayerLayerHostView(frame: .zero)
        view.model = model
        view.playerLayer.player = player
        return view
    }
    func updateNSView(_ view: PlayerLayerHostView, context: Context) {
        view.model = model
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspectFill
    }
    static func dismantleNSView(_ view: PlayerLayerHostView, coordinator: ()) { view.detach() }
}