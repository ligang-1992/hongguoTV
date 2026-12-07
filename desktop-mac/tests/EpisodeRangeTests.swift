// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main struct EpisodeRangeTests {
    static func main() throws {
        // 每 30 集一组，从第 1 集开始
        assert(EpisodeRange.size == 30, "每组必须为 30 集")
        assert(EpisodeRange.page(of: 0) == 0, "第 1 集在第 1 组")
        assert(EpisodeRange.page(of: 29) == 0, "第 30 集仍在第 1 组")
        assert(EpisodeRange.page(of: 30) == 1, "第 31 集进入第 2 组")
        assert(EpisodeRange.page(of: 59) == 1, "第 60 集在第 2 组")
        assert(EpisodeRange.page(of: 60) == 2, "第 61 集进入第 3 组")
        print("30 集分组: PASS")

        // 区间范围与标签：首组从 1 开始，末组按实际集数收窄
        assert(EpisodeRange.start(0) == 0 && EpisodeRange.end(0, count: 80) == 30, "第 1 组为 0..<30")
        assert(EpisodeRange.start(1) == 30 && EpisodeRange.end(1, count: 80) == 60, "第 2 组为 30..<60")
        assert(EpisodeRange.start(2) == 60 && EpisodeRange.end(2, count: 80) == 80, "末组按 80 集收窄")
        assert(EpisodeRange.label(0, count: 80) == "第 1—30 集", "首组标签")
        assert(EpisodeRange.label(1, count: 80) == "第 31—60 集", "中间组标签")
        assert(EpisodeRange.label(2, count: 80) == "第 61—80 集", "末组标签")
        assert(EpisodeRange.label(0, count: 10) == "第 1—10 集", "不足 30 集只显示实际范围")
        print("区间范围与标签: PASS")

        // 翻页边界：首组不能上一组，末组不能下一组
        assert(!EpisodeRange.hasPrevious(0), "首组无上一组")
        assert(EpisodeRange.hasPrevious(1), "第 2 组可上一组")
        assert(EpisodeRange.lastPage(count: 1) == 0, "1 集只有 1 组")
        assert(EpisodeRange.lastPage(count: 30) == 0, "30 集只有 1 组")
        assert(EpisodeRange.lastPage(count: 31) == 1, "31 集有 2 组")
        assert(EpisodeRange.lastPage(count: 80) == 2, "80 集有 3 组")
        assert(!EpisodeRange.hasNext(2, count: 80), "末组无下一组")
        assert(EpisodeRange.hasNext(1, count: 80), "第 2 组可下一组")
        print("翻页边界: PASS")

        // 网格格数：分页时各组固定一页，末组补空位以避免翻组时高度跳动
        assert(EpisodeRange.cellCount(0, count: 10) == 10, "只有一组时按实际集数排版")
        assert(EpisodeRange.cellCount(0, count: 30) == 30, "刚好 30 集不分页")
        assert(EpisodeRange.cellCount(0, count: 80) == 30, "首组占满一页")
        assert(EpisodeRange.cellCount(2, count: 80) == 30, "末组补齐到一页")
        assert(EpisodeRange.cellCount(2, count: 61) == 30, "末组只 1 集也保持一页高度")
        assert(EpisodeRange.cellCount(0, count: 0) == 0, "空选集无格数")
        assert(EpisodeRange.cellCount(9, count: 80) == 30, "越界组号仍按一页排版")
        print("网格格数固定: PASS")

        // 非法输入夹紧，不产生崩溃或负区间
        assert(EpisodeRange.page(of: -5) == 0, "负下标归入第 1 组")
        assert(EpisodeRange.start(-3) == 0, "负组号归零")
        assert(EpisodeRange.end(0, count: 0) == 0, "空选集区间为空")
        assert(EpisodeRange.lastPage(count: 0) == 0, "空选集只有 1 组")
        assert(EpisodeRange.lastPage(count: -1) == 0, "负集数归零")
        assert(EpisodeRange.end(2, count: 10) >= EpisodeRange.start(2), "越界组号不得产生倒挂区间")
        assert(EpisodeRange.clampedPage(2, count: 10) == 0, "切到短剧后旧组号夹到末组")
        assert(EpisodeRange.clampedPage(5, count: 80) == 2, "超出末组时夹到末组")
        assert(EpisodeRange.clampedPage(-1, count: 80) == 0, "负组号夹到首组")
        print("非法输入夹紧: PASS")

        print("选集区间测试全部通过")
    }
}
