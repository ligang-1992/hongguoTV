# 果映TV 播放栈落地方案

> 目标：在保留现有 Android TV / Mac 客户端的前提下，把播放能力收敛成可测试、可观测、可复用的共享层；先解决首帧和稳定性，再谈跨端统一。
>
> 本文是实施方案，不代表已经全部实现。阶段 0～2 优先，阶段 3～4 按实测结果推进。

## 落地状态（build 31）

- 阶段 0：TV 首帧指标已接入 shared `PlaybackMetric`；Mac 继续使用诊断日志，字段口径已对齐。
- 阶段 1：`kotlin-tv/shared` KMP 模块已建立，清晰度、缓冲、预热、错误和指标契约有 commonTest；TV、Mac 辅助服务和 Swift 已接入。
- 阶段 2：TV `DefaultLoadControl` 改由共享策略生成，HLS 增加 512 MB 缓存；Mac 新增 `PlaybackCoordinator` 并链接静态 `PlaybackShared.framework`。
- 阶段 3：已加入 `AVAssetResourceLoader` 实验实现（`macResourceLoader` 开关，默认关闭）；仍需用加密样本对比首帧、seek 和取消行为，通过后再切换。
- 阶段 4：播放网关/CDN 是可选层，当前未引入，避免在没有自有授权片源时增加一跳。

## 1. 现状判断

### 已有基础

- Android TV：Kotlin + Media3 ExoPlayer 1.11.1，已有 HLS / Progressive / 预加载管理器，`minSdk 23`。
- Mac：SwiftUI + AVPlayerLayer；Kotlin/JVM 辅助服务负责账号、播放地址、解密和本地 Range 代理。
- 共享代码：`kotlin-tv/core` 是 JVM 模块，同时被 TV 和 Mac 辅助服务依赖，包含内容接口、设备注册、签名、解密和播放源解析。
- 已完成的播放优化：详情页预热、AVPlayer 3/30 秒缓冲、代理流式读取、未加密 HTTPS 直连、匿名设备持久化。

### 主要问题

1. **共享层耦合 JVM**：`core` 依赖 OkHttp、BouncyCastle、org.json、jsoup，macOS 只能通过 JVM 子进程使用，启动、内存和调试成本高。
2. **播放策略分散**：TV 的 Media3 参数、Mac 的 AVPlayer 参数、辅助服务的预热槽各自维护，缺少统一的首帧/降级/缓存策略。
3. **播放源形态不统一**：HLS、Progressive MP4、加密 MP4 Range 代理并存，客户端难以统一缓存和预加载。
4. **可观测性不足**：已有诊断日志，但缺少统一的 `source_resolved / first_frame / rebuffer / exit` 事件和按端聚合。
5. **Mac 本地 HTTP 代理是兼容层**：能工作，但不是长期最优点；AVAssetResourceLoader 能否替代需要实验验证。

## 2. 目标架构

```text
Android TV                         macOS
Kotlin UI                          SwiftUI
   │                                  │
   ├── PlaybackCoordinator ───────────┤
   │      (共享策略)                  │
   │                                  ├── Shared.framework (KMP)
   │                                  │     ├── PlaybackPlan
   │                                  │     ├── QualityPolicy
   │                                  │     ├── PrewarmPolicy
   │                                  │     ├── PlaybackError
   │                                  │     └── Metrics contract
   │                                  │
   ├── Media3 ExoPlayer               ├── AVPlayer / AVPlayerLayer
   │     ├── HlsMediaSource           │     ├── Direct AVURLAsset
   │     ├── ProgressiveMediaSource   │     └── Decrypt bridge
   │     ├── CacheDataSource          │           ├── AVAssetResourceLoader (实验)
   │     └── PreloadManager           │           └── 本地 Range helper (兜底)
   │                                  │
   └───────────────┬──────────────────┘
                   │
           Playback Gateway (可选)
             ├── source resolver
             ├── signed URL / token
             ├── metadata cache
             └── circuit breaker
                   │
              CDN / 源站
```

### 架构原则

- **播放器必须原生**：TV 用 Media3，Apple 用 AVFoundation；不以跨端 UI 框架替代硬解、DRM、画中画和 TV 遥控能力。
- **共享“决策”，不共享“渲染”**：共享清晰度选择、预热、降级、错误分类、埋点协议；UI 和播放器实现留在各端。
- **Strangler 迁移**：不一次性重写 `core`；先抽纯 Kotlin 领域层，再按需迁移网络/加密。
- **兼容层可保留**：Mac 本地 HTTP 解密代理在 AVAssetResourceLoader 验证通过前不删除。
- **标准协议优先**：能拿到的片源优先 HLS/fMP4 + CDN；第三方加密 MP4 代理只作为兼容路径。

## 3. 工作流拆分

### A. 共享播放层（KMP）

新增 `kotlin-tv/shared` KMP 模块，先只包含纯逻辑，不依赖 JVM：

```text
shared/
  src/commonMain/kotlin/com/hongguotv/shared/playback/
    PlaybackModels.kt       # PlaybackSource, Rendition, PlaybackRequest
    QualityPolicy.kt        # 清晰度阶梯、能力过滤、降级顺序
    PrewarmPolicy.kt        # 当前集/下一集、TTL、槽位上限
    PlaybackErrors.kt       # 可重试/不可重试/清晰度降级/设备轮换
    PlaybackMetrics.kt      # 事件名与字段，不含账号和完整 URL
  src/commonTest/...        # 纯逻辑回归，不启动 Android/Mac
```

第一阶段只让 TV 和 Mac 的**新代码**依赖它，`core` 保持 JVM 实现；等逻辑稳定后，再让 `core` 实现 `shared` 的接口。

**接口草案：**

```kotlin
data class PlaybackRequest(
    val episodeId: String,
    val maxQuality: Int,
    val network: NetworkClass,
    val coldStart: Boolean,
)

data class PlaybackSource(
    val url: String,
    val kind: SourceKind,          // HLS / PROGRESSIVE / ENCRYPTED_RANGE
    val quality: Int,
    val headers: Map<String, String> = emptyMap(),
    val expiresAt: Long? = null,
    val nextEpisodeId: String? = null,
)

interface PlaybackPlanner {
    fun plan(request: PlaybackRequest, ladder: List<Rendition>): PlaybackPlan
    fun prewarmTargets(plan: PlaybackPlan): List<PrewarmTarget>
}
```

### B. Android TV 播放层

现状已经使用 Media3，不做“换播放器”的大改，重点是把参数和缓存收敛：

1. 统一 `PlaybackCoordinator`：从 `shared` 取 `PlaybackPlan`，再创建 Media3 媒体源。
2. 网络层统一为 `OkHttpDataSource.Factory`：
   - 复用连接池；
   - 设置连接/读取超时；
   - 对 5xx、超时、空响应做有限重试；
   - 失败上报 `PlaybackError`。
3. 缓存：
   - `CacheDataSource` + 512 MB 磁盘缓存（按设备存储可调）；
   - 只缓存当前集和下一集，切剧/退出时按 LRU 清理；
   - 加密流缓存解密后的分块或原始密文，二选一，不能重复加密存储。
4. 预加载：
   - 保留现有 `DefaultPreloadManager`；
   - 用 `shared.PrewarmPolicy` 决定当前集/下一集；
   - 预加载失败不影响当前播放。
5. 缓冲参数：
   - 短视频/低码率：较小 `minBufferMs`，优先首帧；
   - 长视频/4K：提高 `maxBufferMs`，降低弱网卡顿；
   - 参数由 `shared` 给出，TV/Mac 只做平台映射。
6. 兼容性：
   - 保留 H.264 优先、HEVC/VVC 不可硬解时降级；
   - API 23 和 API 26 都跑播放回归；
   - 不改变现有 `versionCode`/包名/更新源。

### C. macOS 播放层

分三步，避免一次性拆掉可用链路：

**C1. 共享模型接入**

- 生成 `Shared.framework`，Swift 用 `PlaybackSource`、`PlaybackPlan`、`PlaybackError` 替代手写 JSON 模型。
- `HongguoMac.swift` 只保留播放器状态和 UI 协调，播放源解析交给 `PlaybackCoordinator.swift`。
- 现有 Kotlin 辅助服务继续提供账号、签名和解密。

**C2. AVPlayer 策略统一**

- `AVURLAsset` 选项、3 秒/30 秒缓冲、`automaticallyWaitsToMinimizeStalling` 由 `PlaybackPlan` 驱动。
- 直接播放 HLS/明文 MP4；加密流继续走辅助服务 Range。
- 首帧、起播失败、rebuffer、切集耗时写入统一 metrics。

**C3. 去掉本地 HTTP 的实验（可选）**

- 用 `AVAssetResourceLoaderDelegate` + 自定义 scheme `guoying-decrypt://`：
  - 填充 `contentInformationRequest` 的 content type、length、byte range；
  - 按 `dataRequest.requestedOffset/length` 向解密桥请求数据；
  - 处理取消、并发 Range 和缓存。
- 验收标准：加密样本、拖动、切集、弱网、4K 均不劣于本地 HTTP；否则保留本地代理。
- 解密桥优先级：KMP/Swift 内嵌 > Kotlin helper > 本地 HTTP。

### D. 可选播放网关

只有满足以下条件才做自有网关，否则不要增加一跳：

- 需要统一签名/防盗链/限流；
- 需要缓存第三方元数据、降低源站抖动；
- 拿到内容授权，需要自建 CDN/HLS。

网关职责：

```text
GET /v1/playback/{episodeId}?quality=1080
  -> source resolver
  -> signed URL / headers
  -> expiresAt
  -> nextEpisodeId
  -> cache-control
```

技术要求：Go（或 Kotlin Ktor）、Redis 缓存、超时/熔断、结构化日志、无账号凭据落日志。自有片源再加 FFmpeg/Shaka + 对象存储 + CDN。

## 4. 阶段计划

### 阶段 0：基线与契约（约 1 周）

- 建立统一 metrics：`play_request`、`source_resolved`、`item_ready`、`first_frame`、`rebuffer`、`seek`、`exit`。
- 区分 cold/warm、480/720/1080、Wi-Fi/弱网、TV/Mac。
- 固化 `PlaybackSource` / `PlaybackError` / `PrewarmPolicy` 契约。
- 产出基线：首帧 p50/p90、起播成功率、10 秒内 rebuffer、峰值内存。

**验收：** 两端都能输出同一口径的首帧数据；没有基线不进入下一阶段。

### 阶段 1：KMP 纯逻辑层（1～2 周）

- 新建 `shared` 模块，迁移清晰度选择、降级、预热策略、错误分类。
- TV 新播放路径接入 `shared`；旧路径保留开关。
- Mac 先通过 Swift 模型接入，不改变播放链路。
- 单测覆盖：能力过滤、竖屏尺寸、降级顺序、预热槽 TTL、错误分类。

**验收：** `shared` 的 commonTest 在 JVM/Android/macOS 通过；TV 首帧和现有行为无回退。

### 阶段 2：TV 缓存与 Mac 协调器（2～3 周）

- TV 接入 `CacheDataSource`、统一网络层、预加载当前/下一集。
- Mac 拆出 `PlaybackCoordinator`，统一 AVPlayer 参数、首帧埋点、错误上报。
- 两端共用 `PlaybackPlan` 的缓冲/预热参数。
- 保持 Mac 辅助服务不变，只减少 UI 层重复逻辑。

**验收：** TV API 23/26 播放、切集、拖动、弱网回归通过；Mac 33 项本地回归通过；首帧不劣于基线。

### 阶段 3：Mac 解密链路实验（2～4 周）

- 做 `AVAssetResourceLoader` 原型，覆盖加密 MP4 的 Range、拖动和取消。
- 对比本地 HTTP 与 resource loader 的首帧、seek、内存、CPU。
- 通过则灰度；不通过则保留本地 HTTP，并把实验代码隔离在 feature flag 后。

**验收：** 同一批加密样本，resource loader 的 p90 首帧和 seek 不劣于现有链路，且无播放失败回归。

### 阶段 4：网关/CDN（按业务需要）

- 先做只读 metadata/source resolver 网关，观察源站抖动和签名失败率。
- 有授权片源时再接 HLS 打包、对象存储和 CDN。
- 没有授权和稳定源之前，不先投入转码集群。

## 5. 代码落点

| 现有位置 | 动作 |
|---|---|
| `kotlin-tv/core` | 保持 JVM；逐步实现 `shared` 接口，不一次性改签名/解密 |
| `kotlin-tv/app/MainActivity.kt` | 播放器创建、Media3 参数、网络层接入共享策略 |
| `kotlin-tv/app/FeedPlayback.kt` | 预加载和首页试播复用 `PrewarmPolicy` |
| `kotlin-tv/shared`（新增） | KMP 纯逻辑、错误、指标契约 |
| `desktop-mac/Sources/HongguoMac.swift` | 拆出 `PlaybackCoordinator`，保留 UI 状态 |
| `desktop-mac/Sources/Player*.swift` | AVPlayer/AVPlayerLayer 与 `PlaybackPlan` 对接 |
| `desktop-mac/backend/Main.kt` | 先保留 `/play`、`/video`；新增 `/range` 供 resource loader 实验 |
| `desktop-mac/tests` | 增加共享策略、解密桥、首帧状态回归 |
| `scripts/*` | 构建 KMP framework、Mac/Android 回归和打包 |

## 6. 验收指标

| 指标 | 目标 |
|---|---|
| 首帧 p50 / p90 | 阶段 0 先测基线；阶段 2 目标为 warm p90 明显低于 cold，且不低于现有 |
| 起播成功率 | 不低于现有；按错误码拆分 |
| 10 秒内 rebuffer | 不高于现有；弱网单独统计 |
| seek 恢复 | 不高于现有；加密流单独统计 |
| 内存 | 缓存上限可控，不因预加载无限增长 |
| 崩溃/ANR | 不增加；TV API 23/26 都覆盖 |
| Mac 包体 | KMP framework 不显著增加；jlink 运行时按需调整 |

## 7. 风险与决策门

| 风险 | 处理 |
|---|---|
| KMP 加密/签名与 JVM 不一致 | 阶段 1 不迁移；阶段 3 先做 Darwin crypto spike，不通过就保留 helper |
| AVAssetResourceLoader 兼容性差 | feature flag；不通过保留本地 HTTP |
| Media3 缓存与加密流冲突 | 先缓存密文，再解密；避免缓存明文 |
| 预加载抢带宽 | 只保留当前/下一集，TTL + 取消 |
| 网关增加首帧延迟 | 先直连/CDN；网关只做可选层 |
| 第三方源不稳定 | 超时、熔断、清晰度降级、错误分类；不把登录态写日志 |
| 版权/DRM | 有授权片源用 Widevine/FairPlay；不以自建代理替代 DRM |

## 8. 第一批可执行任务

1. 在 `shared` 建 `PlaybackSource`、`PlaybackError`、`PrewarmPolicy` 和 commonTest。
2. 把 TV 的清晰度选择/预加载参数从 `MainActivity` 抽到 `PlaybackCoordinator`，保持行为不变。
3. 把 Mac 的 `/play` 返回模型映射到 `PlaybackSource`，保留现有辅助服务。
4. 两端统一 `first_frame` 埋点字段，先产出 20 条冷/热样本。
5. 根据样本决定阶段 2 是否优先做 TV 缓存还是 Mac resource loader。

## 9. 明确不做

- 不把 TV UI 重写成 Flutter/React Native/Compose Multiplatform。
- 不在没有基线的情况下大改播放器。
- 不先自建转码/CDN 再找内容授权。
- 不把账号、手机号、验证码、签名 token 写进指标或日志。
- 不删除 Mac 本地解密代理，直到 resource loader 通过同等样本验收。