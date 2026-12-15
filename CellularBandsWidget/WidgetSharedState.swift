import Foundation
import Darwin

/// 小组件侧读取 App 写入的「当前预设」
///
/// ⚠️ 这是 `CellularInfo/Utils/WidgetSharedState.swift` 的**只读副本**。
/// 小组件扩展是独立 target，只编译 `CellularBandsWidget/` 目录，
/// 拿不到主 App 的 `BandPresetMode` 和 `WidgetSharedState`，
/// 所以两边各放一份，**改路径 / 改键名时必须同步**。
///
/// ⚠️ 这里**只能用 open / read 直接读文件**，不能用下面任何一种写法：
///   - `UserDefaults(suiteName:)`（1.1.65）：会向系统申请 App Group 的共享区；
///   - `FileManager.default.urls(for: .libraryDirectory, ...)`（1.1.66 / 1.1.67）：
///     会向系统申请扩展自己的数据容器。
/// TrollStore 安装的扩展没有这些共享区，申请时卡住，小组件就一直停在系统占位图。
/// 1.1.64 的扩展不碰任何共享区，所以能正常显示。
/// 1.1.68 起只用 POSIX `open`/`read`，小组件恢复正常渲染。
///
/// ## 读哪些路径
/// 扩展是**沙盒进程**，读不到 `/var/mobile/Library/Preferences` 这类全局路径，
/// 所以 1.1.68 只读那一条时永远返回 nil（图标停在兜底的循环箭头）。
/// 扩展读**自己的数据容器**是沙盒允许的，容器路径用 libc 的 `getenv("HOME")` 拿——
/// 这是纯 C 调用，只读进程环境变量，不会向系统申请任何存储区。
///
/// 读不到（没有生效的预设 / 路径都不通）时返回 nil，图标回到默认的循环箭头，
/// 不影响其他小组件。
enum WidgetSharedState {

    /// 主 App 写入的共享文件名（与主 App 侧的 `containerFileName` 必须一致）
    static let containerFileName = "com.developlab.cellularbands.widgetstate.plist"

    /// 全局固定路径（扩展沙盒通常读不到，留着兜底）
    static let sharedFilePath = "/var/mobile/Library/Preferences/" + containerFileName

    /// 当前预设的键（与主 App 侧的 `presetKey` 必须一致）
    static let presetKey = "currentPreset"

    /// 小组件侧的预设枚举（与主 App 的 `BandPresetMode` 对应）
    enum Preset: String {
        case speed
        case compatible
    }

    /// 候选读取路径，按顺序尝试
    ///
    /// 前两条都在扩展自己的容器里（沙盒允许），最后一条是全局路径。
    private static var candidatePaths: [String] {
        var paths: [String] = []
        if let home = getenv("HOME") {
            let homePath = String(cString: home)
            paths.append(homePath + "/Library/Preferences/" + containerFileName)
            paths.append(homePath + "/" + containerFileName)
        }
        paths.append(sharedFilePath)
        return paths
    }

    /// 读当前预设；读不到时返回 nil
    static func readPreset() -> Preset? {
        for path in candidatePaths {
            guard let data = fileData(atPath: path),
                  let dict = try? PropertyListSerialization.propertyList(from: data,
                                                                         options: [],
                                                                         format: nil) as? [String: Any],
                  let raw = dict[presetKey] as? String else {
                continue
            }
            return Preset(rawValue: raw)
        }
        return nil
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
