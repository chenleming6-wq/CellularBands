import Foundation

/// 小组件侧读取 App 写入的「当前预设」
///
/// ⚠️ 这是 `CellularInfo/Utils/WidgetSharedState.swift` 的**只读副本**。
/// 小组件扩展是独立 target，只编译 `CellularBandsWidget/` 目录，
/// 拿不到主 App 的 `BandPresetMode` 和 `WidgetSharedState`，
/// 所以两边各放一份，**改路径 / 改键名时必须同步**。
///
/// ## 读取顺序（全部 POSIX `open`/`read`，不碰任何容器 API）
/// 1. **扩展自己的 bundle 目录**：`Bundle.main.bundlePath/<文件名>`。
///    App（no-sandbox）会直接把状态文件写进 appex 目录。
///    扩展读**自己的 bundle** 天经地义——不向系统申请任何数据容器，
///    这是 1.1.65–1.1.69 反复翻车之后验证出的唯一安全通道。
/// 2. 全局固定路径兜底（沙盒通常读不到，读不到就回落 nil）。
///
/// ## ⚠️ 扩展绝对不能做的事（实测会让小组件整体不渲染、只剩系统占位图）
/// - `UserDefaults(suiteName:)` / App Group（1.1.65）
/// - `FileManager.urls(for: .libraryDirectory, …)`（1.1.66 / 1.1.67）
/// - `getenv("HOME")` 去读自己的数据容器（1.1.69）
/// 一旦挂掉，只能「TrollStore 卸载 → 关机重启 → 重装 → 重新添加小组件」才能救回来
/// （覆盖安装救不回来，2026-12-15 实测）。
enum WidgetSharedState {

    /// 主 App 写入的共享文件（与主 App 侧的 `sharedFilePath` 必须一致）
    static let sharedFilePath = "/var/mobile/Library/Preferences/com.developlab.cellularbands.widgetstate.plist"

    /// 写进扩展 bundle 目录时的文件名（与主 App 侧的 `containerFileName` 必须一致）
    static let containerFileName = "com.developlab.cellularbands.widgetstate.plist"

    /// 当前预设的键（与主 App 侧的 `presetKey` 必须一致）
    static let presetKey = "currentPreset"

    /// 小组件侧的预设枚举（与主 App 的 `BandPresetMode` 对应）
    enum Preset: String {
        case speed
        case compatible
    }

    /// 读当前预设；读不到时返回 nil
    static func readPreset() -> Preset? {
        // 1. 扩展自己的 bundle 目录（App 直接写进 appex 目录）
        let bundleStatePath = Bundle.main.bundlePath + "/" + containerFileName
        if let preset = parsePreset(atPath: bundleStatePath) {
            return preset
        }
        // 2. 全局固定路径兜底
        if let preset = parsePreset(atPath: sharedFilePath) {
            return preset
        }
        return nil
    }

    /// 解析单个路径上的状态文件；读不到 / 解析失败返回 nil
    private static func parsePreset(atPath path: String) -> Preset? {
        guard let data = fileData(atPath: path),
              let dict = try? PropertyListSerialization.propertyList(from: data,
                                                                     options: [],
                                                                     format: nil) as? [String: Any],
              let raw = dict[presetKey] as? String else {
            return nil
        }
        // 空字符串（没有生效的预设）也返回 nil
        return Preset(rawValue: raw)
    }

    /// 用 POSIX 接口读整个文件（不经过任何会触发容器申请的高层 API）
    private static func fileData(atPath path: String) -> Data? {
        let fd = open(path, O_RDONLY)
        guard fd >= 0 else {
            return nil
        }
        defer { close(fd) }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(fd, &buffer, buffer.count)
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return data.isEmpty ? nil : data
    }
}
