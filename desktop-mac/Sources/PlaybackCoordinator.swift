// SPDX-License-Identifier: GPL-3.0-only
import AVFoundation
import Foundation
import PlaybackShared

/// Swift 与 KMP `PlaybackPolicy` 的适配层；播放器实例仍由 Model 持有。
@MainActor
final class PlaybackCoordinator {
    static let shared = PlaybackCoordinator()

    func apply(to item: AVPlayerItem, player: AVPlayer) {
        let size = item.presentationSize
        let width = Int32(max(0, Int(size.width.rounded())))
        let height = Int32(max(0, Int(size.height.rounded())))
        let seconds = PlaybackPolicy.shared.bufferSeconds(
            durationSeconds: item.duration.seconds,
            width: width,
            height: height,
        )
        item.preferredForwardBufferDuration = seconds
        player.automaticallyWaitsToMinimizeStalling = PlaybackPolicy.shared.waitsToMinimizeStalling(
            durationSeconds: item.duration.seconds,
            width: width,
            height: height,
        )
    }

    func shouldDirect(url: URL, hasKey: Bool) -> Bool {
        PlaybackPolicy.shared.shouldDirect(hasKey: hasKey, url: url.absoluteString)
    }
}