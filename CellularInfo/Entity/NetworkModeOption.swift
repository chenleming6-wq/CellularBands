import Foundation

/// 网络模式锁定选项
///
/// 之前尝试「写频段前读一次网络模式、写完再写回去」，
/// 但真机上读取结果并不可靠（可能读到空值或与系统设置不一致），
/// 结果就是锁了 4G 之后点模式按钮仍然跳回 5G。
///
/// 现在改成由 App **显式**记住用户要锁的模式，
/// 每次写完频段都按这个值强制重放，不再依赖读取。
enum NetworkModeOption: CaseIterable, Equatable {

    /// 不锁定，跟随系统（自动）
    case automatic

    /// 只停留在 4G (LTE)
    case lteOnly

    /// 只停留在 5G (NR)
    case nrOnly

    /// 写入 Modem 用的 selection 常量
    var selection: String {
        switch self {
        case .automatic:
            return "kCTRegistrationRATSelectionAutomatic"
        case .lteOnly:
            return "kCTRegistrationRATSelectionLTE"
        case .nrOnly:
            return "kCTRegistrationRATSelectionNR"
        }
    }

    /// preferred 与 selection 保持一致
    var preferred: String {
        return selection
    }

    /// 界面上显示的文字
    var title: String {
        switch self {
        case .automatic:
            return "自动"
        case .lteOnly:
            return "仅 4G"
        case .nrOnly:
            return "仅 5G"
        }
    }

    /// 根据持久化的 selection 常量反查选项
    static func from(selection: String) -> NetworkModeOption? {
        switch selection {
        case NetworkModeOption.automatic.selection:
            return .automatic
        case NetworkModeOption.lteOnly.selection:
            return .lteOnly
        case NetworkModeOption.nrOnly.selection:
            return .nrOnly
        default:
            return nil
        }
    }
}
