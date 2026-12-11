// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import PlaybackShared

@main struct PlaybackPolicyTests {
    static func main() {
        assert(PlaybackPolicy.shared.bufferSeconds(durationSeconds: 90, width: 1920, height: 1080) == 3)
        assert(!PlaybackPolicy.shared.waitsToMinimizeStalling(durationSeconds: 90, width: 1920, height: 1080))
        assert(PlaybackPolicy.shared.bufferSeconds(durationSeconds: 600, width: 1280, height: 720) == 30)
        assert(PlaybackPolicy.shared.waitsToMinimizeStalling(durationSeconds: 600, width: 1280, height: 720))
        assert(PlaybackPolicy.shared.bufferSeconds(durationSeconds: 30, width: 2560, height: 1440) == 30)
        assert(PlaybackPolicy.shared.shouldDirect(hasKey: false, url: "https://cdn.example/a.mp4"))
        assert(!PlaybackPolicy.shared.shouldDirect(hasKey: true, url: "https://cdn.example/a.mp4"))
        assert(!PlaybackPolicy.shared.shouldDirect(hasKey: false, url: "http://cdn.example/a.mp4"))
        print("KMP 播放缓冲与直连策略: PASS")
    }
}