import Foundation

/// 频段锁定持久化工具
///
/// 背景：
/// 频段锁定（fActiveBands）是通过 CoreTelephony 直接写入 Modem 的**运行时状态**，
/// 并没有落盘。当运营商文件（IPCC / Carrier Bundle）被重新加载时
/// （安装 IPCC、删除 IPCC、恢复系统默认 IPCC、手动刷新运营商配置），
/// CommCenter 会重新应用运营商配置，把 Modem 的频段配置重置为运营商默认值，
/// 导致用户之前锁定的频段失效。
///
/// 本工具负责：
/// 1. 在用户保存频段锁定时，把锁定内容持久化到 plist；
/// 2. 在 IPCC 变更之后，把持久化的锁定内容重新写回 Modem。
///
/// 存储结构（plist）：
/// ```
/// {
///   "Slot1": { "LTE": [1, 3, 5], "NR": [78] },
///   "Slot2": { ... }
/// }
/// ```
@available(iOS 14.0, *)
class BandLockPersistenceUtils {

    /// 单例
    static let shared = BandLockPersistenceUtils()

    /// 独立的 plist，避免与用户设置互相污染
    private let plistManager: PlistManagerUtils

    /// 存储 key 的前缀（后面拼卡槽号）
    private let slotKeyPrefix = "BandLockSlot"

    private init() {
        self.plistManager = PlistManagerUtils.instance(for: "CellularInfoBandLock")
    }

    // MARK: - 读写

    /// 生成某个卡槽对应的存储 key
    private func key(for slotID: Int) -> String {
        return "\(slotKeyPrefix)\(slotID)"
    }

    /// 保存某个卡槽的频段锁定
    /// - Parameters:
    ///   - slotID: 卡槽号
    ///   - activeBands: RAT 原始 key -> 已启用的频段集合
    func saveLock(slotID: Int, activeBands: [String: Set<Int>]) {
        // Set 不能直接写 plist，转成排序后的数组，保证写入稳定
        let dictionary: [String: [Int]] = activeBands.mapValues { values in
            values.sorted()
        }

        guard PropertyListSerialization.propertyList(dictionary, isValidFor: .xml) else {
            NSLog("[CellularInfo]<BandLock> invalid plist value for slot %d", slotID)
            return
        }

        plistManager.setDictionary(key: key(for: slotID), value: dictionary)
        plistManager.commit()
    }

    /// 读取某个卡槽已保存的频段锁定
    /// - Returns: 没有保存过则返回 nil
    func loadLock(slotID: Int) -> [String: Set<Int>]? {
        let stored = plistManager.getDictionary(key: key(for: slotID), defaultValue: [:])
        guard !stored.isEmpty else {
            return nil
        }

        var result: [String: Set<Int>] = [:]
        for (ratKey, rawValues) in stored {
            // plist 读出来可能是 [Int] / [NSNumber] / NSArray，统一转换
            let values: [Int]
            if let ints = rawValues as? [Int] {
                values = ints
            } else if let numbers = rawValues as? [NSNumber] {
                values = numbers.map(\.intValue)
            } else if let array = rawValues as? [Any] {
                values = array.compactMap { ($0 as? NSNumber)?.intValue }
            } else {
                continue
            }
            result[ratKey] = Set(values)
        }

        return result.isEmpty ? nil : result
    }

    /// 清除某个卡槽已保存的频段锁定
    func clearLock(slotID: Int) {
        plistManager.remove(key: key(for: slotID))
        plistManager.commit()
    }

    // MARK: - 重放

    /// 把已保存的频段锁定重新写回 Modem
    ///
    /// 调用时机：IPCC 安装 / 删除 / 恢复系统默认 / 刷新运营商配置 之后。
    ///
    /// - Parameter slotID: 卡槽号
    /// - Returns: 是否重放成功（没有保存过锁定时返回 false）
    @discardableResult
    func reapplyLock(slotID: Int) -> Bool {
        guard let savedBands = loadLock(slotID: slotID) else {
            // 用户没有锁定过频段，不需要处理
            return false
        }

        let controller = CellularDataController.instance

        // 卡槽未启用时不要写，避免无意义失败
        guard controller.getDeviceSlotEnabled(slotID: slotID) else {
            NSLog("[CellularInfo]<BandLock> slot %d not enabled, skip reapply", slotID)
            return false
        }

        do {
            guard let bandInfo = try controller.getSlotBandInfo(slotID: slotID) else {
                NSLog("[CellularInfo]<BandLock> cannot read band info for slot %d", slotID)
                return false
            }

            // 从 Modem 当前值开始，只覆盖我们保存过的 RAT，
            // 这样不会意外丢掉 UI 不认识的 RAT。
            let updatedActiveBands = (bandInfo.fActiveBands.mutableCopy() as? NSMutableDictionary) ?? NSMutableDictionary()

            // 用当前设备实际支持的频段做一次过滤：
            // IPCC 重载后可用频段可能变化，写入设备不支持的频段没有意义。
            let supportedDictionary = (bandInfo.fSupportedBands as? [String: Any]) ?? [:]

            for (ratKey, values) in savedBands {
                var targetValues = values

                if let supportedRaw = supportedDictionary[ratKey] {
                    let supported: Set<Int>
                    if let numbers = supportedRaw as? [NSNumber] {
                        supported = Set(numbers.map(\.intValue))
                    } else if let ints = supportedRaw as? [Int] {
                        supported = Set(ints)
                    } else {
                        supported = []
                    }

                    if !supported.isEmpty {
                        // 只保留设备当前仍然支持的频段
                        targetValues = values.intersection(supported)
                    }
                }

                updatedActiveBands[ratKey] = NSMutableArray(array: targetValues.sorted().map {
                    NSNumber(value: $0)
                })
            }

            bandInfo.fActiveBands = updatedActiveBands

            try controller.setSlotActiveBandInfo(slotID: slotID, bandInfo: bandInfo)
            NSLog("[CellularInfo]<BandLock> reapply succeeded for slot %d", slotID)
            return true
        } catch {
            NSLog("[CellularInfo]<BandLock> reapply failed for slot %d: %@",
                  slotID, error.localizedDescription)
            return false
        }
    }

    /// 对所有卡槽重放频段锁定
    /// - Returns: 成功重放的卡槽数量
    @discardableResult
    func reapplyLockForAllSlots() -> Int {
        let slotCount = CellularDataController.instance.getSlotCount()
        guard slotCount > 0 else {
            return 0
        }

        var successCount = 0
        for slotID in 1...slotCount {
            if reapplyLock(slotID: slotID) {
                successCount += 1
            }
        }

        if successCount > 0 {
            NSLog("[CellularInfo]<BandLock> reapply finished, %d slot(s) restored", successCount)
        }
        return successCount
    }
}
