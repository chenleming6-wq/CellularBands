import Foundation

/// 网络模式锁定选项
///
/// 之前尝试「写频段前读一次网络模式、写完再写回去」，
/// 但真机上读取结果并不可靠（可能读到空值或与系统设置不一致），
/// 结果就是锁了 4G 之后点模式按钮仍然跳回 5G。
///
/// 现在改成由 App **显式**记住用户要锁的模式，
/// 每次写完频段都按这个值强制重放，不再依赖读取。
///
/// 只提供「仅 4G / 仅 5G」两个选项，不提供「自动」：
/// 用户需要的就是确定地停在某个制式上。
enum NetworkModeOption: CaseIterable, Equatable {

    /// 只停留在 4G (LTE)
    case lteOnly

    /// 只停留在 5G (NR)
    case nrOnly

    /// 写入 Modem 用的 selection 常量
    ///
    /// - 仅 4G：硬性只留 LTE。
    /// - 仅 5G：**不能用 `kCTRegistrationRATSelectionNR`**。
    ///   那个是「纯 5G（SA+NSA）」掩码，会把 4G 锚点一起禁掉；
    ///   在 NSA 组网或 SA 未开通的地方，基带找不到可注册的小区，直接表现为**无服务**。
    ///   所以这里用 `Dual`（4G + 5G 都允许），再用 preferred 把 5G 顶到前面，
    ///   效果是「优先 5G、没 5G 时回落 4G」，不会无服务。
    var selection: String {
        switch self {
        case .lteOnly:
            return "kCTRegistrationRATSelectionLTE"
        case .nrOnly:
            return "kCTRegistrationRATSelectionDual"
        }
    }

    /// preferred 与 selection 的配合见上
    var preferred: String {
        switch self {
        case .lteOnly:
            return "kCTRegistrationRATSelectionLTE"
        case .nrOnly:
            return "kCTRegistrationRATSelectionNR"
        }
    }

    /// 界面上显示的文字
    var title: String {
        switch self {
        case .lteOnly:
            return "仅 4G"
        case .nrOnly:
            return "仅 5G"
        }
    }

    /// 根据持久化的 selection 常量反查选项
    /// - Returns: 认不出来（比如旧版本留下的「自动」）时返回 nil，表示当前没有有效锁定
    static func from(selection: String) -> NetworkModeOption? {
        switch selection {
        case NetworkModeOption.lteOnly.selection:
            return .lteOnly
        case NetworkModeOption.nrOnly.selection:
            return .nrOnly
        case "kCTRegistrationRATSelectionNR":
            // 旧版本「仅 5G」落盘的是纯 NR 掩码（会导致无服务），
            // 升级后照样认成仅 5G，由后续写入改成 Dual 掩码
            return .nrOnly
        default:
            return nil
        }
    }
}
