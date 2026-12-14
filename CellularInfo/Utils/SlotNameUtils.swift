import Foundation

/// 卡槽自定义名称的持久化工具
///
/// 用户可以把「卡 1 / 卡 2」改成自己的名字（比如「主卡」「流量卡」），
/// 名称保存在独立 plist 里，重启 App 后仍然生效。
class SlotNameUtils {

    /// 单例
    static let shared = SlotNameUtils()

    /// 独立 plist，避免与其他设置互相污染
    private let plistManager: PlistManagerUtils

    /// 存储 key 的前缀（后面拼卡槽号）
    private let keyPrefix = "SlotName"

    private init() {
        self.plistManager = PlistManagerUtils.instance(for: "CellularInfoSlotNames")
    }

    private func key(for slotID: Int) -> String {
        return "\(keyPrefix)\(slotID)"
    }

    /// 读取自定义名称
    /// - Returns: 没有设置过（或被清空）时返回 nil，调用方应显示默认的「卡 N」
    func name(for slotID: Int) -> String? {
        let raw = plistManager.getString(key: key(for: slotID), defaultValue: "")
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 保存自定义名称；传空字符串等于恢复默认名称
    func setName(_ name: String, for slotID: Int) {
        plistManager.setString(key: key(for: slotID), value: name)
        plistManager.commit()
    }
}
