// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

import androidx.media3.exoplayer.DefaultLoadControl
import com.hongguotv.shared.playback.PlaybackMetric
import com.hongguotv.shared.playback.PlaybackMetricStage
import com.hongguotv.shared.playback.PlaybackPolicy
import com.hongguotv.shared.playback.SourceKind

/**
 * Media3 与 shared 播放策略之间的薄适配层。
 *
 * 不把播放器参数散落在 Activity 里；TV/Mac 共享阈值，但各自负责创建播放器。
 */
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
internal object PlaybackCoordinator {
    fun loadControl(): DefaultLoadControl =
        DefaultLoadControl.Builder()
            .setBufferDurationsMs(
                (PlaybackPolicy.QUICK_BUFFER_SECONDS * 1000).toInt(),
                (PlaybackPolicy.LONG_BUFFER_SECONDS * 1000).toInt(),
                1000,
                2000,
            )
            .setTargetBufferBytes(12 * 1024 * 1024)
            .build()

    fun sourceKind(hasKey: Boolean, url: String): SourceKind =
        when {
            hasKey -> SourceKind.ENCRYPTED_RANGE
            PlaybackPolicy.shouldDirect(false, url) && url.contains(".m3u8", ignoreCase = true) -> SourceKind.HLS
            PlaybackPolicy.shouldDirect(false, url) -> SourceKind.PROGRESSIVE
            else -> SourceKind.UNKNOWN
        }

    fun firstFrame(startedAt: Long, quality: Int? = null, coldStart: Boolean = true) {
        val elapsed = android.os.SystemClock.elapsedRealtime() - startedAt
        android.util.Log.i(
            "HongguoTV",
            PlaybackMetric(
                stage = PlaybackMetricStage.FIRST_FRAME,
                elapsedMs = elapsed,
                quality = quality,
                coldStart = coldStart,
            ).safeLine(),
        )
    }
}