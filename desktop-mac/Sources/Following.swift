// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 本机追更：只比较剧集数量，不读取账号数据；最多同时检查 30 部。
extension Model {
    var following: [FollowRecord] { library.contents.following }

    var followUpdateCount: Int {
        let ids = Set(library.contents.following.map(\.id))
        return followUpdates.keys.filter { ids.contains($0) }.count
    }

    func toggleFollow(_ detail: Detail) {
        let id = detail.series.id
        if library.isFollowing(id) {
            library.unfollow(id)
            removeFollowUpdate(id)
            message = "已取消追更"
        } else {
            library.follow(detail.series, knownEpisodes: detail.episodes.count)
            message = "已追更，有新集时会在这里提示"
        }
    }

    func unfollow(_ id: String) {
        library.unfollow(id)
        removeFollowUpdate(id)
        message = "已取消追更"
    }

    /// 打开追更作品时清掉更新标记，并把已看集数记为最新。
    func acknowledgeFollow(_ id: String) {
        if let latest = followUpdates[id] {
            library.acknowledge(id, episodes: latest)
            removeFollowUpdate(id)
        }
    }

    /// force 为 false 时最多每 6 小时自动检查一次；只更新内存中的提醒，不改追更基线。
    func refreshFollows(force: Bool = false) {
        guard !followChecking, !stopping else { return }
        let records = library.contents.following
        guard !records.isEmpty else {
            followUpdates = [:]
            saveFollowState()
            followMessage = ""
            return
        }
        if !force, let last = followCheckedAt, Date().timeIntervalSince(last) < 6 * 3600 { return }
        followChecking = true
        followMessage = ""
        followTask?.cancel()
        followTask = Task {
            defer {
                followChecking = false
                followTask = nil
            }
            var found = followUpdates
            var failures = 0
            for record in records.prefix(30) {
                if Task.isCancelled || stopping { return }
                do {
                    let detail: Detail = try await request("detail", ["id": record.series.id])
                    let count = detail.episodes.count
                    if count > record.knownEpisodes { found[record.series.id] = count }
                    else { found.removeValue(forKey: record.series.id) }
                } catch {
                    failures += 1
                }
            }
            guard !Task.isCancelled else { return }
            followUpdates = found
            followCheckedAt = Date()
            UserDefaults.standard.set(followCheckedAt, forKey: "followCheckedAt")
            saveFollowState()
            followMessage = failures > 0 ? "有 \(failures) 部作品未能检查更新" : ""
            Diagnostics.shared.info("追更检查完成 updates=\(found.count) failures=\(failures)")
        }
    }

    func saveFollowState() {
        UserDefaults.standard.set(followUpdates, forKey: "followUpdates")
    }

    private func removeFollowUpdate(_ id: String) {
        guard followUpdates.removeValue(forKey: id) != nil else { return }
        saveFollowState()
    }
}