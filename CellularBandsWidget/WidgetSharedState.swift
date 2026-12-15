import Foundation

/// 小组件侧读取 App 写入的「当前预设」
///
/// ⚠️ 这是 `CellularInfo/Utils/WidgetSharedState.swift` 的**只读副本**。
/// 小组件扩展是独立 target，只编译 `CellularBandsWidget/` 目录，
/// 拿不到主 App 的 `BandPresetMode` 和 `WidgetSharedState`，
/// 所以两边各放一份，**改路径 / 改键名时必须同步**。
///
/// 小组件是静态快照：自己不读 Modem，也不读 App 沙盒，
/// 只能读 App 写好的共享状态。App 每次切换预设后会
/// `WidgetCenter.reloadTimelines(ofKind:)` 通知这里重新生成时间线。
enum WidgetSharedState {

    /// App Group 标识（必须与主 App entitlements 里的一致）
    static let appGroupID = "group.com.developlab.CellularBands"

    /// 兜底文件的绝对路径
    static let fallbackPath = "/var/mobile/Library/Preferences/com.developlab.cellularbands.widgetstate.plist"

    /// 当前预设的键
    static let presetKey = "currentPreset"

    /// 小组件侧的预设枚举（与主 App 的 `BandPresetMode` 对应）
    enum Preset: String {
        case speed
        case compatible
    }

    /// 读当前预设；两条通道都读不到时返回 nil（图标回到默认的循环箭头）
    static func readPreset() -> Preset? {
        // 通道 1：App Group
        if let defaults = UserDefaults(suiteName: appGroupID),
           let raw = defaults.string(forKey: presetKey),
           let preset = Preset(rawValue: raw) {
            return preset
        }

        // 通道 2：绝对路径文件
        let url = URL(fileURLWithPath: fallbackPath)
        guard let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data,
                                                                     options: [],
                                                                     format: nil) as? [String: Any],
              let raw = dict[presetKey] as? String,
              let preset = Preset(rawValue: raw) else {
            return nil
        }
        return preset
    }
}
