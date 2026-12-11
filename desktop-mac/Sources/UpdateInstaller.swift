// SPDX-License-Identifier: GPL-3.0-only
import Foundation

struct UpdateInstallError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// 一键更新：解压校验后的 ZIP，把新应用放到目标目录旁边，退出后由独立脚本替换并重启。
enum UpdateInstaller {
    static let bundleID = "com.hongguotv.mac"
    static let bundleName = "果映TV.app"

    struct Prepared: @unchecked Sendable {
        let app: URL
        let backup: URL
        let script: URL
        let work: URL
    }

    static func currentApp() -> URL { Bundle.main.bundleURL.standardizedFileURL }

    static func canInstall(to destination: URL) -> Bool {
        guard destination.pathExtension == "app" else { return false }
        return FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path)
    }

    /// 解压并验证 bundle 标识、版本和 build 不低于更新清单。
    static func stage(zip: URL, manifest: MacManifest, workDirectory: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        let extract = workDirectory.appendingPathComponent("extract", isDirectory: true)
        try? fm.removeItem(at: extract)
        try fm.createDirectory(at: extract, withIntermediateDirectories: true)

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, extract.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else { throw UpdateInstallError(message: "更新包解压失败。") }

        let apps = (try? fm.contentsOfDirectory(at: extract, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "app" } ?? []
        guard apps.count == 1, let app = apps.first else { throw UpdateInstallError(message: "更新包结构异常，请改为手动替换。") }
        let plistURL = app.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let info = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              info["CFBundleIdentifier"] as? String == bundleID,
              info["CFBundleShortVersionString"] as? String == manifest.version,
              let build = Int(info["CFBundleVersion"] as? String ?? ""), build >= manifest.build else {
            throw UpdateInstallError(message: "更新包版本信息不匹配，请改为手动替换。")
        }
        return app
    }

    /// 准备新应用、备份路径和替换脚本；脚本会等待当前进程退出后执行。
    static func prepare(zip: URL, manifest: MacManifest, destination: URL, workRoot: URL) throws -> Prepared {
        let fm = FileManager.default
        try? fm.removeItem(at: workRoot)
        try fm.createDirectory(at: workRoot, withIntermediateDirectories: true)
        let staged = try stage(zip: zip, manifest: manifest, workDirectory: workRoot)

        let parent = destination.deletingLastPathComponent()
        let suffix = String(UUID().uuidString.prefix(8))
        let newApp = parent.appendingPathComponent(".\(destination.lastPathComponent).new-\(suffix)")
        let backup = parent.appendingPathComponent(".\(destination.lastPathComponent).old-\(suffix)")
        try? fm.removeItem(at: newApp)
        try? fm.removeItem(at: backup)

        let copy = Process()
        copy.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        copy.arguments = [staged.path, newApp.path]
        try copy.run()
        copy.waitUntilExit()
        guard copy.terminationStatus == 0 else { throw UpdateInstallError(message: "复制新版本失败，请检查磁盘空间。") }

        let script = workRoot.appendingPathComponent("install.sh")
        try scriptText.write(to: script, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        return Prepared(app: newApp, backup: backup, script: script, work: workRoot)
    }

    /// 启动独立替换脚本；脚本不依赖当前进程，应用退出后继续执行。
    static func launch(_ prepared: Prepared, destination: URL, pid: Int32 = ProcessInfo.processInfo.processIdentifier, skipOpen: Bool = false) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        process.arguments = ["/bin/sh", prepared.script.path, String(pid), destination.path, prepared.app.path, prepared.backup.path, prepared.work.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        if skipOpen { process.environment = ProcessInfo.processInfo.environment.merging(["SKIP_OPEN": "1"]) { $1 } }
        try process.run()
    }

    static let scriptText = """
    #!/bin/sh
    # 参数：旧进程 PID、目标应用、新应用、备份路径、工作目录
    PID="$1"; DEST="$2"; NEW="$3"; BACKUP="$4"; WORK="$5"
    while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
    if [ -e "$DEST" ]; then
        /bin/mv "$DEST" "$BACKUP" || exit 2
    fi
    if /bin/mv "$NEW" "$DEST"; then
        /bin/rm -rf "$BACKUP"
        /bin/rm -rf "$WORK/extract"
        if [ -z "$SKIP_OPEN" ]; then /usr/bin/open "$DEST"; fi
    else
        [ -e "$BACKUP" ] && /bin/mv "$BACKUP" "$DEST"
        exit 3
    fi
    """
}