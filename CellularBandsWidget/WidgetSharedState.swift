import Foundation

/// 小组件侧读取 App 写入的「当前预设」
///
/// ⚠️ 这是 `CellularInfo/Utils/WidgetSharedState.swift` 的**只读副本**。
/// 小组件扩展是独立 target，只编译 `CellularBandsWidget/` 目录，
/// 拿不到主 App 的 `BandPresetMode` 和 `WidgetSharedState`，
/// 所以两边各放一份，**改路径 / 改键名时必须同步**。
///
/// 小组件是静态快照：自己不读 Modem，只能读 App 写好的共享状态。
/// App 每次切换预设后会 `WidgetCenter.reloadTimelines(ofKind:)` 通知重新生成时间线。
///
/// ## 两条通道（扩展不带任何 entitlements，只能用无权限的 `ldid -S` 签名）
/// 1. 固定绝对路径：扩展如果没被沙盒限制就能直接读到；
/// 2. 扩展自己的数据容器：App 是 no-sandbox，可以直接往里写；扩展读自己的容器不需要权限。
///
/// ⚠️ 不要给扩展加 entitlements，也不要用 App Group：1.1.65 / 1.1.66 加了之后小组件不再渲染。
enum WidgetSharedState {

    /// 固定路径的共享文件
    static let sharedFilePath = "/var/mobile/Library/Preferences/com.developlab.cellularbands.widgetstate.plist"

    /// 写进扩展自己容器时的文件名（放在容器的 Library/Preferences 下）
    static let containerFileName = "com.developlab.cellularbands.widgetstate.plist"

    /// 当前预设的键
    static let presetKey = "currentPreset"

    /// 小组件侧的预设枚举（与主 App 的 `BandPresetMode` 对应）
    enum Preset: String {
        case speed
        case compatible
    }

    /// 读当前预设；两条通道都读不到时返回 nil（图标回到默认的循环箭头）
    static func readPreset() -> Preset? {
        return preset(fromFileAt: sharedFilePath) ?? presetFromOwnContainer()
    }

    private static func presetFromOwnContainer() -> Preset? {
        guard let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else {
            return nil
        }
        return preset(fromFileAt: library.appendingPathComponent("Preferences/" + containerFileName).path)
    }

    private static func preset(fromFileAt path: String) -> Preset? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let dict = try? PropertyListSerialization.propertyList(from: data,
                                                                     options: [],
                                                                     format: nil) as? [String: Any],
              let raw = dict[presetKey] as? String else {
            return nil
        }
        return Preset(rawValue: raw)
    }
}
