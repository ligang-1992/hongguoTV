// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.shared.playback

/** 播放源形态；加密 MP4 仍由平台解密链路处理。 */
enum class SourceKind { HLS, PROGRESSIVE, ENCRYPTED_RANGE, UNKNOWN }

enum class NetworkClass { WIFI, CELLULAR, UNKNOWN }

data class PlaybackRequest(
    val episodeId: String,
    val maxQuality: Int,
    val network: NetworkClass = NetworkClass.UNKNOWN,
    val coldStart: Boolean = true,
)

data class Rendition(
    val quality: Int,
    val codec: String,
    val width: Int? = null,
    val height: Int? = null,
    val url: String = "",
    val hasKey: Boolean = false,
)

data class PlaybackSource(
    val url: String,
    val kind: SourceKind,
    val quality: Int,
    val headers: Map<String, String> = emptyMap(),
    val expiresAt: Long? = null,
    val nextEpisodeId: String? = null,
)

data class PrewarmTarget(
    val episodeId: String,
    val quality: Int,
    val reason: String,
)

data class PlaybackPlan(
    val request: PlaybackRequest,
    val source: PlaybackSource?,
    val forwardBufferSeconds: Double,
    val waitsToMinimizeStalling: Boolean,
    val prewarm: List<PrewarmTarget> = emptyList(),
)

/** 播放失败分类；客户端只上报类别和状态码，不上报 URL 或账号。 */
enum class PlaybackErrorKind {
    NETWORK,
    TIMEOUT,
    AUTH,
    DECODE,
    UNSUPPORTED,
    CANCELLED,
    UNKNOWN,
}

data class PlaybackFailure(
    val kind: PlaybackErrorKind,
    val stage: String,
    val retryable: Boolean,
    val statusCode: Int? = null,
)

enum class PlaybackMetricStage {
    PLAY_REQUESTED,
    SOURCE_RESOLVED,
    ITEM_READY,
    FIRST_FRAME,
    REBUFFER,
    SEEK,
    EXIT,
}

data class PlaybackMetric(
    val stage: PlaybackMetricStage,
    val elapsedMs: Long? = null,
    val quality: Int? = null,
    val coldStart: Boolean? = null,
    val network: NetworkClass? = null,
    val error: PlaybackErrorKind? = null,
    val statusCode: Int? = null,
) {
    /** 诊断输出只允许这些白名单字段，调用方不能塞入 URL、Cookie 或账号。 */
    fun safeLine(): String =
        buildString {
            append("stage=").append(stage.name.lowercase())
            elapsedMs?.let { append(" elapsedMs=").append(it) }
            quality?.let { append(" quality=").append(it) }
            coldStart?.let { append(" cold=").append(it) }
            network?.let { append(" network=").append(it.name.lowercase()) }
            error?.let { append(" error=").append(it.name.lowercase()) }
            statusCode?.let { append(" status=").append(it) }
        }
}