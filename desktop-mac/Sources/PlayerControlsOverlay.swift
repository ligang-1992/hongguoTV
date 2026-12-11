// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVFoundation

/// 播放画面底部的播放控制层：播放/快进、时间、进度、音量和全屏。
/// 播放中约 2.5 秒无操作自动隐藏，鼠标移入或暂停时重新显示。
struct PlayerControlsOverlay: View {
    @ObservedObject var model: Model
    @State private var visible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrubbing = false
    @State private var controlsHovered = false
    @State private var draft: Double = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    model.togglePlayback()
                    reveal()
                }
            if visible {
                controls
                    .transition(.opacity)
            }
        }
        .onContinuousHover { phase in
            switch phase {
            case .active:
                reveal()
            case .ended:
                scheduleHide()
            }
        }
        .onChange(of: model.playing) { playing in
            if playing { scheduleHide() } else {
                hideTask?.cancel()
                withAnimation(.easeOut(duration: 0.12)) { visible = true }
            }
        }
        .onDisappear { hideTask?.cancel() }
    }

    private var controls: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let duration = validDuration()
            let current = scrubbing ? draft : validTime()
            HStack(spacing: 8) {
                Button { model.skipPlayback(-10); reveal() } label: { Image(systemName: "gobackward.10") }
                    .help("快退 10 秒")
                Button { model.togglePlayback(); reveal() } label: {
                    Image(systemName: model.playing ? "pause.fill" : "play.fill")
                }.help(model.playing ? "暂停" : "播放")
                Button { model.skipPlayback(10); reveal() } label: { Image(systemName: "goforward.10") }
                    .help("快进 10 秒")
                Text(clock(current))
                    .font(.caption2.monospacedDigit())
                    .frame(width: 40, alignment: .leading)
                Slider(
                    value: Binding(
                        get: { scrubbing ? draft : validTime() },
                        set: { value in
                            draft = value
                            scrubbing = true
                        }
                    ),
                    in: 0...max(duration, 1),
                    onEditingChanged: { editing in
                        scrubbing = editing
                        if !editing {
                            model.seekPlayback(to: draft)
                            reveal()
                        }
                    }
                )
                .tint(.orange)
                .disabled(duration <= 0)
                .layoutPriority(1)
                Text("-\(clock(max(0, duration - current)))")
                    .font(.caption2.monospacedDigit())
                    .frame(width: 44, alignment: .trailing)
                Button { model.toggleMute(); reveal() } label: {
                    Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2")
                }.help(model.muted ? "取消静音" : "静音")
                Slider(value: Binding(get: { Double(model.volume) }, set: { model.setVolume(Float($0)) }), in: 0...1)
                    .tint(.white.opacity(0.85))
                    .frame(width: 58)
                    .help("音量")
                Button { model.fullscreenPlayback.show(); reveal() } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                }.help("全屏播放")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.white)
            .controlSize(.mini)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
            .onHover { inside in
                controlsHovered = inside
                if inside { reveal() } else { scheduleHide() }
            }
        }
    }

    private func reveal() {
        hideTask?.cancel()
        withAnimation(.easeOut(duration: 0.12)) { visible = true }
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        guard model.playing, !scrubbing, !controlsHovered else { return }
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { visible = false }
        }
    }

    private func validDuration() -> Double {
        let value = model.player.currentItem?.duration.seconds ?? 0
        return value.isFinite ? max(0, value) : 0
    }

    private func validTime() -> Double {
        let value = model.player.currentTime().seconds
        return value.isFinite ? max(0, value) : 0
    }

    private func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60) }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}