// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import MediaPlayer

@main struct PlaybackSystemTests {
    @MainActor static func main() {
        let info = NowPlayingCenter.Info(
            title: "测试剧", artist: "第 2 集 / 10 集 · 果映TV",
            duration: 90, elapsed: 12.5, rate: 1.5,
            canSkipNext: true, canSkipPrevious: false
        )
        let payload = NowPlayingCenter.payload(info)
        assert(payload[MPMediaItemPropertyTitle] as? String == "测试剧")
        assert(payload[MPMediaItemPropertyArtist] as? String == "第 2 集 / 10 集 · 果映TV")
        assert(payload[MPMediaItemPropertyPlaybackDuration] as? Double == 90)
        assert(payload[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double == 12.5)
        assert(payload[MPNowPlayingInfoPropertyPlaybackRate] as? Double == 1.5)
        assert(payload[MPNowPlayingInfoPropertyMediaType] as? UInt == MPNowPlayingInfoMediaType.video.rawValue)
        assert(payload.count == 6, "只向系统提供标题、集数、时长、进度、速率和媒体类型")

        var begins = 0, ends = 0
        let blocker = SleepBlocker(begin: { begins += 1; return NSObject() }, end: { _ in ends += 1 })
        blocker.setActive(true); blocker.setActive(true)
        assert(begins == 1 && blocker.isActive, "重复开始只能持有一个休眠断言")
        blocker.setActive(false); blocker.setActive(false)
        assert(ends == 1 && !blocker.isActive, "重复结束只释放一次")
        blocker.setActive(true); blocker.setActive(false)
        assert(begins == 2 && ends == 2)

        let center = MPNowPlayingInfoCenter.default()
        let commands = MPRemoteCommandCenter.shared()
        let nowPlaying = NowPlayingCenter(center: center, commands: commands)
        nowPlaying.update(info)
        assert((center.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String) == "测试剧")
        assert(center.playbackState == .playing)
        assert(commands.nextTrackCommand.isEnabled && !commands.previousTrackCommand.isEnabled,
               "上一集/下一集命令要跟随可切集状态启用")
        nowPlaying.update(nil)
        assert(center.nowPlayingInfo == nil && center.playbackState == .stopped)
        withExtendedLifetime(nowPlaying) {}

        let suite = "PlaybackPreferencesTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Missing defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        assert(PlaybackPreferences.volume(defaults) == 1, "未保存时音量为 1")
        assert(!PlaybackPreferences.muted(defaults))
        defaults.set(NSNumber(value: 0.35), forKey: "playerVolume")
        assert(abs(PlaybackPreferences.volume(defaults) - 0.35) < 0.001)
        defaults.set(NSNumber(value: 1.8), forKey: "playerVolume")
        assert(PlaybackPreferences.volume(defaults) == 1, "音量上限为 1")
        defaults.set(NSNumber(value: -0.2), forKey: "playerVolume")
        assert(PlaybackPreferences.volume(defaults) == 0, "音量下限为 0")
        defaults.set(true, forKey: "playerMuted")
        assert(PlaybackPreferences.muted(defaults))
        print("Now Playing payload, command enablement, sleep assertion and playback preferences: PASS")
    }
}