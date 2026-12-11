// SPDX-License-Identifier: GPL-3.0-only
import AVFoundation
import Foundation

/// 实验性 AVAssetResourceLoader 桥：AVPlayer 通过自定义 scheme 请求 Range，
/// 这里再向辅助服务要解密后的字节。默认关闭，需加密样本对比后再启用。
final class DecryptResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    private let remoteURL: URL
    private let total: Int64
    let queue = DispatchQueue(label: "io.github.guoyingtv.decrypt-loader")
    private lazy var session = URLSession(configuration: .ephemeral)

    init(remoteURL: URL, total: Int64) {
        self.remoteURL = remoteURL
        self.total = max(0, total)
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitFor loadingRequest: AVAssetResourceLoadingRequest,
    ) -> Bool {
        if let info = loadingRequest.contentInformationRequest {
            info.contentType = "video/mp4"
            info.contentLength = total
            info.isByteRangeAccessSupported = true
        }
        guard let dataRequest = loadingRequest.dataRequest else {
            loadingRequest.finishLoading()
            return true
        }

        let start = max(0, dataRequest.requestedOffset)
        let requested = dataRequest.requestsAllDataToEndOfResource
            ? max(0, total - start)
            : Int64(min(dataRequest.requestedLength, Int.max))
        let end = min(total - 1, start + max(0, requested) - 1)
        guard start < total, end >= start else {
            loadingRequest.finishLoading()
            return true
        }

        var request = URLRequest(url: remoteURL)
        request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        session.dataTask(with: request) { data, _, error in
            if let error {
                loadingRequest.finishLoading(with: error)
                return
            }
            guard let data, !data.isEmpty else {
                loadingRequest.finishLoading(
                    with: NSError(
                        domain: "DecryptResourceLoader",
                        code: -1,
                        userInfo: [NSLocalizedDescriptionKey: "空播放数据"],
                    ),
                )
                return
            }
            dataRequest.respond(with: data)
            loadingRequest.finishLoading()
        }.resume()
        return true
    }
}