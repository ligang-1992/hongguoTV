// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import MediaPlayer

/// 播放期间阻止系统与显示器休眠；重复调用保持幂等。
final class SleepBlocker {
    private var token: NSObjectProtocol?
    private let begin: () -> NSObjectProtocol
    private let end: (NSObjectProtocol) -> Void

    init(begin: @escaping () -> NSObjectProtocol, end: @escaping (NSObjectProtocol) -> Void) {
        self.begin = begin
        self.end = end
    }

    convenience init() {
        self.init(
            begin: {
                ProcessInfo.processInfo.beginActivity(
                    options: [.userInitiated, .idleSystemSleepDisabled, .idleDisplaySleepDisabled],
                    reason: "正在播放视频"
                )
            },
            end: { ProcessInfo.processInfo.endActivity($0) }
        )
    }

    var isActive: Bool { token != nil }

    func setActive(_ active: Bool) {
        if active, token == nil { token = begin() }
        else if !active, let token { end(token); self.token = nil }
    }
}

/// 播放音量与静音偏好；只保存 0…1 的音量和布尔静音状态。
enum PlaybackPreferences {
    static func volume(_ defaults: UserDefaults = .standard) -> Float {
        let raw = (defaults.object(forKey: "playerVolume") as? NSNumber)?.floatValue ?? 1
        return min(1, max(0, raw))
    }
    static func muted(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: "playerMuted")
    }
}

/// 系统「正在播放」信息与媒体键控制。只暴露标题、集数、时长和进度，不包含账号信息。
@MainActor final class NowPlayingCenter {
    struct Info: Equatable {
        var title: String
        var artist: String
        var duration: Double
        var elapsed: Double
        var rate: Double
        var canSkipNext: Bool
        var canSkipPrevious: Bool
    }

    enum Command {
        case play
        case pause
        case toggle
        case next
        case previous
        case seek(Double)
    }

    private let center: MPNowPlayingInfoCenter
    private let commands: MPRemoteCommandCenter
    private var tokens: [(command: MPRemoteCommand, token: Any)] = []
    private let handler: (Command) -> Void

    init(center: MPNowPlayingInfoCenter = .default(),
         commands: MPRemoteCommandCenter = .shared(),
         handler: @escaping (Command) -> Void = { _ in }) {
        self.center = center
        self.commands = commands
        self.handler = handler
        register()
    }

    deinit {
        for entry in tokens { entry.command.removeTarget(entry.token) }
    }

    static func payload(_ info: Info) -> [String: Any] {
        [
            MPMediaItemPropertyTitle: info.title,
            MPMediaItemPropertyArtist: info.artist,
            MPMediaItemPropertyPlaybackDuration: info.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: info.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: info.rate,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]
    }

    func update(_ info: Info?) {
        guard let info else {
            center.nowPlayingInfo = nil
            center.playbackState = .stopped
            commands.nextTrackCommand.isEnabled = false
            commands.previousTrackCommand.isEnabled = false
            return
        }
        center.nowPlayingInfo = Self.payload(info)
        center.playbackState = info.rate > 0 ? .playing : .paused
        commands.nextTrackCommand.isEnabled = info.canSkipNext
        commands.previousTrackCommand.isEnabled = info.canSkipPrevious
    }

    private func register() {
        add(commands.playCommand, .play)
        add(commands.pauseCommand, .pause)
        add(commands.togglePlayPauseCommand, .toggle)
        add(commands.nextTrackCommand, .next)
        add(commands.previousTrackCommand, .previous)
        let seek = commands.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            self?.dispatch(.seek(position))
            return .success
        }
        tokens.append((commands.changePlaybackPositionCommand, seek))
    }

    private func add(_ command: MPRemoteCommand, _ value: Command) {
        let token = command.addTarget { [weak self] _ in
            self?.dispatch(value)
            return .success
        }
        tokens.append((command, token))
    }

    private nonisolated func dispatch(_ command: Command) {
        Task { @MainActor [weak self] in self?.handler(command) }
    }
}