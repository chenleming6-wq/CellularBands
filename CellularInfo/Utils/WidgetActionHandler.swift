import Foundation
import UIKit

/// 小组件动作
///
/// ⚠️ rawValue 必须与小组件扩展里 `CellularBandsWidgetAction` 的 rawValue 完全一致：
/// 它同时是 widget 的 kind、点击后系统传给 App 的 NSUserActivity.activityType，
/// 以及 widgetURL（`cellularbands://action/<rawValue>`）里的动作名。
enum WidgetAction: String {

    /// 仅 4G
    case lteOnly = "CellularBands4G"

    /// 仅 5G
    case nrOnly = "CellularBands5G"

    /// 极速模式
    case speed = "CellularBandsSpeed"

    /// 兼容模式
    case compatible = "CellularBandsCompatible"

    /// 在 4G / 5G 之间来回切换
    case toggleNetworkMode = "CellularBandsToggleNetMode"

    /// 在极速 / 兼容模式之间来回切换
    case togglePresetMode = "CellularBandsTogglePreset"

    /// 从 widget kind / activityType / URL 里识别动作
    /// - Parameter identifier: 可能是完整 URL、URL 最后一段，或 activityType
    static func from(identifier: String) -> WidgetAction? {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        // 直接命中
        if let action = WidgetAction(rawValue: trimmed) {
            return action
        }

        // cellularbands://action/<rawValue>
        if let url = URL(string: trimmed) {
            if let action = WidgetAction(rawValue: url.lastPathComponent) {
                return action
            }
            if let action = WidgetAction(rawValue: url.host ?? "") {
                return action
            }
        }

        // 兜底：字符串里包含动作名
        for action in [WidgetAction.lteOnly, .nrOnly, .speed, .compatible, .toggleNetworkMode, .togglePresetMode] {
            if trimmed.contains(action.rawValue) {
                return action
            }
        }

        return nil
    }
}

/// 小组件动作的执行器
///
/// 小组件本身只是静态图标，点击后系统会拉起 App，
/// 由这里统一执行「仅 4G / 仅 5G / 极速 / 兼容 / 4G5G 切换 / 极速兼容切换」，
/// 动作对**所有检测到有卡的卡槽**生效（与界面里逐个卡槽操作等价）。
///
/// 注意：执行完由调用方立刻回到桌面（`AppSuspendUtils.suspendToHome()`），
/// 但**进程不退出** —— 网络模式锁定需要持续重放 20 秒左右
/// （CommCenter 会异步覆盖），进程退出的话重放定时器会被杀掉，4G 锁定会失效。
/// 回桌面后由后台任务保活，重放定时器继续跑完。
@available(iOS 14.0, *)
final class WidgetActionHandler {

    static let shared = WidgetActionHandler()

    private let controller = CellularDataController.instance

    private init() {}

    /// 执行动作
    /// - Returns: (是否成功, 提示文案)；identifier 认不出来时返回 nil
    func handle(identifier: String) -> (success: Bool, message: String)? {
        guard let action = WidgetAction.from(identifier: identifier) else {
            return nil
        }

        let slots = enabledSlots()
        guard !slots.isEmpty else {
            return (false, NSLocalizedString("SettingFailed", comment: ""))
        }

        var anySuccess = false

        switch action {
        case .lteOnly:
            for slot in slots where controller.setNetworkModeLock(slotID: slot, option: .lteOnly) {
                anySuccess = true
            }
            return (anySuccess, anySuccess ? "小组件：仅 4G 已生效" : NSLocalizedString("SettingFailed", comment: ""))

        case .nrOnly:
            for slot in slots where controller.setNetworkModeLock(slotID: slot, option: .nrOnly) {
                anySuccess = true
            }
            return (anySuccess, anySuccess ? "小组件：仅 5G 已生效" : NSLocalizedString("SettingFailed", comment: ""))

        case .speed, .compatible:
            let mode: BandPresetMode = (action == .speed) ? .speed : .compatible
            for slot in slots {
                guard let appliedBands = controller.applyBandPreset(slotID: slot, mode: mode) else {
                    continue
                }
                // 预设本身就是一种锁定状态，需要落盘，
                // 否则 IPCC 重载后这套组合会被 CommCenter 冲掉。
                BandLockPersistenceUtils.shared.saveLock(slotID: slot, activeBands: appliedBands)
                anySuccess = true
            }
            return (anySuccess, anySuccess ? "小组件：\(mode.title) 已生效" : NSLocalizedString("SettingFailed", comment: ""))

        case .toggleNetworkMode:
            var nextTitle = ""
            for slot in slots {
                let option = nextNetworkModeOption(slotID: slot)
                if controller.setNetworkModeLock(slotID: slot, option: option) {
                    anySuccess = true
                    nextTitle = option.title
                }
            }
            return (anySuccess, anySuccess ? "小组件：已切换到 \(nextTitle)" : NSLocalizedString("SettingFailed", comment: ""))

        case .togglePresetMode:
            var nextTitle = ""
            for slot in slots {
                let mode = controller.nextPresetMode(slotID: slot)
                guard let appliedBands = controller.applyBandPreset(slotID: slot, mode: mode) else {
                    continue
                }
                // 与单独点「极速 / 兼容」一致：预设本身也是一种锁定状态，必须落盘，
                // 否则 IPCC 重载后这套组合会被 CommCenter 冲掉。
                BandLockPersistenceUtils.shared.saveLock(slotID: slot, activeBands: appliedBands)
                anySuccess = true
                nextTitle = mode.title
            }
            return (anySuccess, anySuccess ? "小组件：已切换到 \(nextTitle)" : NSLocalizedString("SettingFailed", comment: ""))
        }
    }

    /// 检测到有卡的卡槽；一张卡都没检测到时退回卡槽 1
    private func enabledSlots() -> [Int] {
        let slotCount = controller.getSlotCount()
        var detected: [Int] = []
        if slotCount > 0 {
            for slot in 1...slotCount where controller.getDeviceSlotEnabled(slotID: slot) {
                detected.append(slot)
            }
        }
        return detected.isEmpty ? [1] : detected
    }

    /// 「点一下来回切换」时，下一个要锁定的网络模式
    ///
    /// 优先用 App 内显式锁定的值（落盘值）判断当前状态，
    /// 这样来回切换是严格可预期的：4G → 5G → 4G …
    /// 没有锁定值时才退回读 Modem；连 Modem 也认不出（自动 / 读取失败）时先落到 4G。
    private func nextNetworkModeOption(slotID: Int) -> NetworkModeOption {
        if let locked = controller.getNetworkModeLock(slotID: slotID) {
            return locked == .lteOnly ? .nrOnly : .lteOnly
        }

        if let raw = controller.getSlotNetworkModeRaw(slotID: slotID) {
            if raw.selection.contains("NR") {
                return .lteOnly
            }
            if raw.selection.contains("LTE") {
                return .nrOnly
            }
        }

        return .lteOnly
    }
}
