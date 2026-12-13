import Foundation

/// 网络模式锁定的持久化工具
///
/// 与频段锁定同理：网络模式（RAT selection）同样只是 Modem 的运行时状态，
/// 写频段会让 CommCenter 重新评估并覆盖它。
/// 这里把用户显式选择的模式落盘，写完频段后按落盘值强制重放。
///
/// 存储结构（plist）：
/// ```
/// {
///   "NetModeLockSlot1": "kCTRegistrationRATSelectionLTE|kCTRegistrationRATSelectionLTE",
///   "NetModeLockSlot2": ...
/// }
/// ```
@available(iOS 14.0, *)
class NetworkModeLockUtils {

    /// 单例
    static let shared = NetworkModeLockUtils()

    /// 独立 plist，避免与频段锁定、用户设置互相污染
    private let plistManager: PlistManagerUtils

    /// 存储 key 的前缀（后面拼卡槽号）
    private let slotKeyPrefix = "NetModeLockSlot"

    /// selection 与 preferred 之间的分隔符
    private let separator = "|"

    private init() {
        self.plistManager = PlistManagerUtils.instance(for: "CellularInfoNetModeLock")
    }

    private func key(for slotID: Int) -> String {
        return "\(slotKeyPrefix)\(slotID)"
    }

    /// 保存某个卡槽的网络模式锁定
    func saveLock(slotID: Int, selection: String, preferred: String) {
        guard !selection.isEmpty else {
            return
        }
        plistManager.setString(key: key(for: slotID), value: "\(selection)\(separator)\(preferred)")
        plistManager.commit()
    }

    /// 读取某个卡槽已保存的网络模式锁定
    /// - Returns: 没有保存过则返回 nil
    func loadLock(slotID: Int) -> (selection: String, preferred: String)? {
        let raw = plistManager.getString(key: key(for: slotID), defaultValue: "")
        guard !raw.isEmpty else {
            return nil
        }

        let parts = raw.components(separatedBy: separator)
        guard let first = parts.first, !first.isEmpty else {
            return nil
        }

        let preferred = parts.count > 1 && !parts[1].isEmpty ? parts[1] : first
        return (selection: first, preferred: preferred)
    }

    /// 清除某个卡槽的网络模式锁定
    func clearLock(slotID: Int) {
        plistManager.remove(key: key(for: slotID))
        plistManager.commit()
    }
}
