// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main struct SearchHistoryTests {
    @MainActor static func main() {
        let suite = "SearchHistoryTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Missing defaults suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = SearchHistory(defaults: defaults, key: "test", limit: 3)
        assert(history.queries.isEmpty)

        history.add("  大佬  ")
        history.add("漫剧")
        history.add("大佬")
        assert(history.queries == ["大佬", "漫剧"], "相同关键词必须去重并移到最前")
        history.add("ABC")
        history.add("abc")
        assert(history.queries == ["abc", "大佬", "漫剧"], "去重不区分大小写，保留最新写法")
        history.add("第四")
        assert(history.queries == ["第四", "abc", "大佬"], "超过上限时丢弃最旧记录")

        assert(SearchHistory(defaults: defaults, key: "test", limit: 3).queries == history.queries)
        let restored = SearchHistory(defaults: defaults, key: "test", limit: 3)
        restored.remove("abc")
        assert(SearchHistory(defaults: defaults, key: "test", limit: 3).queries == ["第四", "大佬"])
        restored.clear()
        assert(restored.queries.isEmpty && SearchHistory(defaults: defaults, key: "test").queries.isEmpty)

        history.add(String(repeating: "x", count: 81))
        assert(!history.queries.contains { $0.count > 80 }, "超过 80 字的关键词不入库")
        history.add("   ")
        assert(history.queries.count == 3, "空白关键词不入库")
        print("Search history dedupe, limit, persistence and clear: PASS")
    }
}