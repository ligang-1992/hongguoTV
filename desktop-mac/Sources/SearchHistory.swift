// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 最近搜索只保存在本机偏好中，最多 8 条；不区分账号，不含任何会话信息。
@MainActor final class SearchHistory: ObservableObject {
    @Published private(set) var queries: [String]
    private let defaults: UserDefaults
    private let key: String
    private let limit: Int

    init(defaults: UserDefaults = .standard, key: String = "recentSearches", limit: Int = 8) {
        self.defaults = defaults
        self.key = key
        self.limit = max(1, limit)
        let saved = defaults.stringArray(forKey: key) ?? []
        queries = Array(saved.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.prefix(self.limit))
    }

    func add(_ raw: String) {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 80 else { return }
        queries.removeAll { $0.caseInsensitiveCompare(value) == .orderedSame }
        queries.insert(value, at: 0)
        if queries.count > limit { queries = Array(queries.prefix(limit)) }
        defaults.set(queries, forKey: key)
    }

    func remove(_ value: String) {
        queries.removeAll { $0 == value }
        defaults.set(queries, forKey: key)
    }

    func clear() {
        queries = []
        defaults.removeObject(forKey: key)
    }
}