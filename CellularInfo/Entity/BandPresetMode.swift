import Foundation

/// 频段预设模式
///
/// 两种预设都是「5G 保留指定频段 + 4G 保留指定频段」的固定组合，
/// 点击后立即写入 Modem 并落盘，不需要二次确认弹窗。
enum BandPresetMode {

    /// 极速模式：5G 只保留 n1 / n78，4G 只保留 B3
    case speed

    /// 兼容模式：5G 只保留 n1 / n78 / n77，4G 只保留 B1 / B3 / B5
    case compatible

    /// 5G (NR) 需要保留的频段
    var nrBands: Set<Int> {
        switch self {
        case .speed:
            return [1, 78]
        case .compatible:
            return [1, 78, 77]
        }
    }

    /// 4G (LTE) 需要保留的频段
    var lteBands: Set<Int> {
        switch self {
        case .speed:
            return [3]
        case .compatible:
            return [1, 3, 5]
        }
    }

    /// 按钮上显示的标题
    var title: String {
        switch self {
        case .speed:
            return "极速模式"
        case .compatible:
            return "兼容模式"
        }
    }

    /// 按钮下方的说明文字
    var subtitle: String {
        switch self {
        case .speed:
            return "5G n1 / n78　4G B3"
        case .compatible:
            return "5G n1 / n78 / n77　4G B1 / B3 / B5"
        }
    }
}

/// 频段预设的公共常量
enum BandPresetConstants {

    /// 界面上允许显示的 5G 频段（两个预设的并集），其余全部隐藏
    static let visibleNRBands: Set<Int> = [1, 78, 77]

    /// 界面上允许显示的 4G 频段（两个预设的并集），其余全部隐藏
    static let visibleLTEBands: Set<Int> = [1, 3, 5]
}
