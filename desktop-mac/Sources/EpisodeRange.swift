// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 选集区间：每 30 集为一组，从第 1 集开始，末组按实际集数收窄。
enum EpisodeRange {
    /// 每组集数；与 TV 端保持一致。
    static let size = 30

    /// 第 index 集（从 0 开始）所在组号。
    static func page(of index: Int) -> Int { max(0, index) / size }

    /// 组内第一集的下标（从 0 开始）。
    static func start(_ page: Int) -> Int { max(0, page) * size }

    /// 组内结束下标（不含），不超过总集数，且不会小于组起点。
    static func end(_ page: Int, count: Int) -> Int { max(start(page), min((max(0, page) + 1) * size, max(0, count))) }

    /// 把组号夹在有效范围内，切换剧集后旧组号越界时用于显示。
    static func clampedPage(_ page: Int, count: Int) -> Int { min(max(0, page), lastPage(count: count)) }

    /// 最后一组的组号；没有集数时返回 0。
    static func lastPage(count: Int) -> Int { count <= 0 ? 0 : (count - 1) / size }

    /// 形如「第 1—30 集」，末组显示真实范围。
    static func label(_ page: Int, count: Int) -> String { "第 \(start(page) + 1)—\(end(page, count: count)) 集" }

    /// 选集网格需要排布的格数：可分页时固定为一整页，末组补空位，
    /// 这样各组高度一致，翻组不会让外层滚动位置跳动；只有一组时按实际集数。
    static func cellCount(_ page: Int, count: Int) -> Int {
        guard count > size else { return max(0, end(page, count: count) - start(page)) }
        return size
    }

    static func hasPrevious(_ page: Int) -> Bool { page > 0 }

    static func hasNext(_ page: Int, count: Int) -> Bool { page < lastPage(count: count) }
}
