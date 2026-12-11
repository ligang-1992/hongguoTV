// SPDX-License-Identifier: GPL-3.0-only
import Foundation

final class FollowFixture: URLProtocol {
    static var counts: [String: Int] = [:]
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let id = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "id" })?.value ?? ""
        let count = Self.counts[id] ?? 0
        let episodes = (0..<count).map { "\"ep\($0)\"" }.joined(separator: ",")
        let payload = """
        {"series":{"id":"\(id)","title":"测试剧\(id)","cover":"","description":"","badge":""},"episodes":[\(episodes)]}
        """
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(payload.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct FollowTests {
    @MainActor static func main() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FollowFixture.self]
        let session = URLSession(configuration: configuration)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: directory)
            session.invalidateAndCancel()
        }
        let library = LocalLibrary(file: directory.appendingPathComponent("library.json"))
        let seriesA = Series(id: "a", title: "追更A", cover: "", description: "", badge: "全2集")
        let seriesB = Series(id: "b", title: "追更B", cover: "", description: "", badge: "全3集")
        library.follow(seriesA, knownEpisodes: 2)
        library.follow(seriesB, knownEpisodes: 3)
        FollowFixture.counts = ["a": 5, "b": 3]

        let model = Model(resourcesURL: nil, library: library, restoreSession: false,
                          bridgeURL: URL(string: "http://127.0.0.1:9/test/")!, session: session)
        defer { model.shutdown() }
        for _ in 0..<100 {
            if !model.busy { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        model.refreshFollows(force: true)
        for _ in 0..<300 {
            if !model.followChecking { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        assert(!model.followChecking, "追更检查必须结束")
        assert(model.followUpdates == ["a": 5], "只有集数增加的作品才显示更新")
        assert(model.followUpdateCount == 1)

        model.acknowledgeFollow("a")
        assert(model.followUpdates.isEmpty && model.followUpdateCount == 0)
        assert(library.followRecord("a")?.knownEpisodes == 5, "标记已读后基线应更新到最新集数")

        model.refreshFollows(force: true)
        for _ in 0..<300 {
            if !model.followChecking { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        assert(model.followUpdates.isEmpty, "已读后不应再次提示同一集数")

        model.unfollow("b")
        assert(!library.isFollowing("b") && model.followUpdateCount == 0)
        print("Follow update detection, acknowledgement and unfollow: PASS")
    }
}