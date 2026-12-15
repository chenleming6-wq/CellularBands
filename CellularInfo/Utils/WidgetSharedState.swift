import Foundation
import WidgetKit

/// App 与小组件之间的状态共享
///
/// 小组件本身是**静态快照**，自己不读 Modem，也拿不到 App 沙盒里的 plist。
/// 要让「极速 / 兼容 切换」的图标跟着当前模式变，只能由 App 把状态写到
/// 小组件能读的地方，再主动通知 WidgetKit 刷新。
///
/// ## 三条写入位置
/// 1. **固定绝对路径**：全局路径，扩展沙盒通常读不到，留着兜底。
/// 2. **扩展自己的数据容器**：App（no-sandbox）扫 `PluginKitPlugin` 容器写一份。
///    实测无害（1.1.68 / 1.1.71 都带着这段，小组件正常）。
/// 3. **扩展的 bundle 目录（appex 目录）**：⭐ 1.1.72 起新增，这是真正被读到的通道。
///    扩展读**自己的 bundle**（`Bundle.main.bundlePath/<文件名>`，纯 POSIX `open`/`read`），
///    不向系统申请任何数据容器——这是验证过的唯一安全读法。
///
/// ⚠️ 扩展**不能**用 `urls(for: .libraryDirectory)` / `UserDefaults(suiteName:)` /
/// `getenv("HOME")` 去碰自己的数据容器（1.1.65–1.1.69 实测会整体挂成占位图）。
///
/// ⚠️ 这个文件在小组件扩展里有**只读副本**
/// （`CellularBandsWidget/WidgetSharedState.swift`）—— 两个 target 各编译自己的目录，
/// 没法共用一个源文件，改动时两边要同步。
enum WidgetSharedState {

    /// 固定路径的共享文件
    static let sharedFilePath = "/var/mobile/Library/Preferences/com.developlab.cellularbands.widgetstate.plist"

    /// 写进扩展容器时的文件名
    static let containerFileName = "com.developlab.cellularbands.widgetstate.plist"

    /// 当前预设的键
    static let presetKey = "currentPreset"

    /// 「极速 / 兼容 切换」小组件的 kind（刷新时间线时用）
    static let togglePresetKind = "CellularBandsTogglePreset"

    /// 小组件扩展的 bundle identifier（用来找它的数据容器）
    static let widgetBundleID = "com.developlab.CellularBands.CellularBandsWidget"

    /// 所有 PluginKit 扩展的数据容器所在目录
    static let pluginContainersDirectory = "/var/mobile/Containers/Data/PluginKitPlugin"

    /// 更新当前预设并通知小组件刷新
    /// - Parameter mode: nil 表示「没有生效的预设」（恢复默认 / 手动改过频段）
    static func updatePreset(_ mode: BandPresetMode?) {
        let value: String
        if let mode {
            switch mode {
            case .speed:
                value = "speed"
            case .compatible:
                value = "compatible"
            }
        } else {
            value = ""
        }

        writeSharedFiles(value: value)
        NSLog("[CellularBands]<Widget> shared preset -> %@", value)

        // 通知 WidgetKit 重新生成时间线，否则图标不会变
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadTimelines(ofKind: togglePresetKind)
        }
    }

    /// 两条通道都写（任何一条失败都不影响主流程）
    private static func writeSharedFiles(value: String) {
        let dict: [String: Any] = [presetKey: value]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: dict,
                                                            format: .xml,
                                                            options: 0) else {
            return
        }

        // 通道 1：固定绝对路径（扩展沙盒通常读不到，留着兜底）
        try? data.write(to: URL(fileURLWithPath: sharedFilePath), options: .atomic)

        // 通道 3：⭐ 扩展的 bundle 目录（appex 目录）——扩展用自己的 bundlePath 读这条。
        // 扩展读自己的 bundle 不需要权限、不触发任何容器申请，实测安全（1.1.72 起）。
        let appexStatePath = Bundle.main.bundlePath
            + "/PlugIns/CellularBandsWidgetExtension.appex/" + containerFileName
        try? data.write(to: URL(fileURLWithPath: appexStatePath), options: .atomic)

        // 通道 2：小组件扩展自己的数据容器
        //（实测无害，1.1.68 / 1.1.71 都带着；但扩展侧没有安全的读法，留着当备用）
        for directory in widgetContainerDirectories() {
            let preferences = directory.appendingPathComponent("Library/Preferences", isDirectory: true)
            try? FileManager.default.createDirectory(at: preferences, withIntermediateDirectories: true)
            try? data.write(to: preferences.appendingPathComponent(containerFileName), options: .atomic)
        }
    }

    /// 找小组件扩展的数据容器
    ///
    /// 每个容器根目录下有一份 `.com.apple.mobile_container_manager.metadata.plist`，
    /// 用里面的 `MCMMetadataIdentifier` 认出哪个属于本 App 的小组件扩展。
    private static func widgetContainerDirectories() -> [URL] {
        let root = URL(fileURLWithPath: pluginContainersDirectory, isDirectory: true)
        guard let candidates = try? FileManager.default.contentsOfDirectory(at: root,
                                                                            includingPropertiesForKeys: nil) else {
            return []
        }

        var result: [URL] = []
        for candidate in candidates {
            let metadata = candidate.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
            guard let data = try? Data(contentsOf: metadata),
                  let dict = try? PropertyListSerialization.propertyList(from: data,
                                                                         options: [],
                                                                         format: nil) as? [String: Any],
                  let identifier = dict["MCMMetadataIdentifier"] as? String,
                  identifier == widgetBundleID else {
                continue
            }
            result.append(candidate)
        }

        NSLog("[CellularBands]<Widget> widget containers found: %d", result.count)
        return result
    }
}
