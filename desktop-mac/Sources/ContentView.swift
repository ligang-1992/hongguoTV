// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit

struct ContentView: View {
    @ObservedObject var model: Model
    @ObservedObject var library: LocalLibrary
    @ObservedObject var updates: MacUpdates
    @ObservedObject var searchHistory: SearchHistory
    @State private var confirmInstall = false
    init(model: Model) {
        self.model = model
        library = model.library
        updates = model.updates
        searchHistory = model.searchHistory
    }
    private var items: [Series] {
        switch model.section {
        case "收藏": return library.contents.favorites
        case "历史": return library.contents.history.map(\.series)
        case "追更": return library.contents.following.map(\.series)
        case "找剧", "榜单", "推荐": return model.catalogRows
        case "账户": return model.cloudRows.map(\.series)
        default: return model.rows
        }
    }
    var body: some View {
        NavigationSplitView {
            List(selection: Binding<String?>(get: { model.navigation }, set: { if let value = $0 { model.navigate(value) } })) {
                Section("发现") { ForEach(discoveryNavigation) { Label($0.title, systemImage: $0.icon).tag($0.title) } }
                Section("本机片单") {
                    ForEach(localNavigation) { item in
                        if item.title == "追更" && model.followUpdateCount > 0 {
                            Label(item.title, systemImage: item.icon).tag(item.title).badge(model.followUpdateCount)
                        } else {
                            Label(item.title, systemImage: item.icon).tag(item.title)
                        }
                    }
                }
                Section("红果账号") { ForEach(accountNavigation) { Label($0.title, systemImage: $0.icon).tag($0.title) } }
                Section { Label("Mac 更新", systemImage: "arrow.down.circle").tag("更新") }
            }.listStyle(.sidebar).disabled(model.busy)
                .navigationTitle("红果")
                .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            VStack(spacing: 0) {
                if model.section == "首页" && (model.preview || !model.showDetail) {
                    HomeFeedView(model: model, library: library)
                } else if model.section == "我的" {
                    MyAccountView(model: model, library: library)
                } else if model.showDetail, let detail = model.detail {
                    EpisodeView(model: model, library: library, detail: detail)
                } else if model.section == "登录" {
                    VStack(alignment: .leading, spacing: 24) {
                        Text("红果账号").font(.largeTitle.bold())
                        Text("扫码登录后，可查看账号片单和同步正式观看进度。登录态保存在 Mac 钥匙串。")
                            .foregroundStyle(.secondary)
                        AccountPanel(model: model)
                        Spacer()
                    }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if model.section == "更新" {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Mac 更新").font(.largeTitle.bold())
                        Text(updates.status).foregroundStyle(.secondary)
                        Button("检查 Mac 更新") { updates.check() }.disabled(updates.busy)
                        if updates.downloaded != nil {
                            Button("安装并重启") { confirmInstall = true }.disabled(updates.busy)
                            Button("在访达中显示") { updates.revealDownload() }
                        } else if updates.available != nil {
                            Button("下载并校验更新包") { updates.download() }.disabled(updates.busy)
                        }
                        if updates.busy { ProgressView().controlSize(.small) }
                        Divider().padding(.vertical, 8)
                        Text("诊断日志").font(.headline)
                        Text(Diagnostics.shared.fileURL.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        Text("记录辅助服务与播放失败信息，不含账号凭据；反馈问题时可复制给开发者。")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("复制诊断信息") { model.copyDiagnostics() }
                        Spacer()
                    }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else { libraryView }
                Divider()
                HStack(spacing: 10) {
                    if model.busy || model.playbackBusy || model.cloudLoading { ProgressView().controlSize(.small) }
                    Text(library.error ?? model.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    Spacer()
                    if let account = model.account { Label(account.nickname ?? "已登录", systemImage: "person.crop.circle").font(.caption).foregroundStyle(.secondary) }
                }.padding(.horizontal, 20).padding(.vertical, 10)
            }.navigationTitle(model.showDetail ? (model.detail?.series.title ?? "播放") : model.navigation)
                .toolbar {
                    if model.showDetail {
                        ToolbarItem(placement: .navigation) {
                            Button { model.backToLibrary() } label: { Label("返回片单", systemImage: "chevron.left") }
                        }
                    } else if model.detail != nil {
                        ToolbarItem { Button("返回播放") { model.showDetail = true } }
                    }
                }
                .searchable(text: $model.query, placement: .toolbar, prompt: "搜索全部剧集")
                .onSubmit(of: .search) { model.search() }
                .sheet(isPresented: $model.showComments) {
                    VStack(spacing: 0) {
                        HStack { Spacer(); Button("关闭") { model.showComments = false } }.padding(12)
                        CommentsPanel(model: model, comments: model.comments, thread: model.commentThread)
                    }.frame(width: 540, height: 680)
                }
        }.task {
            while model.busy && !Task.isCancelled { try? await Task.sleep(nanoseconds: 100_000_000) }
            if !Task.isCancelled && model.navigation == "搜索" && model.rows.isEmpty { model.navigate("首页") }
        }.frame(minWidth: 1000, minHeight: 720).tint(.orange).preferredColorScheme(model.preferredScheme)
            .alert("安装 Mac 更新", isPresented: $confirmInstall) {
                Button("取消", role: .cancel) {}
                Button("退出并安装") { updates.install() }
            } message: {
                Text("应用会退出，替换完成后自动重启；安装失败会保留当前版本。")
            }
    }
    private var libraryView: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.navigation).font(.largeTitle.bold())
                    Text(model.section == "追更" ? "\(items.count) 部追更 · \(model.followUpdateCount) 部有更新" : model.section == "账户" ? "红果账号片单 · 本机记录独立保留" : "\(items.count) 部剧").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if model.section == "账户", model.account != nil {
                    Button { model.loadCloud() } label: { Label("刷新", systemImage: "arrow.clockwise") }.disabled(model.cloudLoading)
                }
                if model.section == "推荐" { Button("换一批") { model.loadCatalog(refresh: true) }.disabled(model.busy) }
                if model.section == "追更" {
                    Button { model.refreshFollows(force: true) } label: {
                        Label(model.followChecking ? "检查中…" : "检查更新", systemImage: "arrow.clockwise")
                    }.disabled(model.followChecking)
                }
            }
            filters
            if model.section == "追更", !model.followMessage.isEmpty {
                Text(model.followMessage).font(.caption).foregroundStyle(.secondary)
            }
            if model.section == "账户", model.account == nil {
                emptyState("登录后查看账户片单", symbol: "person.crop.circle", detail: "账户历史、收藏与预约会随登录账号切换。") {
                    Button("扫码登录") { model.navigate("账户登录") }
                }
            } else if model.section == "账户", model.cloudLoading {
                VStack(spacing: 16) { ProgressView(); Text("正在读取\(model.cloudType)…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.section == "账户", let error = model.cloudError {
                emptyState("账户片单读取失败", symbol: "exclamationmark.arrow.triangle.2.circlepath", detail: error) {
                    Button("重新读取") { model.loadCloud() }
                }
            } else if items.isEmpty {
                emptyState(emptyTitle, symbol: model.section == "搜索" ? "magnifyingglass" : "rectangle.stack", detail: model.section == "搜索" ? "在窗口右上角输入剧名，按回车搜索。" : model.section == "追更" ? "在播放页点铃铛加入追更，有新集时会在这里显示。" : "可刷新账号片单，或浏览找剧与排行榜。") {
                    if model.section == "搜索" { recentSearches }
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 155, maximum: 230), spacing: 20)], alignment: .leading, spacing: 24) {
                        ForEach(items) { series in card(series) }
                    }.padding(.top, 4)
                    if model.section == "搜索" && model.hasMore { Button("加载更多") { model.search(more: true) }.disabled(model.busy).padding() }
                    if ["找剧", "推荐"].contains(model.section) && model.catalogMore { Button("加载更多") { model.loadCatalog(more: true) }.disabled(model.busy).padding() }
                }
            }
        }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var emptyTitle: String {
        switch model.section {
        case "账户": return model.cloudLoadedKey == nil ? "准备读取账户片单" : "账号暂无此类记录"
        case "收藏": return "还没有本机收藏"
        case "历史": return "还没有本机观看记录"
        case "搜索": return model.query.isEmpty ? "找一部想看的剧" : "暂无搜索结果"
        case "追更": return "还没有追更作品"
        default: return model.busy ? "正在加载…" : "暂无内容"
        }
    }
    @ViewBuilder private var filters: some View {
        HStack(spacing: 20) {
            if model.section == "找剧" || model.section == "推荐" {
                Picker("类型", selection: $model.category) {
                    if model.section == "推荐" { Text("综合推荐").tag("ALL") }
                    Text("漫剧").tag("COMIC"); Text("真人剧").tag("REAL")
                    if model.section == "找剧" { Text("AI 剧").tag("AI") }
                }.frame(width: 200).disabled(model.busy).onChange(of: model.category) { _ in model.topic = ""; model.loadCatalog() }
            }
            if model.section == "榜单" {
                Picker("热播榜", selection: $model.board) {
                    Text("综合").tag("ALL"); Text("漫剧").tag("COMIC"); Text("真人剧").tag("REAL"); Text("AI 剧").tag("AI")
                }.frame(width: 200).disabled(model.busy).onChange(of: model.board) { _ in model.topic = ""; model.loadCatalog() }
            }
            if model.section == "找剧" || model.section == "榜单" {
                Picker("题材", selection: $model.topic) {
                    Text("全部题材").tag(""); ForEach(model.topics) { Text($0.label).tag($0.id) }
                }.frame(width: 220).disabled(model.busy).onChange(of: model.topic) { _ in model.loadCatalog() }
            }
            Spacer(minLength: 0)
        }
    }
    private func card(_ series: Series) -> some View {
        let cloud = model.section == "账户" ? model.cloudRows.first(where: { $0.id == series.id }) : nil
        return Button {
            if cloud?.online == false { model.message = "该剧待上线，暂时无法播放" }
            else { model.open(series, trial: model.section == "推荐") }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                RemoteImage(url: URL(string: series.cover), maxPixel: 480)
                    .frame(height: 225).frame(maxWidth: .infinity).clipped().cornerRadius(10)
                Text(series.title).font(.headline).lineLimit(2).frame(height: 40, alignment: .topLeading)
                Text(series.badge).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                // 统一预留元数据区域，避免有的卡片有账号进度/发布时间、有的没有，导致同一行高度不一致。
                VStack(alignment: .leading, spacing: 6) {
                    if let cloud, let index = cloud.episodeIndex { Text("账号看到第 \(index + 1) 集").font(.caption).foregroundStyle(.orange) }
                    else if let record = library.history(series.id) { Text(record.label).font(.caption).foregroundStyle(.orange) }
                    if let publish = cloud?.publishText { Text(publish).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    if model.section == "追更", let record = library.followRecord(series.id) {
                        if let latest = model.followUpdates[series.id], latest > record.knownEpisodes {
                            Text("更新至第 \(latest) 集").font(.caption).foregroundStyle(.orange)
                        } else {
                            Text("已追至第 \(record.knownEpisodes) 集").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if model.section == "榜单", let rank = model.rankPositions[series.id] {
                        Text([rank.rank.map { "第 \($0) 名" } ?? "", rank.heat].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.orange)
                    }
                }.frame(height: 52, alignment: .topLeading)
            }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 360, alignment: .top).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(model.busy).accessibilityLabel(series.title)
            .contextMenu {
                Button(library.favorite(series.id) ? "取消本机收藏" : "加入本机收藏") { library.toggleFavorite(series) }
                if model.section == "追更" {
                    Button("标记已读") { model.acknowledgeFollow(series.id) }
                    Button("取消追更") { model.unfollow(series.id) }
                }
                if model.account?.loggedIn == true {
                    Button("加入账户收藏") { model.cloudFavorite(series, add: true) }
                    if model.section == "账户" && model.cloudType == "账户收藏" { Button("取消账户收藏") { model.cloudFavorite(series, add: false) } }
                }
                if model.section == "历史" { Button("删除本机观看记录") { library.removeHistory(series.id) } }
            }
    }
    private var recentSearches: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("最近搜索").font(.headline)
                Spacer()
                Button("清除") { searchHistory.clear() }.buttonStyle(.link)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(searchHistory.queries, id: \.self) { item in
                    HStack(spacing: 6) {
                        Button { model.query = item; model.search() } label: {
                            Label(item, systemImage: "clock").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }.buttonStyle(.bordered).disabled(model.busy)
                        Button { searchHistory.remove(item) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).help("删除这条搜索记录")
                    }
                }
            }
        }.frame(maxWidth: 560)
    }
    private func emptyState<Actions: View>(_ title: String, symbol: String, detail: String, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 16) {
            Image(systemName: symbol).font(.system(size: 42)).foregroundStyle(.orange)
            Text(title).font(.title2.bold())
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460)
            actions()
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 播放失败提示与手动重试；自动降级尝试期间由状态栏提示，不显示该横幅。
struct PlaybackFailureBanner: View {
    @ObservedObject var model: Model
    var body: some View {
        if let failure = model.playbackFailure {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(failure).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
                Button("重试") { model.retryPlayback() }.controlSize(.small).disabled(model.playbackBusy)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        }
    }
}

struct EpisodeView: View {
    @ObservedObject var model: Model
    @ObservedObject var library: LocalLibrary
    let detail: Detail
    @State private var page = 0
    private var episodeCount: Int { detail.episodes.count }
    private var displayPage: Int { EpisodeRange.clampedPage(page, count: episodeCount) }
    private var pageStart: Int { EpisodeRange.start(displayPage) }
    private var pageEnd: Int { EpisodeRange.end(displayPage, count: episodeCount) }
    /// 分页时固定按一页格数排版（末组补占位），只有单组时按实际集数，保证各组高度一致。
    private var gridCellCount: Int { EpisodeRange.cellCount(displayPage, count: episodeCount) }
    /// 只切换当前显示的集数区间，不做任何滚动。
    /// 播放器与选集同处一个 ScrollView，滚动会让播放器跟着位移。
    private func goToPage(_ target: Int) {
        let clamped = EpisodeRange.clampedPage(target, count: episodeCount)
        guard clamped != displayPage else { return }
        page = clamped
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                Text(detail.series.title).font(.title.bold()).textSelection(.enabled)
                Spacer()
                if model.preview {
                    Button("上一部") { model.moveRecommendation(-1) }.disabled(model.busy)
                    Button("下一部") { model.moveRecommendation(1) }.disabled(model.busy)
                    Button("观看全集") { model.watchFull() }.disabled(model.playbackBusy)
                } else if let episode = model.episode {
                    Button("下一集") { model.play(episode + 1) }.disabled(model.playbackBusy || episode + 1 >= detail.episodes.count)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 12) {
                        // 播放器与工具栏贴在一起，工具栏只保留图标，尽量少占高度。
                        VStack(spacing: 4) {
                            Group {
                                if model.miniPlayer {
                                    MiniPlayerPlaceholder(model: model)
                                } else {
                                    PlayerLayerView(player: model.player, model: model).overlay { DanmakuOverlay(model: model, danmaku: model.danmaku, settings: model.danmakuSettings) }
                                }
                            }
                                // 播放器容器按视频比例收紧，避免外层再撑满后把画面留在圆角内侧。
                                .aspectRatio(model.videoAspectRatio, contentMode: .fit)
                                .frame(maxHeight: model.videoIsPortrait ? model.portraitMaxHeight : nil)
                                .background(VideoSurfaceBackground(portrait: model.videoIsPortrait))
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
                                .overlay(alignment: .bottom) {
                                    if !model.miniPlayer { PlayerControlsOverlay(model: model) }
                                }
                                // 外层只负责占满列宽，不再把背景撑到画面之外。
                                .frame(maxWidth: .infinity)
                            HStack(spacing: 6) {
                                Button { model.resume() } label: {
                                    Image(systemName: "play.circle")
                                }.help(model.resumeLabel).disabled(model.playbackBusy)
                                DanmakuControl(danmaku: model.danmaku, settings: model.danmakuSettings, compact: true)
                                Menu {
                                    Button(library.favorite(detail.series.id) ? "取消本机收藏" : "加入本机收藏") { library.toggleFavorite(detail.series) }
                                    if model.account?.loggedIn == true { Button("加入账户收藏") { model.cloudFavorite(detail.series, add: true) } }
                                } label: {
                                    Image(systemName: library.favorite(detail.series.id) ? "heart.fill" : "heart")
                                }.menuIndicator(.hidden).help("收藏")
                                Button { model.toggleFollow(detail) } label: {
                                    Image(systemName: library.isFollowing(detail.series.id) ? "bell.fill" : "bell")
                                }.help(library.isFollowing(detail.series.id) ? "取消追更" : "加入追更")
                                Button { model.toggleMiniPlayer() } label: {
                                    Image(systemName: "rectangle.compress.vertical")
                                }.help("迷你播放器")
                                Spacer(minLength: 0)
                                Menu {
                                    ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { speed in Button("\(speed, specifier: "%g")×") { model.changeSpeed(speed) } }
                                } label: {
                                    Image(systemName: "speedometer")
                                }.menuIndicator(.hidden).help("倍速 \(model.speed, specifier: "%g")×")
                                Menu {
                                    ForEach([480, 720, 1080], id: \.self) { quality in Button("\(quality)P") { model.changeQuality(quality) } }
                                } label: {
                                    Image(systemName: "video")
                                }.menuIndicator(.hidden).help("清晰度 \(model.quality)P").disabled(model.playbackBusy)
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.mini)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(Color.black.opacity(0.16), in: Capsule())
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        PlaybackFailureBanner(model: model)
                        CommentsPanel(model: model, comments: model.comments, thread: model.commentThread, compact: true, embedded: true)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.05)))
                    }.frame(maxWidth: .infinity, alignment: .top)
                    VStack(alignment: .leading, spacing: 16) {
                        Text(detail.series.description).foregroundStyle(.secondary).textSelection(.enabled)
                        HStack {
                            Text("\(model.preview ? "首集试播 · 选集进入正式观看" : "选集") · 共 \(episodeCount) 集").font(.headline)
                            Spacer()
                            Toggle("自动下一集", isOn: $model.autoNext).controlSize(.small).onChange(of: model.autoNext) { UserDefaults.standard.set($0, forKey: "autoNext") }
                        }
                        if episodeCount > EpisodeRange.size {
                            HStack(spacing: 6) {
                                Button("‹ 上一组") { goToPage(displayPage - 1) }.disabled(displayPage <= 0 || model.busy)
                                Spacer(minLength: 0)
                                Text(EpisodeRange.label(displayPage, count: episodeCount)).font(.caption).foregroundStyle(.secondary)
                                Spacer(minLength: 0)
                                Button("下一组 ›") { goToPage(displayPage + 1) }.disabled(!EpisodeRange.hasNext(displayPage, count: episodeCount) || model.busy)
                            }.controlSize(.small)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.fixed(42), spacing: 6), count: 5), spacing: 8) {
                            ForEach(0..<gridCellCount, id: \.self) { offset in
                                if pageStart + offset < pageEnd {
                                    Button { model.play(pageStart + offset) } label: {
                                        Text("\(pageStart + offset + 1)").font(.body).frame(width: 34, height: 22)
                                    }.buttonStyle(.bordered)
                                        .tint(model.episode == pageStart + offset ? .orange : .gray).disabled(model.playbackBusy)
                                } else {
                                    // 末组不足一页时补透明占位，保持选集高度稳定，避免翻页时外层滚动位置跳动。
                                    Color.clear.frame(width: 34, height: 22)
                                }
                            }
                        }
                        if !model.related.isEmpty {
                            Text("相关作品").font(.headline).padding(.top, 4)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 18) {
                                ForEach(model.related) { work in
                                    Button { if work.upcoming { model.reserve(work) } else { model.open(work.series) } } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Color.clear.aspectRatio(3.0 / 4.0, contentMode: .fit).frame(maxWidth: .infinity)
                                                .overlay {
                                                    RemoteImage(url: URL(string: work.series.cover), maxPixel: 360)
                                                }
                                                .clipped().cornerRadius(10)
                                            Text(work.series.title).font(.headline).lineLimit(2).frame(maxWidth: .infinity, minHeight: 40, alignment: .topLeading)
                                            Text(work.upcoming ? "待上线 · 预约" : work.season).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).padding(.bottom, 2)
                                    }.buttonStyle(.plain)
                                    .disabled(model.busy || (work.upcoming && model.account?.loggedIn != true))
                                }
                            }
                        } else if !model.relatedMessage.isEmpty { Text(model.relatedMessage).font(.caption).foregroundStyle(.secondary) }
                    }.frame(width: 258, alignment: .topLeading)
                }.padding(.trailing, 12).frame(maxWidth: .infinity, alignment: .top).id("episodeTop")
                }.frame(maxHeight: .infinity)
                .onAppear { DispatchQueue.main.async { proxy.scrollTo("episodeTop", anchor: .top) } }
            }
        }.padding(24)
            .onAppear { page = EpisodeRange.page(of: model.episode ?? 0) }
            .onChange(of: model.episode) { value in
                if let value { page = EpisodeRange.page(of: value) }
            }
            .onChange(of: detail.series.id) { _ in
                page = EpisodeRange.page(of: model.episode ?? 0)
            }
    }
}
