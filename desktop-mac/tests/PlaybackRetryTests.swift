// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main struct PlaybackRetryTests {
    static func main() {
        assert(QualityFallback.next(after: 1080) == 720)
        assert(QualityFallback.next(after: 720) == 480)
        assert(QualityFallback.next(after: 480) == nil, "No downgrade below the lowest quality")
        assert(QualityFallback.next(after: 900) == 720, "Unknown quality falls back to the next lower step")
        assert(QualityFallback.next(after: 0) == nil)

        assert(QualityFallback.shouldRetry(URLError(.cannotDecodeContentData)))
        assert(QualityFallback.shouldRetry(NSError(domain: "Hongguo", code: 1)))
        assert(!QualityFallback.shouldRetry(URLError(.timedOut)))
        assert(!QualityFallback.shouldRetry(URLError(.notConnectedToInternet)))
        assert(!QualityFallback.shouldRetry(URLError(.cancelled)))
        print("Quality fallback ladder and retry eligibility: PASS")
    }
}