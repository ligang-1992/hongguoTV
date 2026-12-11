// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main struct DanmakuTests {
    @MainActor static func main() async throws {
        func page(_ series: String, _ episode: String, _ start: Int, _ end: Int) -> TimedCommentPage {
            TimedCommentPage(seriesID: series, episodeID: episode, startMS: start, nextMS: min(start + 30000, end), items: [TimedComment(id: "test", text: "时间轴弹幕", timeMS: start + 1000)])
        }
        let store = MacDanmaku { series, episode, start, end in
            if episode == "slow" { try? await Task.sleep(nanoseconds: 180_000_000) }
            if episode == "error" { throw URLError(.timedOut) }
            return page(series, episode == "wrong" ? "other" : episode, start, end)
        }
        let original = UserDefaults.standard.object(forKey: "danmakuEnabled")
        defer { UserDefaults.standard.set(original, forKey: "danmakuEnabled") }
        store.enabled = true
        func update(_ episode: String, time: Double = 2) { store.update(series: "123456", episode: episode, time: time, duration: 90) }
        func wait() async throws { for _ in 0..<100 { if !store.loading { return }; try await Task.sleep(nanoseconds: 10_000_000) }; fatalError("Timed out") }
        update("234567"); try await wait()
        assert(store.visible(at: 0).isEmpty && store.visible(at: 2).count == 1 && store.visible(at: 9).count == 1 && store.visible(at: 11).isEmpty)
        update("slow"); update("new"); try await wait(); try await Task.sleep(nanoseconds: 250_000_000)
        assert(store.pages[0]?.episodeID == "new")
        update("wrong"); try await wait(); assert(store.error != nil && store.pages.isEmpty)
        update("error"); try await wait(); assert(store.error != nil)
        store.retry(); update("234567", time: 32); try await wait(); assert(store.pages[30000] != nil)
        store.enabled = false; assert(store.pages.isEmpty && store.visible(at: 32).isEmpty)
        store.clear(); assert(!store.loading && store.error == nil)
        // 可见区间改为二分定位后，边界必须与“开始时间 + 滚动时长”一致。
        assert(MacDanmaku.window(starts: [], at: 1000) == 0..<0)
        let starts = [0, 1000, 1000, 5000, 20000]
        assert(MacDanmaku.window(starts: starts, at: 9999) == 0..<4)
        assert(MacDanmaku.window(starts: starts, at: 11000) == 3..<4)
        assert(MacDanmaku.window(starts: starts, at: 20000) == 4..<5)
        assert(MacDanmaku.window(starts: starts, at: 20001) == 4..<5)
        assert(MacDanmaku.window(starts: starts, at: 30000) == 5..<5)
        assert(MacDanmaku.window(starts: starts, at: 500, travel: 0) == 0..<0)
        guard let texture = DanmakuTextureCache.shared.texture(for: "测试弹幕", fontSize: 22) else { fatalError("弹幕纹理预渲染失败") }
        assert(texture.size.width > 0 && texture.size.height > 0 && texture.scale == 2)
        assert(DanmakuTextureCache.shared.texture(for: "   ") == nil)
        guard let small = DanmakuTextureCache.shared.texture(for: "测试弹幕", fontSize: 18),
              let large = DanmakuTextureCache.shared.texture(for: "测试弹幕", fontSize: 26) else { fatalError("字号纹理失败") }
        assert(large.size.width > small.size.width, "字号变化需要生成不同宽度的纹理")

        // 屏蔽词、行数与滚动速度直接改变轨道排布。
        let layoutStore = MacDanmaku { series, episode, start, end in
            TimedCommentPage(seriesID: series, episodeID: episode, startMS: start, nextMS: min(start + 30000, end), items: [
                TimedComment(id: "blocked", text: "这里有剧透内容", timeMS: start + 1000),
                TimedComment(id: "normal", text: "正常弹幕", timeMS: start + 1000),
                TimedComment(id: "later", text: "后面正常", timeMS: start + 11000)
            ])
        }
        layoutStore.enabled = true
        layoutStore.layout = DanmakuLayout(speed: 10, lanes: 2, blocked: ["剧透"])
        layoutStore.update(series: "s", episode: "e", time: 2, duration: 90)
        for _ in 0..<100 {
            if !layoutStore.loading { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let early = layoutStore.visible(at: 2)
        assert(early.count == 1 && early.first?.item.text == "正常弹幕", "屏蔽词命中的弹幕不应进入轨道")
        assert(early.allSatisfy { $0.lane < 2 }, "行数限制必须生效")
        assert(layoutStore.visible(at: 11.5).contains { $0.item.text == "后面正常" })
        layoutStore.layout = DanmakuLayout(speed: 15, lanes: 2, blocked: [])
        assert(layoutStore.layout.travelMS == 15000)
        assert(layoutStore.visible(at: 13).contains { $0.item.text == "正常弹幕" }, "放慢速度后弹幕停留更久")
        assert(!layoutStore.visible(at: 17).contains { $0.item.text == "正常弹幕" })
        print("Timed-comment identity, seek windows, stale requests, retry and disable cleanup: PASS")
        print("Danmaku binary-search window and pre-rendered texture: PASS")
    }
}
