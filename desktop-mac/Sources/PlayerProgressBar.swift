// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// 贴在播放画面底部的细进度条；拖动时只更新本地草稿，松手后再 seek，避免频繁请求。
struct PlayerProgressBar: View {
    @ObservedObject var model: Model
    @State private var dragging = false
    @State private var hovering = false
    @State private var draft: Double = 0

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            GeometryReader { geometry in
                let rawDuration = model.player.currentItem?.duration.seconds ?? 0
                let rawCurrent = dragging ? draft : model.player.currentTime().seconds
                let duration = rawDuration.isFinite ? max(0, rawDuration) : 0
                let current = rawCurrent.isFinite ? max(0, rawCurrent) : 0
                let progress = duration > 0 ? min(1, max(0, current / duration)) : 0
                let height: CGFloat = dragging || hovering ? 5 : 3

                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.24)).frame(height: height)
                    Capsule().fill(Color.orange).frame(width: geometry.size.width * progress, height: height)
                    if dragging || hovering {
                        Circle().fill(.white).frame(width: 10, height: 10)
                            .offset(x: max(0, geometry.size.width * progress - 5))
                    }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.horizontal, 8)
                .padding(.bottom, 3)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard duration > 0, geometry.size.width > 0 else { return }
                            dragging = true
                            draft = min(max(value.location.x / geometry.size.width, 0), 1) * duration
                        }
                        .onEnded { _ in
                            guard duration > 0 else { dragging = false; return }
                            model.seekPlayback(to: draft)
                            dragging = false
                        }
                )
                .help(duration > 0 ? "拖动调整播放进度" : "进度条")
            }
        }
        .frame(height: 10)
    }
}