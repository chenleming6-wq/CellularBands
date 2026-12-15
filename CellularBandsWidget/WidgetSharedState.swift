import Foundation

/// 小组件侧读取 App 写入的「当前预设」
///
/// ⚠️ 这是 `CellularInfo/Utils/WidgetSharedState.swift` 的**只读副本**。
/// 小组件扩展是独立 target，只编译 `CellularBandsWidget/` 目录，
/// 拿不到主 App 的 `BandPresetMode` 和 `WidgetSharedState`，
/// 所以两边各放一份，**改路径 / 改键名时必须同步**。
///
/// ## ⚠️ 绝对不能做的事：向系统申请自己的数据容器
/// TrollStore 安装的小组件扩展没有可用的数据容器，只要运行时去申请，
/// 小组件就再也渲染不出来，只剩系统占位图（灰方块 + 圆点）。已实测四种写法全部如此：
///   - 1.1.65 `UserDefaults(suiteName: "group.…")`（App Group）
///   - 1.1.66 / 1.1.67 `FileManager.default.urls(for: .libraryDirectory, …)`
///   - 1.1.69 `getenv("HOME")` + 读 `$HOME/...`
/// 1.1.64 与 1.1.68 不碰容器，小组件正常。
///
/// ## 现在怎么读
/// 只用 POSIX `open`/`read` 读一个**全局固定路径**——这是唯一验证过不会让扩展挂掉的读法。
/// 代价是扩展是沙盒进程，大概率读不到这个路径：读不到就返回 nil，
/// 图标回落成循环箭头，不影响其他小组件。
enum WidgetSharedState {

    /// 主 App 写入的共享文件（与主 App 侧的 `sharedFilePath` 必须一致）
    static let sharedFilePath = "/var/mobile/Library/Preferences/com.developlab.cellularbands.widgetstate.plist"

    /// 当前预设的键（与主 App 侧的 `presetKey` 必须一致）
    static let presetKey = "currentPreset"

    /// 小组件侧的预设枚举（与主 App 的 `BandPresetMode` 对应）
    enum Preset: String {
        case speed
        case compatible
    }

    /// 读当前预设；读不到时返回 nil
    static func readPreset() -> Preset? {
        guard let data = fileData(atPath: sharedFilePath),
              let dict = try? PropertyListSerialization.propertyList(from: data,
                                                                     options: [],
                                                                     format: nil) as? [String: Any],
              let raw = dict[presetKey] as? String else {
            return nil
        }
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
