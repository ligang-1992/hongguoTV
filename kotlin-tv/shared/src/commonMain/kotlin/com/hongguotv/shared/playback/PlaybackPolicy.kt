// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.shared.playback

/**
 * 平台无关的播放策略：TV 的 Media3 和 Mac 的 AVPlayer 都从这里取缓冲参数，
 * 避免两端各写一套时长/分辨率阈值。
 */
object PlaybackPolicy {
    const val QUICK_BUFFER_SECONDS = 3.0
    const val LONG_BUFFER_SECONDS = 30.0
    const val LONG_DURATION_SECONDS = 300.0
    const val LARGE_PIXEL_COUNT = 2560L * 1440L

    fun bufferSeconds(durationSeconds: Double, width: Int, height: Int): Double =
        if (isLongOrLarge(durationSeconds, width, height)) LONG_BUFFER_SECONDS else QUICK_BUFFER_SECONDS

    fun waitsToMinimizeStalling(durationSeconds: Double, width: Int, height: Int): Boolean =
        isLongOrLarge(durationSeconds, width, height)

    fun isLongOrLarge(durationSeconds: Double, width: Int, height: Int): Boolean {
        val long = durationSeconds.isFinite() && durationSeconds >= LONG_DURATION_SECONDS
        val large = width.toLong() * height.toLong() >= LARGE_PIXEL_COUNT
        return long || large
    }

    /**
     * 只有未加密的 HTTPS 流才适合直接交给 AVPlayer/Media3；HTTP 交给本地代理，
     * 避免 ATS/明文传输和源站 Cookie 行为差异。
     */
    fun shouldDirect(hasKey: Boolean, url: String): Boolean =
        !hasKey && url.startsWith("https://", ignoreCase = true)

    fun chooseRendition(
        renditions: List<Rendition>,
        maxQuality: Int,
        supportedQuality: Set<Int> = emptySet(),
    ): Rendition? {
        if (renditions.isEmpty()) return null
        val filtered =
            if (supportedQuality.isEmpty()) renditions
            else renditions.filter { it.quality in supportedQuality }
        val pool = filtered.ifEmpty { renditions }
        return pool
            .filter { it.quality in 1..maxQuality }
            .maxWithOrNull(compareBy<Rendition> { it.quality }.thenBy { if (it.codec in AVC) 1 else 0 })
            ?: pool.filter { it.quality <= 0 }.maxWithOrNull(compareBy<Rendition> { it.quality })
            ?: pool.minWithOrNull(compareBy<Rendition> { it.quality })
    }

    private val AVC = setOf("h264", "avc", "avc1")
}