// SPDX-License-Identifier: GPL-3.0-only
package com.hongguotv.desktop

import com.hongguotv.core.DeviceRegister
import com.hongguotv.core.PlaybackDeviceStore
import org.json.JSONObject
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import java.nio.file.StandardOpenOption

/**
 * 保存匿名播放设备身份，避免每次启动都重新注册。
 *
 * 文件只含 device_id、install_id 和播放服务要求的注册 Cookie，不含账号、手机号或 token。
 */
class PlaybackDeviceFileStore(
    private val path: Path = Path.of(
        System.getProperty("user.home"),
        "Library", "Application Support", "HongguoTVMac", "playback-device.json",
    ),
) : PlaybackDeviceStore {
    override fun load(): DeviceRegister.Registered? {
        if (!Files.isRegularFile(path)) return null
        if (Files.size(path) > 64 * 1024) return null
        return runCatching {
            val root = JSONObject(Files.readString(path))
            val deviceId = root.optString("deviceId")
            val installId = root.optString("installId")
            if (!validId.matches(deviceId) || !validId.matches(installId)) return@runCatching null
            val cookies = root.optJSONObject("cookies")?.let { values ->
                values.keySet().associateWith { values.optString(it) }
                    .filterValues { it.isNotEmpty() }
            } ?: emptyMap()
            DeviceRegister.Registered(
                deviceId = deviceId,
                installId = installId,
                deviceToken = root.optString("deviceToken"),
                cookies = cookies,
            )
        }.getOrNull()
    }

    override fun save(device: DeviceRegister.Registered) {
        val parent = path.parent ?: return
        Files.createDirectories(parent)
        val root = JSONObject()
            .put("deviceId", device.deviceId)
            .put("installId", device.installId)
            .put("deviceToken", device.deviceToken)
            .put("cookies", JSONObject(device.cookies))
        val temp = Files.createTempFile(parent, "playback-device-", ".tmp")
        try {
            Files.writeString(
                temp,
                root.toString(),
                StandardOpenOption.TRUNCATE_EXISTING,
                StandardOpenOption.WRITE,
            )
            runCatching {
                Files.setPosixFilePermissions(temp, java.nio.file.attribute.PosixFilePermissions.fromString("rw-------"))
            }
            Files.move(temp, path, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
        } finally {
            runCatching { Files.deleteIfExists(temp) }
        }
    }
}

private val validId = Regex("[1-9][0-9]{0,29}")