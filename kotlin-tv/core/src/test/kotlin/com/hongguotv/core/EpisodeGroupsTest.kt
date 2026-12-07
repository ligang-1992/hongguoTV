// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.core

import org.junit.Assert.*
import org.junit.Test

class EpisodeGroupsTest {
    @Test
    fun groupsHoldThirtyEpisodesStartingFromOne() {
        assertEquals(30, EpisodeGroups.SIZE)
        assertEquals(0, EpisodeGroups.groupOf(0))
        assertEquals(0, EpisodeGroups.groupOf(29))
        assertEquals(1, EpisodeGroups.groupOf(30))
        assertEquals(2, EpisodeGroups.groupOf(60))
    }

    @Test
    fun labelsUseOneBasedRangesAndNarrowTheLastGroup() {
        assertEquals("第 1—30 集", EpisodeGroups.label(0, 80))
        assertEquals("第 31—60 集", EpisodeGroups.label(1, 80))
        assertEquals("第 61—80 集", EpisodeGroups.label(2, 80))
        assertEquals("第 1—10 集", EpisodeGroups.label(0, 10))
    }

    @Test
    fun pagingStopsAtFirstAndLastGroup() {
        assertFalse(EpisodeGroups.hasPrevious(0))
        assertTrue(EpisodeGroups.hasPrevious(1))
        assertEquals(0, EpisodeGroups.lastGroup(1))
        assertEquals(0, EpisodeGroups.lastGroup(30))
        assertEquals(1, EpisodeGroups.lastGroup(31))
        assertEquals(2, EpisodeGroups.lastGroup(80))
        assertFalse(EpisodeGroups.hasNext(2, 80))
        assertTrue(EpisodeGroups.hasNext(1, 80))
    }

    @Test
    fun invalidInputsClampInsteadOfCrashing() {
        assertEquals(0, EpisodeGroups.groupOf(-5))
        assertEquals(0, EpisodeGroups.start(-3))
        assertEquals(0, EpisodeGroups.end(0, 0))
        assertEquals(0, EpisodeGroups.lastGroup(0))
        assertEquals(0, EpisodeGroups.lastGroup(-1))
        assertEquals(30, EpisodeGroups.end(0, 30))
    }
}
