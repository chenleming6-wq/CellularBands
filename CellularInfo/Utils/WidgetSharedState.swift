import Foundation
import WidgetKit

/// App 与小组件之间的状态共享
///
/// 小组件本身是**静态快照**，自己不读 Modem，也拿不到 App 沙盒里的 plist。
/// 要让「极速 / 兼容 切换」的图标跟着当前模式变，只能由 App 把状态写到
/// 两边都能读的地方，再主动通知 WidgetKit 刷新。
///
/// ## 双通道
/// 1. **App Group**（`UserDefaults(suiteName:)`）—— 标准做法，需要主 App 和
///    小组件扩展的 entitlements 都声明同一个 group。
/// 2. **绝对路径 plist**（`/var/mobile/Library/Preferences/...`）—— 兜底。
///    TrollStore 应用有 `no-sandbox`，主 App 一定写得进去；
///    小组件扩展也签了同样的权限就能读。App Group 万一没生效就靠这条。
///
/// 写入时**两条都写**，读取时先 App Group 再文件。
///
/// ⚠️ 这个文件在小组件扩展里有**同名同内容的一份**
/// （`CellularBandsWidget/WidgetSharedState.swift`）—— 两个 target 各编译自己的目录，
/// 没法共用一个源文件，改动时两边要同步。
enum WidgetSharedState {

    /// App Group 标识（主 App 与小组件扩展的 entitlements 里必须完全一致）
    static let appGroupID = "group.com.developlab.CellularBands"

    /// 兜底文件的绝对路径
    static let fallbackPath = "/var/mobile/Library/Preferences/com.developlab.cellularbands.widgetstate.plist"

    /// 当前预设的键
    static let presetKey = "currentPreset"

    /// 「极速 / 兼容 切换」小组件的 kind（刷新时间线时用）
    static let togglePresetKind = "CellularBandsTogglePreset"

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

        // 通道 1：App Group
        if let defaults = UserDefaults(suiteName: appGroupID) {
            defaults.set(value, forKey: presetKey)
            // 写完马上要 suspend 回桌面，显式落盘，别指望系统异步刷
            defaults.synchronize()
        }

        // 通道 2：绝对路径文件
        writeFallback(value: value)

        NSLog("[CellularBands]<Widget> shared preset -> %@", value)

        // 通知 WidgetKit 重新生成时间线，否则图标不会变
        if #available(iOS 14.0, *) {
            WidgetCenter.shared.reloadTimelines(ofKind: togglePresetKind)
        }
    }

    /// 写兜底文件（失败就算了，不影响主流程）
    private static func writeFallback(value: String) {
        let url = URL(fileURLWithPath: fallbackPath)
        let dict: [String: Any] = [presetKey: value]

        guard let data = try? PropertyListSerialization.data(fromPropertyList: dict,
                                                            format: .xml,
                                                            options: 0) else {
            return
        }
        try? data.write(to: url, options: .atomic)
    }
}
