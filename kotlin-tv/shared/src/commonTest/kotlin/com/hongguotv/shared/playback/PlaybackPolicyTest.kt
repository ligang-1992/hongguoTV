// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.shared.playback

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PlaybackPolicyTest {
    @Test
    fun shortVideoStartsQuicklyAndLongVideoWaitsForLargerBuffer() {
        assertEquals(3.0, PlaybackPolicy.bufferSeconds(90.0, 1920, 1080))
        assertFalse(PlaybackPolicy.waitsToMinimizeStalling(90.0, 1920, 1080))
        assertEquals(30.0, PlaybackPolicy.bufferSeconds(600.0, 1280, 720))
        assertTrue(PlaybackPolicy.waitsToMinimizeStalling(600.0, 1280, 720))
        assertEquals(30.0, PlaybackPolicy.bufferSeconds(30.0, 2560, 1440))
        assertEquals(3.0, PlaybackPolicy.bufferSeconds(Double.NaN, 1280, 720))
    }

    @Test
    fun onlyClearHttpsIsSafeToDirect() {
        assertTrue(PlaybackPolicy.shouldDirect(false, "https://cdn.example/a.mp4"))
        assertFalse(PlaybackPolicy.shouldDirect(true, "https://cdn.example/a.mp4"))
        assertFalse(PlaybackPolicy.shouldDirect(false, "http://cdn.example/a.mp4"))
    }

    @Test
    fun renditionSelectionPrefersHighestCapAndH264TieBreak() {
        val ladder = listOf(
            Rendition(1080, "bytevc2"),
            Rendition(1080, "h264"),
            Rendition(720, "h264"),
            Rendition(480, "h264"),
        )
        assertEquals("h264", PlaybackPolicy.chooseRendition(ladder, 1080)?.codec)
        assertEquals(720, PlaybackPolicy.chooseRendition(ladder, 720)?.quality)
        assertNull(PlaybackPolicy.chooseRendition(emptyList(), 1080))
    }

    @Test
    fun prewarmTargetsNeverDuplicateCurrentAndExpireByTtl() {
        val targets = PrewarmPolicy.targets("current", "next", 1080)
        assertEquals(listOf("current|1080", "next|1080"), targets.map { PrewarmPolicy.key(it.episodeId, it.quality) })
        assertTrue(PrewarmPolicy.targets("same", "same", 720).size == 1)
        val now = 2_000_000L
        assertEquals(
            listOf("old"),
            PrewarmPolicy.expired(mapOf("old" to now - PrewarmPolicy.TTL_MILLIS - 1, "new" to now), now),
        )
        assertEquals(
            listOf("a"),
            PrewarmPolicy.overCapacity(mapOf("a" to 1L, "b" to 2L, "c" to 3L, "d" to 4L), 3),
        )
    }
}