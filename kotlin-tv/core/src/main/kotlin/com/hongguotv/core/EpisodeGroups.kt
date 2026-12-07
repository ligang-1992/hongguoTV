// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.core

/** 选集区间：每 30 集为一组，从第 1 集开始，末组按实际集数收窄。 */
object EpisodeGroups {
    /** 每组集数；修改时两端界面与测试会同步生效。 */
    const val SIZE = 30

    /** 第 [index] 集（从 0 开始）所在组号。 */
    fun groupOf(index: Int): Int = index.coerceAtLeast(0) / SIZE

    /** 组内第一集的下标（从 0 开始）。 */
    fun start(group: Int): Int = group.coerceAtLeast(0) * SIZE

    /** 组内结束下标（不含），不超过总集数。 */
    fun end(group: Int, count: Int): Int = minOf((group.coerceAtLeast(0) + 1) * SIZE, count.coerceAtLeast(0))

    /** 最后一组的组号；没有集数时返回 0。 */
    fun lastGroup(count: Int): Int = if (count <= 0) 0 else (count - 1) / SIZE

    /** 形如「第 1—30 集」，末组显示真实范围。 */
    fun label(group: Int, count: Int): String = "第 ${start(group) + 1}—${end(group, count)} 集"

    fun hasPrevious(group: Int): Boolean = group > 0

    fun hasNext(group: Int, count: Int): Boolean = group < lastGroup(count)
}
