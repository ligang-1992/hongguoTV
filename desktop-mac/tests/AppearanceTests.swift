// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit

@main struct AppearanceTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: "appearance")
        defer { if let previous { defaults.set(previous, forKey: "appearance") } else { defaults.removeObject(forKey: "appearance") } }

        defaults.removeObject(forKey: "appearance")
        let model = Model(resourcesURL: nil, library: LocalLibrary(file: directory.appendingPathComponent("library.json")), restoreSession: false, bridgeURL: URL(string: "http://127.0.0.1:9/test/"))
        defer { model.shutdown() }
        assert(model.appearance == "dark", "默认必须为深色，保持原有观感")
        assert(model.preferredScheme == .dark, "深色映射为 .dark")
        print("默认深色映射: PASS")

        model.appearance = "light"
        assert(model.preferredScheme == .light, "浅色映射为 .light")
        assert(defaults.string(forKey: "appearance") == "light", "浅色偏好必须持久化")
        print("浅色映射与持久化: PASS")

        model.appearance = "system"
        assert(model.preferredScheme == nil, "跟随系统映射为 nil（让 SwiftUI 继承系统外观）")
        assert(defaults.string(forKey: "appearance") == "system", "跟随系统偏好必须持久化")
        print("跟随系统映射与持久化: PASS")

        // 重启后应读回持久化值
        let restored = Model(resourcesURL: nil, library: LocalLibrary(file: directory.appendingPathComponent("library.json")), restoreSession: false, bridgeURL: URL(string: "http://127.0.0.1:9/test/"))
        defer { restored.shutdown() }
        assert(restored.appearance == "system", "重新启动必须读回持久化的外观偏好")
        print("外观偏好重启恢复: PASS")

        print("外观主题切换测试全部通过")
    }
}
