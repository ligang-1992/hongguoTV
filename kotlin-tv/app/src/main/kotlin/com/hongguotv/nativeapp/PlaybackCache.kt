// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.nativeapp

import android.content.Context
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.cache.Cache
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import androidx.media3.database.StandaloneDatabaseProvider
import java.io.File

/**
 * 仅用于 HLS/明文流的磁盘缓存。加密 MP4 的 VideoDataSource 已经解密，缓存其输出
 * 会把明文落盘，所以不做透明缓存；加密路径继续使用内存中的 RemoteVideo 前缀。
 */
@androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)
internal object PlaybackCache {
    private const val MAX_BYTES = 512L * 1024 * 1024

    @Volatile private var instance: Cache? = null

    fun get(context: Context): Cache =
        instance ?: synchronized(this) {
            instance ?: SimpleCache(
                File(context.cacheDir, "media3-playback"),
                LeastRecentlyUsedCacheEvictor(MAX_BYTES),
                StandaloneDatabaseProvider(context.applicationContext),
            ).also { instance = it }
        }

    fun wrap(context: Context, upstream: DataSource.Factory): DataSource.Factory =
        CacheDataSource.Factory()
            .setCache(get(context))
            .setUpstreamDataSourceFactory(upstream)
            .setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
}