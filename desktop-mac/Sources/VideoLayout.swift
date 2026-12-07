// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// 播放容器比例：横版维持既有 16:9 观感，竖版按视频真实宽高比（常见 9:16）显示。
/// 尺寸未知（加载中或解析失败）时回退 16:9，避免布局在准备阶段来回跳动。
enum VideoLayout {
    static let widescreen: CGFloat = 16.0 / 9.0

    static func isPortrait(width: CGFloat, height: CGFloat) -> Bool {
        width > 0 && height > width
    }

    static func aspectRatio(width: CGFloat, height: CGFloat) -> CGFloat {
        guard width > 0, height > 0 else { return widescreen }
        return isPortrait(width: width, height: height) ? width / height : widescreen
    }

    /// 竖屏容器在窗口中的最大高度：按可用高度取 62%，再夹在 480~720 之间。
    /// 大屏上让竖版画面更饱满，小屏或窗口较矮时保底留够可视区域，避免撑破两栏布局。
    static func portraitMaxHeight(availableHeight: CGFloat) -> CGFloat {
        guard availableHeight.isFinite, availableHeight > 0 else { return 560 }
        return min(720, max(480, availableHeight * 0.62))
    }
}

/// 播放器底色：竖屏画面两侧留白较多，用中间略亮的柔和渐变弱化死黑；横版仍保持纯黑。
struct VideoSurfaceBackground: View {
    var portrait: Bool
    var body: some View {
        if portrait {
            LinearGradient(colors: [.black, Color.white.opacity(0.08), .black], startPoint: .leading, endPoint: .trailing)
        } else {
            Color.black
        }
    }
}
