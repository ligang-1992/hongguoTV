// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit
import AppKit

@MainActor final class Model: ObservableObject {
    @Published var query = ""
    @Published var rows: [Series] = []
    @Published var detail: Detail?
    @Published var busy = true
    /// 只串行化会替换播放器的操作（切集、切清晰度、试播切换），不被目录/搜索加载阻塞。
    @Published var playbackBusy = false
    @Published var message = "正在启动…"
    @Published var episode: Int?
    @Published var hasMore = false
    /// 画中画开始时隐藏主窗口里的弹幕叠加层，避免盖在占位画面上。
    @Published var pictureInPicture = false
    let player = AVPlayer()
    private let sleepBlocker = SleepBlocker()
    private var nowPlaying: NowPlayingCenter?
    private var timeControlObservation: NSKeyValueObservation?
    @Published var showComments = false
    lazy var comments = MacComments { [weak self] series, episode in
        guard let self else { throw URLError(.cancelled) }
        return try await self.request("comments", ["series": series, "episode": episode])
    }
    lazy var commentThread = MacCommentThread { [weak self] series, episode, cursor in
        guard let self else { throw URLError(.cancelled) }
        return try await self.request("comment-page", ["series": series, "episode": episode, "cursor": cursor])
    }
    lazy var danmaku = MacDanmaku { [weak self] series, episode, start, duration in
        guard let self else { throw URLError(.cancelled) }
        return try await self.request("danmaku", ["series": series, "episode": episode, "start": String(start), "duration": String(duration)])
    }
    lazy var fullscreenPlayback = FullscreenPlayback(player: player, model: self)
    let library: LocalLibrary
    let searchHistory: SearchHistory
    let danmakuSettings: DanmakuSettings
    let updates = MacUpdates()
    @Published var section = "搜索"
    @Published var navigation = "搜索"
    @Published var showDetail = false
    @Published var catalogRows: [Series] = []
    @Published var rankPositions: [String: MacRank] = [:]
    @Published var category = "COMIC"
    @Published var topic = ""
    @Published var topics: [Topic] = []
    @Published var board = "COMIC"
    @Published var catalogMore = false
    @Published var related: [RelatedEntry] = []
    @Published var relatedMessage = ""
    @Published var account: AccountResult?
    @Published var accountMessage = "登录后可查看账号片单和同步进度"
    @Published var accountBusy = false
    @Published var qrImage: NSImage?
    @Published var cloudType = "账户历史"
    @Published var cloudRows: [CloudEntry] = []
    @Published var cloudLoading = false
    @Published var cloudError: String?
    @Published var cloudLoadedKey: String?
    var cloudTask: Task<Void, Never>?
    var cloudRequestID = UUID()
    var accountGeneration = 0
    var pendingLoginID: String?
    var loginTask: Task<Void, Never>?
    var uploadTask: Task<Void, Never>?
    var lastUpload = Date.distantPast
    var catalogPage = 1
    var catalogKind = ""
    var relatedTask: Task<Void, Never>?
    /// 当前清晰度播放失败后的降级状态：activeQuality 只影响本次播放，不改用户偏好。
    private var activeQuality: Int?
    private var fallbackAttempts = 0
    private var pendingFallback: (index: Int, position: Double, trial: Bool)?
    @Published private(set) var playbackFailure: String?
    @Published var speed: Float = UserDefaults.standard.object(forKey: "playbackSpeed") as? Float ?? 1
    @Published var quality: Int = UserDefaults.standard.object(forKey: "playbackQuality") as? Int ?? 1080
    @Published var autoNext = UserDefaults.standard.object(forKey: "autoNext") as? Bool ?? true
    /// 追更提醒：键为剧集 ID，值为检测到的最新集数；只在内存与本机偏好中保存。
    @Published var followUpdates: [String: Int] = {
        let raw = UserDefaults.standard.dictionary(forKey: "followUpdates") ?? [:]
        return raw.reduce(into: [String: Int]()) { result, pair in
            if let number = pair.value as? NSNumber { result[pair.key] = number.intValue }
            else if let value = pair.value as? Int { result[pair.key] = value }
        }
    }()
    @Published var followChecking = false
    @Published var followMessage = ""
    var followTask: Task<Void, Never>?
    var followCheckedAt: Date? = UserDefaults.standard.object(forKey: "followCheckedAt") as? Date
    @Published private(set) var muted = PlaybackPreferences.muted()
    @Published var volume = PlaybackPreferences.volume()
    @Published var miniPlayer = false
    /// 播放器时间控制状态，用于迷你播放器等非 AVPlayerView 控件刷新按钮。
    @Published var playing = false
    private var firstFrameObserver: Any?
    private var resourceLoaderDelegate: DecryptResourceLoader?
    private var volumeObservation: NSKeyValueObservation?
    private var muteObservation: NSKeyValueObservation?
    lazy var miniPlayerController = MiniPlayerController()
    // 外观偏好：system 跟随系统、dark 深色、light 浅色，默认深色保持原有观感
    @Published var appearance: String = UserDefaults.standard.string(forKey: "appearance") ?? "dark" {
        didSet { UserDefaults.standard.set(appearance, forKey: "appearance") }
    }
    var preferredScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "dark": return .dark
        default: return nil // nil 表示跟随系统
        }
    }
    @Published var actualQuality = ""
    // 播放器上报的真实画面尺寸（AVPlayerItem.presentationSize），用于横竖版容器自适应
    @Published var videoSize: CGSize = .zero
    private var videoSizeObservation: NSKeyValueObservation?
    /// 横版维持 16:9，竖版按真实宽高比（如 9:16）；尺寸未知时回退 16:9。
    var videoAspectRatio: CGFloat {
        VideoLayout.aspectRatio(width: videoSize.width, height: videoSize.height)
    }
    var videoIsPortrait: Bool {
        VideoLayout.isPortrait(width: videoSize.width, height: videoSize.height)
    }
    /// 竖屏容器最大高度：按主屏幕可用高度计算，窗口变化时重新求值。
    var portraitMaxHeight: CGFloat {
        VideoLayout.portraitMaxHeight(availableHeight: NSScreen.main?.visibleFrame.height ?? 900)
    }
    private var activeSeries: Series?
    private var activeEpisodeID: String?
    private var activeEpisodeIndex: Int?
    private var progressObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var pendingNext = false
    var stopping = false
    @Published var preview = false
    private var activeTrial = false
    private var pendingTrial = false
    private var pendingResume = false
    var pendingHomeSeries: Series?
    var homeWarmTask: Task<Void, Never>?
    var homeWarmDetail: Detail?
    var homeWarmQuality: Int?
    var homeGeneration = UUID()
    private var warmNextTask: Task<Void, Never>?
    private var warmCurrentTask: Task<Void, Never>?
    @Published var homeCategory = "ALL"
    private var cloudResume: (Int, Double)?
    private var helper: Process?
    private var input: Pipe?
    private var helperOutput: Pipe?
    private var helperError: Pipe?
    private var base: URL?
    private var page = 1
    private var searched = ""
    private var action: Task<Void, Never>?
    private var playbackAction: Task<Void, Never>?
    private var playerObservation: NSKeyValueObservation?
    private let requestSession: URLSession

    init(resourcesURL: URL? = Bundle.main.resourceURL, library: LocalLibrary? = nil, restoreSession: Bool = true, bridgeURL: URL? = nil, session: URLSession = .shared, searchHistory: SearchHistory? = nil, danmakuSettings: DanmakuSettings? = nil) {
        self.base = bridgeURL; self.requestSession = session
        self.library = library ?? LocalLibrary()
        self.searchHistory = searchHistory ?? SearchHistory()
        self.danmakuSettings = danmakuSettings ?? DanmakuSettings()
        player.volume = volume
        player.isMuted = PlaybackPreferences.muted()
        volumeObservation = player.observe(\.volume, options: [.new]) { [weak self] player, _ in
            UserDefaults.standard.set(player.volume, forKey: "playerVolume")
            Task { @MainActor [weak self] in self?.volume = player.volume }
        }
        muteObservation = player.observe(\.isMuted, options: [.new]) { [weak self] player, _ in
            UserDefaults.standard.set(player.isMuted, forKey: "playerMuted")
            Task { @MainActor [weak self] in self?.muted = player.isMuted }
        }
        playerObservation = player.observe(\.currentItem?.status, options: [.new]) { [weak self] player, _ in
            guard let item = player.currentItem, item.status == .failed || item.status == .readyToPlay else { return }
            let failed = item.status == .failed
            Task { @MainActor [weak self] in
                guard let self, self.player.currentItem === item else { return }
                if failed { self.handlePlaybackFailure() }
                else {
                    self.fallbackAttempts = 0
                    self.playbackFailure = nil
                    let size = item.presentationSize
                    if size.width > 0, size.height > 0, size != self.videoSize {
                        self.videoSize = size
                    }
                    self.tuneBuffer(item)
                }
            }
        }
        // 画面尺寸在视频加载完成后才可用；宽高就绪后驱动容器按真实宽高比调整。
        videoSizeObservation = player.observe(\.currentItem?.presentationSize, options: [.new, .initial]) { [weak self] player, _ in
            let size = player.currentItem?.presentationSize ?? .zero
            Task { @MainActor [weak self] in self?.videoSize = size }
        }
        progressObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 5, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.saveProgress()
                self?.refreshNowPlaying()
            }
        }
        // 播放/暂停/缓冲切换时更新系统「正在播放」和防休眠状态。
        timeControlObservation = player.observe(\.timeControlStatus, options: [.new, .initial]) { [weak self] player, _ in
            let status = player.timeControlStatus
            Task { @MainActor [weak self] in self?.handleTimeControl(status) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            guard let item = note.object as? AVPlayerItem else { return }
            Task { @MainActor [weak self] in
                guard let self, item === self.player.currentItem else { return }
                self.saveProgress(completed: true)
                if !self.activeTrial && self.autoNext, let index = self.episode, let detail = self.detail, index + 1 < detail.episodes.count {
                    if self.playbackBusy { self.pendingNext = true } else { self.play(index + 1) }
                } else { self.message = "本集播放结束" }
            }
        }
        Task { await start(resources: resourcesURL, restoreSession: restoreSession) }
    }
    private func start(resources: URL?, restoreSession: Bool) async {
        defer { busy = false }
        if base != nil { return }
        guard let resources else { return }
        Diagnostics.shared.info("应用启动，准备辅助服务")
        let process = Process()
        process.executableURL = resources.appendingPathComponent("runtime/bin/java")
        process.arguments = ["--add-modules", "jdk.httpserver", "-cp", resources.appendingPathComponent("lib/*").path, "com.hongguotv.desktop.MainKt"]
        let output = Pipe(), input = Pipe(), errorOutput = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = errorOutput
        self.input = input
        self.helperOutput = output
        self.helperError = errorOutput
        captureHelper(errorOutput, level: .warn)
        process.terminationHandler = { [weak self] finished in
            Diagnostics.shared.warn("辅助服务退出 status=\(finished.terminationStatus)")
            Task { @MainActor [weak self] in
                guard let self, !self.stopping, self.base != nil else { return }
                self.message = "播放辅助服务已退出，请重新打开应用。"
            }
        }
        do {
            try process.run()
            helper = process
            let line: String = try await Task.detached {
                var data = Data()
                while data.count < 1024 {
                    let byte = try output.fileHandleForReading.read(upToCount: 1) ?? Data()
                    if byte.isEmpty || byte.first == 10 { break }
                    data.append(byte)
                }
                return String(decoding: data, as: UTF8.self)
            }.value
            guard let url = URL(string: line), url.host == "127.0.0.1", url.scheme == "http" else {
                throw URLError(.cannotConnectToHost)
            }
            base = url
            captureHelper(output, level: .info)
            message = "输入剧名，开始找剧"
            Diagnostics.shared.info("辅助服务已就绪")
            if restoreSession { Task { await restoreAccount() } }
            if !self.library.contents.following.isEmpty { Task { self.refreshFollows() } }
        } catch {
            Diagnostics.shared.error("辅助服务启动失败 \(error.localizedDescription)")
            message = "客户端启动失败，请重新打开应用。"
            shutdown()
        }
    }
    /// 持续排空辅助进程输出，写入本机日志；管道不排空会让子进程阻塞。
    private func captureHelper(_ pipe: Pipe, level: Diagnostics.Level) {
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            Diagnostics.shared.write("helper: \(clean)", level: level)
        }
    }
    func request<T: Decodable>(_ path: String, _ parameters: [String: String], body: [String: Any]? = nil) async throws -> T {
        guard let base else { throw URLError(.cannotConnectToHost) }
        var url = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        url.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: url.url!)
        request.timeoutInterval = 90
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await requestSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else {
            Diagnostics.shared.warn("请求失败 \(path) status=\(status)")
            throw NSError(domain: "Hongguo", code: 1, userInfo: [NSLocalizedDescriptionKey: (try? JSONDecoder().decode(BridgeError.self, from: data).error) ?? "请求失败，请重试。"])
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
    func perform(_ body: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        action = Task {
            defer {
                busy = false
                if let next = pendingHomeSeries, !stopping { pendingHomeSeries = nil; open(next, trial: true) }
                else if pendingTrial && !stopping { pendingTrial = false; play(0, trial: true) }
                else if pendingResume && !stopping { pendingResume = false; resume() }
            }
            do { try await body() }
            catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }

    /// 播放器操作使用独立队列：目录、搜索或评论加载时仍能切集和换清晰度。
    private func performPlayback(_ body: @escaping @MainActor () async throws -> Void) {
        guard !playbackBusy, !stopping else { return }
        playbackBusy = true
        playbackAction = Task {
            defer {
                playbackBusy = false
                playbackAction = nil
                if !stopping {
                    if let retry = pendingFallback {
                        pendingFallback = nil
                        play(retry.index, position: retry.position, autoplay: true, trial: retry.trial)
                    } else if pendingNext {
                        pendingNext = false
                        if let episode { play(episode + 1) }
                    }
                }
            }
            do { try await body() }
            catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }
    func search(more: Bool = false) {
        let keyword = more ? searched : query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty, keyword.count <= 80 else { message = "请输入 1～80 字的剧名"; return }
        if !more { searchHistory.add(keyword) }
        perform {
            let next = more ? self.page + 1 : 1
            self.message = "正在搜索…"
            let result: SearchResult = try await self.request("search", ["q": keyword, "page": String(next)])
            if more {
                let existing = Set(self.rows.map(\.id))
                self.rows += result.items.filter { !existing.contains($0.id) }
            } else { self.rows = result.items }
            if self.showDetail { self.saveProgress(); self.player.pause() }
            self.section = "搜索"
            self.navigation = "搜索"
            self.showDetail = false
            self.searched = keyword; self.page = next; self.hasMore = result.hasMore
            self.message = self.rows.isEmpty ? "没有找到相关剧集" : "已加载 \(self.rows.count) 部剧"
        }
    }
    func open(_ series: Series, trial: Bool = false) {
        guard !playbackBusy else { message = "正在切换剧集，请稍候再试"; return }
        perform {
            self.comments.clear(); self.commentThread.clear(); self.danmaku.clear()
            self.message = "正在读取剧集…"
            let detail: Detail
            if trial, let cached = self.homeWarmDetail, cached.series.id == series.id, self.homeWarmQuality == self.quality { detail = cached }
            else { detail = try await self.request("detail", ["id": series.id]) }
            self.saveProgress()
            self.library.flush()
            self.warmNextTask?.cancel(); self.warmNextTask = nil
            self.warmCurrentTask?.cancel(); self.warmCurrentTask = nil
            self.activeQuality = nil; self.fallbackAttempts = 0; self.playbackFailure = nil
            self.player.pause(); self.player.replaceCurrentItem(with: nil)
            self.videoSize = .zero
            self.activeSeries = nil; self.activeEpisodeID = nil; self.activeEpisodeIndex = nil
            self.pendingNext = false
            self.detail = detail; self.showDetail = true; self.episode = nil; self.preview = trial; self.pendingTrial = trial; self.pendingResume = !trial
            if self.followUpdates[series.id] != nil { self.acknowledgeFollow(series.id) }
            if self.section == "账户" && self.cloudType == "账户历史", let cloud = self.cloudRows.first(where: { $0.id == series.id }), let id = cloud.episodeID, let index = detail.episodes.firstIndex(of: id) {
                self.cloudResume = (index, cloud.position ?? 0)
            } else { self.cloudResume = nil }
            self.related = []; self.relatedMessage = "正在读取相关作品…"
            self.relatedTask?.cancel()
            self.relatedTask = Task {
                do {
                    let result: RelatedResult = try await self.request("related", ["id": detail.series.id])
                    if !Task.isCancelled && self.detail?.series.id == detail.series.id { self.related = result.items; self.relatedMessage = result.items.isEmpty ? "暂无相关作品" : "" }
                } catch { if !Task.isCancelled { self.relatedMessage = "相关作品暂时无法加载" } }
            }
            self.message = "选择集数开始播放 · 共 \(detail.episodes.count) 集"
            self.warmCurrentEpisode(detail)
        }
    }

    /// 详情页打开就预热续播/第一集，把播放接口和解密头从点击路径移到浏览阶段。
    private func warmCurrentEpisode(_ detail: Detail) {
        warmCurrentTask?.cancel()
        guard !detail.episodes.isEmpty else { return }
        var target = 0
        if let saved = library.history(detail.series.id),
           let index = detail.episodes.firstIndex(of: saved.episodeID) {
            target = saved.completed && index + 1 < detail.episodes.count ? index + 1 : index
        }
        let id = detail.episodes[target]
        let series = detail.series.id
        let selected = activeQuality ?? quality
        warmCurrentTask = Task {
            do {
                try await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled, self.detail?.series.id == series else { return }
                let _: OperationResult = try await self.request("warm-episode", ["id": id, "quality": String(selected)])
                Diagnostics.shared.info("已预热当前集 \(selected)P")
            } catch {
                // 预热失败不影响正式播放。
            }
        }
    }
    func play(_ index: Int, position: Double = 0, autoplay: Bool = true, trial: Bool = false) {
        guard let detail, detail.episodes.indices.contains(index) else { return }
        let preferred = activeQuality ?? quality
        let requestStarted = Date()
        performPlayback {
            self.saveProgress()
            self.library.flush()
            self.playbackFailure = nil
            self.message = "正在准备第 \(index + 1) 集…"
            var attempt = preferred
            var result: PlayResult?
            while true {
                do {
                    result = try await self.request("play", ["id": detail.episodes[index], "quality": String(attempt)])
                    break
                } catch {
                    // 只对清晰度/资源相关错误降级；断网、超时和主动取消直接交给界面提示。
                    guard !Task.isCancelled, QualityFallback.shouldRetry(error),
                          let lower = QualityFallback.next(after: attempt) else { throw error }
                    attempt = lower
                    self.activeQuality = lower
                    self.fallbackAttempts += 1
                    self.message = "当前清晰度不可用，正在尝试 \(lower)P…"
                }
            }
            guard let result else { return }
            guard !Task.isCancelled else { return }
            guard let url = URL(string: result.url) else { throw URLError(.badURL) }
            let isDirect = result.direct == true && PlaybackCoordinator.shared.shouldDirect(url: url, hasKey: false)
            guard isDirect || url.host == "127.0.0.1" else { throw URLError(.badURL) }
            self.player.pause()
            self.danmaku.clear()
            self.videoSize = .zero
            let item: AVPlayerItem
            let asset: AVURLAsset
            if !isDirect,
               let total = result.total,
               total > 0,
               UserDefaults.standard.bool(forKey: "macResourceLoader"),
               let customURL = URL(string: "guoying-decrypt://video/\(UUID().uuidString)") {
                let loader = DecryptResourceLoader(remoteURL: url, total: total)
                asset = AVURLAsset(url: customURL, options: ["AVURLAssetUsesNoPersistentCacheKey": true])
                asset.resourceLoader.setDelegate(loader, queue: loader.queue)
                self.resourceLoaderDelegate = loader
                Diagnostics.shared.info("实验启用 AVAssetResourceLoader 解密桥")
            } else {
                self.resourceLoaderDelegate = nil
                asset = self.playbackAsset(url: url, headers: result.headers)
            }
            item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 3
            self.player.automaticallyWaitsToMinimizeStalling = false
            self.player.replaceCurrentItem(with: item)
            self.observeFirstFrame(since: requestStarted)
            Diagnostics.shared.info("播放地址就绪 \(Int(Date().timeIntervalSince(requestStarted) * 1000))ms\(result.direct == true ? "（直连）" : "")")
            if let prepareMs = result.prepareMs { Diagnostics.shared.info("辅助服务准备 \(prepareMs)ms") }
            self.activeSeries = detail.series; self.activeEpisodeID = detail.episodes[index]; self.activeEpisodeIndex = index
            self.activeTrial = trial; self.preview = trial
            self.episode = index; self.actualQuality = result.quality
            if position.isFinite && position > 0 {
                _ = await self.player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            if autoplay { self.player.playImmediately(atRate: self.speed) }
            self.saveProgress()
            self.message = "第 \(index + 1) 集 · \(result.quality)"
            self.refreshNowPlaying()
            if trial && self.section == "首页" { self.warmNextHome() }
            self.warmNextEpisode()
        }
    }

    /// 参考 MyDouyin：短/小视频尽快起播，长视频或 4K 再扩大缓冲等待网络。
    private func tuneBuffer(_ item: AVPlayerItem) {
        PlaybackCoordinator.shared.apply(to: item, player: player)
    }

    private func playbackAsset(url: URL, headers: [String: String]?) -> AVURLAsset {
        var options: [String: Any] = ["AVURLAssetUsesNoPersistentCacheKey": true]
        if let headers, !headers.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = headers
        }
        return AVURLAsset(url: url, options: options)
    }

    private func observeFirstFrame(since started: Date) {
        if let firstFrameObserver { player.removeTimeObserver(firstFrameObserver); self.firstFrameObserver = nil }
        firstFrameObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] time in
            guard time.seconds > 0 else { return }
            Task { @MainActor [weak self] in self?.finishFirstFrame(since: started) }
        }
    }

    private func finishFirstFrame(since started: Date) {
        if let observer = firstFrameObserver { player.removeTimeObserver(observer); firstFrameObserver = nil }
        Diagnostics.shared.info("首帧 \(Int(Date().timeIntervalSince(started) * 1000))ms")
    }

    /// 播放开始后延迟预取下一集开头；只占一个辅助服务缓存槽，失败不影响当前播放。
    private func warmNextEpisode() {
        warmNextTask?.cancel()
        warmNextTask = nil
        guard !preview, let detail, let index = episode, index + 1 < detail.episodes.count else { return }
        let next = detail.episodes[index + 1]
        let selected = activeQuality ?? quality
        let series = detail.series.id
        warmNextTask = Task {
            do {
                try await Task.sleep(nanoseconds: 800_000_000)
                guard !Task.isCancelled, self.detail?.series.id == series, self.episode == index else { return }
                let _: OperationResult = try await self.request("warm-episode", ["id": next, "quality": String(selected)])
                Diagnostics.shared.info("已预取下一集 \(selected)P")
            } catch {
                // 预取是可选优化，失败时保留当前播放的缓冲。
            }
        }
    }

    /// 播放器解码失败时按 1080 → 720 → 480 自动降级，仍失败再提示手动重试。
    private func handlePlaybackFailure() {
        guard !stopping, let detail, let index = episode, detail.episodes.indices.contains(index) else { return }
        let failed = activeQuality ?? quality
        Diagnostics.shared.warn("播放失败 series=\(detail.series.id) episode=\(index + 1) quality=\(failed) \(playerErrorDescription())")
        guard fallbackAttempts < QualityFallback.ladder.count - 1, let lower = QualityFallback.next(after: failed) else {
            let text = "此视频暂时无法播放，请尝试其他集数或稍后重试。"
            playbackFailure = text
            message = text
            return
        }
        fallbackAttempts += 1
        activeQuality = lower
        let now = CMTimeGetSeconds(player.currentTime())
        let position = now.isFinite && now > 0 ? now : 0
        message = "当前清晰度无法播放，正在尝试 \(lower)P…"
        if busy { pendingFallback = (index, position, activeTrial) }
        else { play(index, position: position, trial: activeTrial) }
    }

    func retryPlayback() {
        guard let index = episode else { return }
        playbackFailure = nil
        fallbackAttempts = 0
        let now = CMTimeGetSeconds(player.currentTime())
        play(index, position: now.isFinite && now > 0 ? now : 0, trial: activeTrial)
    }

    private func playerErrorDescription() -> String {
        guard let error = player.currentItem?.error as NSError? else { return "no-error" }
        return "\(error.domain)#\(error.code)"
    }
    func watchFull() {
        preview = false; activeTrial = false; saveProgress(); library.flush()
        let current = player.currentTime().seconds, duration = player.currentItem?.duration.seconds ?? 0
        if duration.isFinite && duration > 0 && current >= duration - 0.5 { play(episode ?? 0) }
        else if player.currentItem != nil { player.playImmediately(atRate: speed) }
        message = "已进入正式观看，可选择集数"
    }
    func moveRecommendation(_ delta: Int) {
        guard !busy, let id = detail?.series.id, let index = catalogRows.firstIndex(where: { $0.id == id }) else { return }
        if catalogRows.indices.contains(index + delta) { open(catalogRows[index + delta], trial: true) }
        else if delta > 0 && section == "首页" && catalogMore { loadHome(more: true) }
        else { message = "当前批次已到边界，可以换一批" }
    }
    /// 全屏快捷键切集；试播态不走这里，由上下键切换相关作品。
    func skipEpisode(_ delta: Int) {
        guard !preview, let detail, let index = episode else { return }
        let target = index + delta
        guard detail.episodes.indices.contains(target) else {
            message = delta < 0 ? "已经是第 1 集" : "已经是最后一集"
            return
        }
        guard !playbackBusy else {
            message = "正在切换剧集，请稍候再试"
            return
        }
        play(target)
    }

    /// 播放页与全屏滑杆共用；更新系统「正在播放」进度。
    func seekPlayback(to seconds: Double) {
        guard seconds.isFinite, player.currentItem != nil else { return }
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
        refreshNowPlaying()
    }

    private func handleTimeControl(_ status: AVPlayer.TimeControlStatus) {
        // 缓冲时仍算作播放意图，避免系统在等待时休眠。
        playing = status != .paused && player.currentItem != nil
        sleepBlocker.setActive(status != .paused && player.currentItem != nil)
        refreshNowPlaying()
    }

    /// 把当前剧集和进度同步到 macOS 控制中心与媒体键；不包含账号和地址。
    func refreshNowPlaying() {
        guard let series = activeSeries, let index = activeEpisodeIndex, let item = player.currentItem else {
            nowPlaying?.update(nil)
            return
        }
        let duration = item.duration.seconds
        let elapsed = player.currentTime().seconds
        let total = detail?.episodes.count ?? 0
        let rate = player.rate
        let label = activeTrial ? "首集试播" : "第 \(index + 1) 集" + (total > 0 ? " / \(total) 集" : "")
        if nowPlaying == nil {
            nowPlaying = NowPlayingCenter { [weak self] command in self?.handleRemote(command) }
        }
        nowPlaying?.update(NowPlayingCenter.Info(
            title: series.title,
            artist: "\(label) · 果映TV",
            duration: duration.isFinite && duration > 0 ? duration : 0,
            elapsed: elapsed.isFinite && elapsed > 0 ? elapsed : 0,
            rate: rate > 0 ? Double(rate) : 0,
            canSkipNext: !preview && total > 0 && index + 1 < total,
            canSkipPrevious: !preview && index > 0
        ))
    }

    private func handleRemote(_ command: NowPlayingCenter.Command) {
        switch command {
        case .play:
            if player.rate == 0, player.currentItem != nil { player.playImmediately(atRate: speed) }
        case .pause:
            player.pause()
        case .toggle:
            togglePlayback()
        case .next:
            skipEpisode(1)
        case .previous:
            skipEpisode(-1)
        case .seek(let position):
            seekPlayback(to: position)
        }
        refreshNowPlaying()
    }
    var resumeLabel: String {
        if let cloudResume { return "继续账号第 \(cloudResume.0 + 1) 集" }
        guard let detail, let saved = library.history(detail.series.id) else { return "从第 1 集播放" }
        let index = saved.completed && saved.episodeIndex + 1 < detail.episodes.count ? saved.episodeIndex + 1 : saved.episodeIndex
        return "继续第 \(index + 1) 集"
    }
    func resume() {
        guard let detail else { return }
        if let cloudResume { play(cloudResume.0, position: cloudResume.1); self.cloudResume = nil; return }
        guard let saved = library.history(detail.series.id), let index = detail.episodes.firstIndex(of: saved.episodeID) else { play(0); return }
        if saved.completed && index + 1 < detail.episodes.count { play(index + 1) }
        else { play(index, position: saved.completed ? 0 : saved.position) }
    }
    func saveProgress(completed: Bool = false) {
        guard !activeTrial, let series = activeSeries, let id = activeEpisodeID, let index = activeEpisodeIndex, player.currentItem != nil else { return }
        let position = CMTimeGetSeconds(player.currentTime()), duration = CMTimeGetSeconds(player.currentItem!.duration)
        guard position.isFinite else { return }
        let record = WatchRecord(series: series, episodeID: id, episodeIndex: index, position: max(0, position), duration: duration.isFinite ? max(0, duration) : 0, completed: completed || (duration.isFinite && duration > 0 && position >= duration - 0.5), updatedAt: Date())
        library.record(record)
        uploadProgress(record, count: detail?.episodes.count ?? 0)
    }
    func changeSpeed(_ value: Float) {
        guard [0.5, 0.75, 1, 1.25, 1.5, 2].contains(value) else { return }
        speed = value; UserDefaults.standard.set(value, forKey: "playbackSpeed")
        player.defaultRate = value
        if player.rate > 0 { player.rate = value }
        refreshNowPlaying()
    }
    func toggleMute() {
        player.isMuted.toggle()
        muted = player.isMuted
        refreshNowPlaying()
    }
    func setVolume(_ value: Float) {
        let clamped = min(1, max(0, value))
        volume = clamped
        player.volume = clamped
    }
    func changeQuality(_ value: Int) {
        guard QualityFallback.ladder.contains(value) else { return }
        quality = value; UserDefaults.standard.set(value, forKey: "playbackQuality")
        activeQuality = nil; fallbackAttempts = 0; playbackFailure = nil
        warmNextTask?.cancel(); warmNextTask = nil
        if let episode { play(episode, position: CMTimeGetSeconds(player.currentTime()), autoplay: player.rate > 0, trial: activeTrial) }
    }

    func shutdown() {
        comments.clear(); commentThread.clear(); danmaku.clear(); fullscreenPlayback.close(); homeWarmTask?.cancel(); homeWarmDetail = nil; pendingHomeSeries = nil
        if miniPlayer { miniPlayerController.close() }
        warmNextTask?.cancel(); warmNextTask = nil
        warmCurrentTask?.cancel(); warmCurrentTask = nil
        stopping = true; pendingNext = false; pendingTrial = false; pendingResume = false; pendingFallback = nil; relatedTask?.cancel(); loginTask?.cancel(); uploadTask?.cancel(); cloudTask?.cancel()
        playbackAction?.cancel(); playbackAction = nil; playbackBusy = false
        followTask?.cancel(); followTask = nil; followChecking = false
        saveProgress(); library.flushSync(); action?.cancel()
        Diagnostics.shared.info("应用退出")
        Diagnostics.shared.flush()
        if let progressObserver { player.removeTimeObserver(progressObserver); self.progressObserver = nil }
        if let firstFrameObserver { player.removeTimeObserver(firstFrameObserver); self.firstFrameObserver = nil }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver = nil }
        timeControlObservation?.invalidate(); timeControlObservation = nil
        volumeObservation?.invalidate(); volumeObservation = nil
        muteObservation?.invalidate(); muteObservation = nil
        sleepBlocker.setActive(false)
        pictureInPicture = false
        nowPlaying?.update(nil)
        videoSizeObservation?.invalidate(); videoSizeObservation = nil
        player.pause(); player.replaceCurrentItem(with: nil)
        helperOutput?.fileHandleForReading.readabilityHandler = nil
        helperError?.fileHandleForReading.readabilityHandler = nil
        helperOutput = nil
        helperError = nil
        try? input?.fileHandleForWriting.close()
        helper?.terminate()
        helper = nil
    }

    /// 复制版本、系统与最近日志到剪贴板，方便排查问题；不包含账号凭据。
    func copyDiagnostics() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Diagnostics.shared.summary(), forType: .string)
        message = "诊断信息已复制，可粘贴给开发者。"
    }
}
