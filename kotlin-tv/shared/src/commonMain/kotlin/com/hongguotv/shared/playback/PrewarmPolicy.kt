// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.shared.playback

/**
 * 当前集和下一集的预热预算。槽位最多 3 个，避免为了首帧无限占用内存和带宽。
 * 时间由调用方传入，方便测试 TTL，不在这里读系统时钟。
 */
object PrewarmPolicy {
    const val MAX_SLOTS = 3
    const val TTL_MILLIS = 10 * 60 * 1000L

    fun key(episodeId: String, quality: Int): String = "$episodeId|$quality"

    fun targets(
        currentEpisodeId: String,
        nextEpisodeId: String?,
        quality: Int,
    ): List<PrewarmTarget> =
        buildList {
            add(PrewarmTarget(currentEpisodeId, quality, "current"))
            if (!nextEpisodeId.isNullOrBlank() && nextEpisodeId != currentEpisodeId) {
                add(PrewarmTarget(nextEpisodeId, quality, "next"))
            }
        }

    /** 返回需要关闭的 key；调用方据此释放对应的 RemoteVideo/缓存。 */
    fun expired(entries: Map<String, Long>, now: Long): List<String> =
        entries.filterValues { now - it !in 0..TTL_MILLIS }.keys.toList()

    /** 超过上限时按最早创建时间淘汰。 */
    fun overCapacity(createdAt: Map<String, Long>, limit: Int = MAX_SLOTS): List<String> =
        if (createdAt.size <= limit) emptyList()
        else createdAt.entries.sortedBy { it.value }.take(createdAt.size - limit).map { it.key }
}