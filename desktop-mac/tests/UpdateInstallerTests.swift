// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main struct UpdateInstallerTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let source = root.appendingPathComponent("果映TV.app")
        try fm.createDirectory(at: source.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        let info: [String: Any] = [
            "CFBundleIdentifier": "com.hongguotv.mac",
            "CFBundleVersion": "19",
            "CFBundleShortVersionString": "0.3.1"
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: source.appendingPathComponent("Contents/Info.plist"))
        try Data("new".utf8).write(to: source.appendingPathComponent("marker.txt"))
        let zip = root.appendingPathComponent("update.zip")
        try run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, zip.path])

        let manifest = MacManifest(schema: 1, bundleID: "com.hongguotv.mac", build: 19, version: "0.3.1",
                                   architecture: "arm64", minMacOS: 13, fileName: "果映TV-arm64-0.3.1-build19-test.zip",
                                   size: 1, sha256: String(repeating: "a", count: 64), notes: "")
        let work = root.appendingPathComponent("work")
        let staged = try UpdateInstaller.stage(zip: zip, manifest: manifest, workDirectory: work)
        assert(staged.lastPathComponent == "果映TV.app")
        assert(fm.fileExists(atPath: staged.appendingPathComponent("marker.txt").path))

        let newer = MacManifest(schema: 1, bundleID: "com.hongguotv.mac", build: 20, version: "0.3.1",
                                architecture: "arm64", minMacOS: 13, fileName: "果映TV-arm64-0.3.1-build20-test.zip",
                                size: 1, sha256: String(repeating: "a", count: 64), notes: "")
        do {
            _ = try UpdateInstaller.stage(zip: zip, manifest: newer, workDirectory: root.appendingPathComponent("work2"))
            assert(false, "build 低于清单时必须拒绝安装")
        } catch {}

        let destination = root.appendingPathComponent("Target.app")
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: destination.appendingPathComponent("marker.txt"))
        assert(UpdateInstaller.canInstall(to: destination))
        let newApp = root.appendingPathComponent(".Target.app.new-test")
        try fm.createDirectory(at: newApp, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: newApp.appendingPathComponent("marker.txt"))
        let backup = root.appendingPathComponent(".Target.app.old-test")
        let scriptWork = root.appendingPathComponent("script-work")
        try fm.createDirectory(at: scriptWork, withIntermediateDirectories: true)
        let script = scriptWork.appendingPathComponent("install.sh")
        try UpdateInstaller.scriptText.write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let sleeper = Process()
        sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleeper.arguments = ["0.5"]
        try sleeper.run()
        let prepared = UpdateInstaller.Prepared(app: newApp, backup: backup, script: script, work: scriptWork)
        try UpdateInstaller.launch(prepared, destination: destination, pid: sleeper.processIdentifier, skipOpen: true)
        sleeper.waitUntilExit()
        for _ in 0..<100 {
            if (try? String(contentsOf: destination.appendingPathComponent("marker.txt"), encoding: .utf8)) == "new" { break }
            Thread.sleep(forTimeInterval: 0.05)
        }
        assert((try? String(contentsOf: destination.appendingPathComponent("marker.txt"), encoding: .utf8)) == "new",
               "脚本应在旧进程退出后替换应用")
        assert(!fm.fileExists(atPath: backup.path), "成功后应删除备份")
        assert(!fm.fileExists(atPath: newApp.path), "新应用应已移动到目标位置")
        print("Update staging validation and replace script: PASS")
    }

    static func run(_ tool: String, _ args: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        assert(process.terminationStatus == 0)
    }
}