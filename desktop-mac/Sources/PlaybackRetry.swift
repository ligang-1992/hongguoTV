// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// 清晰度降级策略：播放失败时只向下尝试，避免在相同档位反复重试。
enum QualityFallback {
    static let ladder = [1080, 720, 480]

    /// 返回比当前档位更低、且仍可用的一档；已是最低档时返回 nil。
    static func next(after current: Int) -> Int? {
        ladder.filter { $0 < current }.max()
    }

    /// 断网、超时、主动取消等网络类错误重试低清晰度没有意义，直接交给界面提示。
    static func shouldRetry(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return true }
        switch urlError.code {
        case .cancelled, .timedOut, .notConnectedToInternet, .networkConnectionLost,
             .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return false
        default:
            return true
        }
    }
}