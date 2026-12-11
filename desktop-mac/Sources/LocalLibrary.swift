// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Combine

struct WatchRecord: Codable, Identifiable {
    var id: String { series.id }
    let series: Series
    let episodeID: String
    let episodeIndex: Int
    let position: Double
    let duration: Double
    let completed: Bool
    let updatedAt: Date
    var label: String {
        let time = max(0, Int(position))
        return "第 \(episodeIndex + 1) 集 · \(completed ? "已看完" : String(format: "%02d:%02d", time / 60, time % 60))"
    }
}
struct FollowRecord: Codable, Identifiable {
    var id: String { series.id }
    let series: Series
    var knownEpisodes: Int
    var updatedAt: Date
}
struct SavedLibrary: Codable {
    var schema = 2
    var favorites: [Series] = []
    var history: [WatchRecord] = []
    var following: [FollowRecord] = []
    enum CodingKeys: String, CodingKey { case schema, favorites, history, following }

    init() {}

    /// 兼容 v1 片单：缺少 following 时按空列表读取，并在下次保存时升级为 v2。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let version = try container.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        guard (1...2).contains(version) else { throw CocoaError(.fileReadCorruptFile) }
        schema = 2
        favorites = try container.decodeIfPresent([Series].self, forKey: .favorites) ?? []
        history = try container.decodeIfPresent([WatchRecord].self, forKey: .history) ?? []
        following = try container.decodeIfPresent([FollowRecord].self, forKey: .following) ?? []
    }
}

@MainActor final class LocalLibrary: ObservableObject {
    @Published private(set) var contents = SavedLibrary()
    @Published private(set) var error: String?
    private let file: URL
    private var writable = true
    private let writeQueue = DispatchQueue(label: "com.hongguotv.mac.library-write", qos: .utility)
    private var dirty = false
    private var flushTask: Task<Void, Never>?
    private var lastPersist = Date.distantPast
    /// 播放进度每 5 秒只更新内存；落盘最多每 15 秒一次，并在切集、暂停和退出时立即刷新。
    private let persistInterval: TimeInterval = 15

    init(file: URL? = nil) {
        self.file = file ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("HongguoTVMac/library.json")
        if FileManager.default.fileExists(atPath: self.file.path) {
            do {
                let data = try Data(contentsOf: self.file)
                guard data.count <= 8 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
                let saved = try JSONDecoder().decode(SavedLibrary.self, from: data)
                guard (1...2).contains(saved.schema) else { throw CocoaError(.fileReadCorruptFile) }
                contents = saved
            } catch {
                writable = false
                self.error = "本机记录读取失败，已保留原文件；请备份后检查。"
            }
        }
    }

    var hasPendingWrite: Bool { dirty }

    func record(_ value: WatchRecord) {
        guard value.position.isFinite, value.duration.isFinite, value.position >= 0,
              value.duration >= 0, value.episodeIndex >= 0, !value.episodeID.isEmpty else { return }
        contents.history.removeAll { $0.id == value.id }
        contents.history.insert(value, at: 0)
        contents.history = Array(contents.history.prefix(500))
        markDirty()
    }
    func toggleFavorite(_ series: Series) {
        if contents.favorites.contains(where: { $0.id == series.id }) { contents.favorites.removeAll { $0.id == series.id } }
        else { contents.favorites.insert(series, at: 0); contents.favorites = Array(contents.favorites.prefix(2000)) }
        markDirty()
    }
    func removeHistory(_ id: String) { contents.history.removeAll { $0.id == id }; markDirty() }
    func favorite(_ id: String) -> Bool { contents.favorites.contains { $0.id == id } }
    func history(_ id: String) -> WatchRecord? { contents.history.first { $0.id == id } }

    func follow(_ series: Series, knownEpisodes: Int) {
        guard !contents.following.contains(where: { $0.id == series.id }) else { return }
        contents.following.insert(FollowRecord(series: series, knownEpisodes: max(0, knownEpisodes), updatedAt: Date()), at: 0)
        contents.following = Array(contents.following.prefix(100))
        markDirty()
    }
    func unfollow(_ id: String) { contents.following.removeAll { $0.id == id }; markDirty() }
    func isFollowing(_ id: String) -> Bool { contents.following.contains { $0.id == id } }
    func followRecord(_ id: String) -> FollowRecord? { contents.following.first { $0.id == id } }
    func acknowledge(_ id: String, episodes: Int) {
        guard let index = contents.following.firstIndex(where: { $0.id == id }),
              episodes > contents.following[index].knownEpisodes else { return }
        contents.following[index].knownEpisodes = episodes
        contents.following[index].updatedAt = Date()
        markDirty()
    }

    /// 立即把内存中的改动交给后台写入，调用方不用等待磁盘。
    func flush() {
        flushTask?.cancel()
        flushTask = nil
        persist()
    }

    /// 同步落盘：切集、退出应用和需要立刻读回文件的场景使用。
    func flushSync() {
        flushTask?.cancel()
        flushTask = nil
        persist(sync: true)
        writeQueue.sync {}
    }

    private func markDirty() {
        dirty = true
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard writable, flushTask == nil else { return }
        let wait = max(0, persistInterval - Date().timeIntervalSince(lastPersist))
        flushTask = Task { [weak self] in
            if wait > 0 {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
            guard !Task.isCancelled, let self else { return }
            self.flushTask = nil
            self.persist()
        }
    }

    private func persist(sync: Bool = false) {
        guard writable, dirty else { return }
        let data: Data
        do {
            data = try JSONEncoder().encode(contents)
        } catch {
            self.error = "本机记录保存失败，请检查磁盘空间。"
            return
        }
        dirty = false
        lastPersist = Date()
        error = nil
        let destination = file
        let queue = writeQueue
        let write: @Sendable () -> Void = { [self] in
            do {
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: destination, options: .atomic)
            } catch {
                Task { @MainActor in self.error = "本机记录保存失败，请检查磁盘空间。" }
            }
        }
        if sync { queue.sync(execute: write) } else { queue.async(execute: write) }
    }
}