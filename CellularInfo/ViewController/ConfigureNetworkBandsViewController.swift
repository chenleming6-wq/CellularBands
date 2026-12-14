import Foundation
import UIKit

@available(iOS 14.0, *)
class ConfigureNetworkBandsViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {

    /// 当前实际存在 Band 的网络制式分组
    private var visibleNetworkGroups: [BandRadioAccessTechnology] = []

    /// 可编辑时顶部只保留这三类信息，其余（机型、网络名称、网络制式、信号强度、RSRP 等）全部隐藏：
    /// - 运营商名称（CarrierName）
    /// - 当前正在使用的频段（Serving Band）
    /// - 信噪比（SNR）
    private static let keptInfoItemIDs: Set<Int> = [
        CommonItemID.carrierName,
        CoreTelephonyItemID.band,
        CoreTelephonyItemID.SNR
    ]

    /// 顶部信息分组的数量
    private var infoGroupCount: Int {
        return configureNetworkBandInfoGroup.count
    }

    /// 按 `keptInfoItemIDs` 过滤信息分组，只留下需要展示的条目
    /// 没有命中条目的分组直接丢弃，界面不留空行。
    private func filteredInfoGroups(_ groups: [InfoItemGroup]) -> [InfoItemGroup] {
        var result: [InfoItemGroup] = []

        for group in groups {
            let kept = group.items.filter { Self.keptInfoItemIDs.contains($0.id) }
            guard !kept.isEmpty else {
                continue
            }
            result.append(InfoItemGroup(id: group.id, items: kept))
        }

        return result
    }

    /// 固定的网络分组顺序
    /// 只保留 5G (NR) 与 4G (LTE)，其余制式（3G / 2G）不在此界面展示。
    /// 注意：隐藏不等于清空。supportedBands / activeBands 仍会完整读取全部制式，
    /// 保存时未展示的制式会按 Modem 原值写回，不会被意外关闭。
    private let networkGroups: [BandRadioAccessTechnology] = [
        .NR,
        .LTE
    ]

    /// 每个制式在界面上允许显示的频段白名单
    /// 只显示两个预设用到的频段（5G: n1/n78/n77，4G: B1/B3/B5），其余全部隐藏。
    private func visibleBands(for rat: BandRadioAccessTechnology) -> Set<Int>? {
        switch rat {
        case .NR:
            return BandPresetConstants.visibleNRBands
        case .LTE:
            return BandPresetConstants.visibleLTEBands
        default:
            return nil
        }
    }

    /// 顶部两个模式大按钮
    private let speedModeButton = UIButton(type: .system)
    private let compatibleModeButton = UIButton(type: .system)
    private var modeButtons: [UIButton] {
        return [speedModeButton, compatibleModeButton]
    }

    /// 两个模式按钮的横向容器
    /// 它不再固定在页面顶部，而是放进表格里「恢复默认设置」的上方。
    private lazy var modeButtonStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [speedModeButton, compatibleModeButton])
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    /// 网络模式锁定所在的 section（频段分组之后）
    private var networkModeSectionIndex: Int {
        return infoGroupCount + visibleNetworkGroups.count
    }

    /// 模式按钮所在的 section（紧挨在「恢复默认设置」上方）
    private var modeSectionIndex: Int {
        return networkModeSectionIndex + 1
    }

    
    private var tableView = UITableView()

    private var configureNetworkBandInfoGroup: [InfoItemGroup] = []
    
    /// 按照 5G / 4G / WCDMA / TD-SCDMA / CDMA / 2G 分组后的 UI 数据
    private var groupOptions: [BandRadioAccessTechnology: [Band]] = [:]
    
    /// fSupportedBands 只表示：「这个设备当前允许/支持哪些 Band」
    /// 这个字典不会被 UI 修改
    private var supportedBands: [String: Set<Int>] = [:]
    
    /// fActiveBands「当前 UI 中哪些 Band 是启用状态」
    /// 用户点击 Band、全选、取消全选时，只修改这个字典
    private var activeBands: [String: Set<Int>] = [:]

    /// 从 CoreTelephony 读取到的原始 CTBandInfo
    private var originalBandInfo: CTBandInfo?

    /// 加载数据时发生的错误
    private var loadingError: Error?

    /// 是否存在尚未保存的修改
    /// false：activeBands 与 Modem 当前状态一致
    /// true：用户修改过 activeBands，但还没有保存
    private var hasUnsavedChanges = false
    
    /// 存储是否可编辑，比如卡槽未启用或者无SIM卡不允许保存
    private var canEdit = false
    
    private let cellularDataController = CellularDataController.instance

    /// 当前操作的 SIM Slot
    private var slotID = 1

    /// 实际检测到有卡的卡槽（未插卡的卡槽不显示）
    private var availableSlots: [Int] = []

    private var slotSegmentedControl: UISegmentedControl!
    private var topContainerView: UIView!
    private var segmentedSeparator: UIView!

    // MARK: - Lifecycle
    override func viewDidLoad() {
        super.viewDidLoad()

        navigationItem.title = "蜂窝频段锁"

        view.backgroundColor = .systemBackground

        // 右上角：刷新 + 版本说明 + 恢复默认，三个同款图标按钮。
        // 注意 rightBarButtonItems 的第 0 项是最靠右的那个，
        // 所以顺序是：刷新（最右）→ 版本说明 → 恢复默认（最左）。
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem( // 重启蜂窝数据按钮（沿用原刷新按钮的图标）
                image: UIImage(systemName: "arrow.clockwise"),
                style: .plain,
                target: self,
                action: #selector(onClickRestartCellularData)
            ),
            UIBarButtonItem( // 版本说明按钮（紧挨着刷新）
                image: UIImage(systemName: "info.circle"),
                style: .plain,
                target: self,
                action: #selector(onClickVersionInfo)
            ),
            UIBarButtonItem( // 恢复默认按钮
                image: UIImage(systemName: "arrow.counterclockwise"),
                style: .plain,
                target: self,
                action: #selector(onClickRestoreDefault)
            )
        ]

        // 图标按钮没有文字，给无障碍读屏补名字
        navigationItem.rightBarButtonItems?[0].accessibilityLabel = "重启蜂窝数据"
        navigationItem.rightBarButtonItems?[1].accessibilityLabel = "版本说明"
        navigationItem.rightBarButtonItems?[2].accessibilityLabel = NSLocalizedString("RestoreDefaultSettings", comment: "")

        // iOS 15 之后的版本使用新的UITableView样式
        if #available(iOS 15.0, *) {
            tableView = UITableView(frame: .zero, style: .insetGrouped)
        } else {
            tableView = UITableView(frame: .zero, style: .grouped)
        }

        tableView.delegate = self
        tableView.dataSource = self

        // 注册表格单元格
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")
        tableView.register(BandSelectionCell.self, forCellReuseIdentifier: BandSelectionCell.reuseIdentifier)

        tableView.translatesAutoresizingMaskIntoConstraints = false

        /// 创建分组选择器（内容由 refreshAvailableSlots 填充）
        slotSegmentedControl = UISegmentedControl(items: [])

        slotSegmentedControl.translatesAutoresizingMaskIntoConstraints = false

        // 不用 valueChanged，改用点击手势统一处理：
        // 点当前卡槽 = 改名，点另一个卡槽 = 切换。
        // （UISegmentedControl 对已选中的分段不会再触发 valueChanged，
        //   没法区分「切换」和「改名」。）
        let segmentTap = UITapGestureRecognizer(target: self, action: #selector(onSegmentTapped(_:)))
        segmentTap.cancelsTouchesInView = false
        slotSegmentedControl.addGestureRecognizer(segmentTap)

        // 只显示检测到有卡的卡槽，并选中默认卡槽
        refreshAvailableSlots()
        
        // 顶部选择器的容器View
        topContainerView = UIView()
        topContainerView.backgroundColor = .clear // 暂时不设置分组选择器容器的背景颜色
        topContainerView.translatesAutoresizingMaskIntoConstraints = false
        
        // 分割线
        segmentedSeparator = UIView()
        segmentedSeparator.translatesAutoresizingMaskIntoConstraints = false
        segmentedSeparator.backgroundColor = .separator
        
        if #available(iOS 26.0, *) { // iOS 26 强制显示分割线 UI风格又变了 不显示很奇怪
            segmentedSeparator.isHidden = false
        } else if #available(iOS 15.0, *) { // iOS 15.0 ～ iOS 18.x 需要考虑动态出现顶栏的分割线
            segmentedSeparator.isHidden = true
        } else { // 低版本(iOS 15以下)系统默认直接显示
            segmentedSeparator.isHidden = false
        }
        
        topContainerView.addSubview(slotSegmentedControl)
        topContainerView.addSubview(segmentedSeparator)

        view.addSubview(topContainerView)

        // 模式按钮容器不在这里加入视图，
        // 它会在表格的「恢复默认设置」上方那一行里被挂到 cell 上。
        _ = modeButtonStack

        configureModeButton(speedModeButton, mode: .speed, action: #selector(onClickSpeedMode))
        configureModeButton(compatibleModeButton, mode: .compatible, action: #selector(onClickCompatibleMode))

        // 手动设置滚动条的位置，解决位置错误的问题
        tableView.verticalScrollIndicatorInsets.top = -1.9
        
        // 设置顶部标题栏的效果
        if #available(iOS 15.0, *) {
            let appearance = UINavigationBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.shadowColor = .clear   // 移除默认的横线
            
            appearance.backgroundEffect = UIBlurEffect(style: .systemMaterial)
            
            if #available(iOS 26.0, *) { // iOS 26的顶栏又变了颜色，需要额外适配一下 iOS 15～18不需要额外适配
                if !UIUtils.getUIRequiresCompatibility() && SystemInfoUtils.getSDKMajorVersion() >= 26 { // 只有未开启兼容性模式或者SDK版本是Xcode 26的才允许这个UI效果
                    topContainerView.backgroundColor = UIColor { trait in
                        if self.traitCollection.userInterfaceStyle == .dark { // 深色模式
                            // iOS 26 顶栏色值 #242424
                            return UIColor(red: 36/255.0, green: 36/255.0, blue: 36/255.0, alpha: 1.0)
                        } else {
                            // iOS 26 顶栏色值 #f5f5f5
                            return UIColor(red: 245/255.0, green: 245/255.0, blue: 245/255.0, alpha: 1.0)
                        }
                    }
                }
            }
            
            navigationController?.navigationBar.standardAppearance = appearance
            navigationController?.navigationBar.scrollEdgeAppearance = appearance
            
        } else {
            navigationController?.navigationBar.shadowImage = UIImage()
        }
        
        // 将表格视图添加到主视图
        view.addSubview(tableView)
        tableView.translatesAutoresizingMaskIntoConstraints = false
        
        // 使用分组的AutoLayout
        NSLayoutConstraint.activate([
            topContainerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            topContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topContainerView.heightAnchor.constraint(equalToConstant: 56),
            
            slotSegmentedControl.centerYAnchor.constraint(equalTo: topContainerView.centerYAnchor),
            slotSegmentedControl.leadingAnchor.constraint(equalTo: topContainerView.leadingAnchor, constant: 16),
            slotSegmentedControl.trailingAnchor.constraint(equalTo: topContainerView.trailingAnchor, constant: -16),
            slotSegmentedControl.heightAnchor.constraint(equalToConstant: 32),
            
            segmentedSeparator.leadingAnchor.constraint(equalTo: topContainerView.leadingAnchor),
            segmentedSeparator.trailingAnchor.constraint(equalTo: topContainerView.trailingAnchor),
            segmentedSeparator.bottomAnchor.constraint(equalTo: topContainerView.bottomAnchor),
            segmentedSeparator.heightAnchor.constraint(equalToConstant: 0.5),

            // 模式按钮已经移进表格，表格直接贴着卡槽选择器
            tableView.topAnchor.constraint(equalTo: topContainerView.bottomAnchor),
            tableView.leftAnchor.constraint(equalTo: view.leftAnchor),
            tableView.rightAnchor.constraint(equalTo: view.rightAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        
        // 精简版只有这一个页面，不再显示进入提示弹窗

        // 注册监听器 当CoreTelephony数据刷新时更新数据
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onCellularDataRefresh),
            name: CellularDataController.cellularDataRefreshNotificationName,
            object: nil
        )

        // 服务看护的回报：切换后网络起不来时会自动回滚，这里提示用户
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onServiceGuardMessage(_:)),
            name: CellularDataController.serviceGuardNotificationName,
            object: nil
        )
    }

    /// 服务看护回报（切换后无服务 → 已自动回滚 / 已恢复自动模式）
    @objc private func onServiceGuardMessage(_ note: Notification) {
        guard let message = note.userInfo?["message"] as? String else {
            return
        }
        showToast(message: message)
        reloadData(force: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        // 精简版只有这一个页面，不做「无权限就退出」的判断，
        // 否则用户会看到一个一闪而过就关掉的界面。

        // 刷新数据
        reloadData()

        // 界面在前台时定时巡检网络模式，
        // 兜住「写完频段很久之后才被 CommCenter 覆盖」的情况。
        startNetworkModeWatchdog()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopNetworkModeWatchdog()
    }

    deinit {
        stopNetworkModeWatchdog()
        NotificationCenter.default.removeObserver(self)
    }

    /// 网络模式巡检定时器
    private var networkModeWatchdog: Timer?

    /// 启动巡检：每 5 秒检查一次网络模式是否被系统改掉
    private func startNetworkModeWatchdog() {
        stopNetworkModeWatchdog()

        networkModeWatchdog = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            guard let self else {
                return
            }
            _ = self.cellularDataController.enforceNetworkModeLock(slotID: self.slotID)
        }
    }

    private func stopNetworkModeWatchdog() {
        networkModeWatchdog?.invalidate()
        networkModeWatchdog = nil
    }
    
    /// 关闭界面
    /// 封装一个Android那样的 doge
    func finish(animated: Bool = true) {
        if let nav = navigationController {
            nav.popViewController(animated: animated)
        } else {
            dismiss(animated: animated)
        }
    }
    
    /// CellularDataController 数据发生变化
    @objc private func onCellularDataRefresh() {
        reloadData()
        // 数据刷新往往意味着 CommCenter 刚做过一轮重评估，顺手把网络模式纠正回来
        _ = cellularDataController.enforceNetworkModeLock(slotID: slotID)
    }

    /// 用户点击右上角「重启蜂窝数据」按钮
    ///
    /// 原先这里是「状态刷新」，现改为重启蜂窝网络服务（CommCenter）。
    /// 属于破坏性操作，必须二次确认。
    @objc private func onClickRestartCellularData() {
        let alert = UIAlertController(
            title: "重启蜂窝数据",
            message: "将重启蜂窝网络服务，移动网络会中断数秒后恢复。\n已锁定的频段和网络模式会在恢复后自动重新应用。",
            preferredStyle: .alert
        )

        // 取消按钮
        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil))

        // 重启按钮（红色，破坏性操作）
        alert.addAction(UIAlertAction(title: "重启", style: .destructive) { [weak self] _ in
            self?.performRestartCellularData()
        })

        present(alert, animated: true, completion: nil)
    }

    /// 真正执行重启，并在完成后刷新界面
    private func performRestartCellularData() {
        showToast(message: "正在重启蜂窝网络服务…")

        cellularDataController.restartCellularService(slotID: slotID) { [weak self] success, message in
            guard let self else {
                return
            }
            self.showToast(message: message)
            // 重启后 Modem 状态全部回到默认值，重新读一遍
            self.reloadData(force: true)
        }
    }

    /// 点击卡槽分段
    ///
    /// - 点**当前已选中**的卡槽 → 弹出改名弹窗
    /// - 点**另一个**卡槽 → 切换到该卡槽
    @objc private func onSegmentTapped(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .ended else {
            return
        }

        let count = slotSegmentedControl.numberOfSegments
        guard count > 0, availableSlots.count == count else {
            return
        }

        // 按点击位置换算分段下标（分段等宽）
        let width = slotSegmentedControl.bounds.width / CGFloat(count)
        guard width > 0 else {
            return
        }

        let location = gesture.location(in: slotSegmentedControl)
        let tapped = Int(location.x / width)
        guard tapped >= 0, tapped < count else {
            return
        }

        let currentIndex = availableSlots.firstIndex(of: slotID) ?? 0

        if tapped == currentIndex {
            // 点的是当前卡槽：改名
            onClickRenameSlot()
            return
        }

        // 点的是另一个卡槽：切换
        slotSegmentedControl.selectedSegmentIndex = tapped
        slotID = availableSlots[tapped]
        reloadData(force: true)
    }

    // MARK: - 卡槽

    /// 只保留检测到有卡的卡槽
    ///
    /// 没插卡的卡槽不显示；一张卡都没检测到时退回卡槽 1，
    /// 这样界面仍然能显示「无 SIM 卡」的提示，而不是一片空白。
    private func refreshAvailableSlots() {
        let slotCount = cellularDataController.getSlotCount()

        var detected: [Int] = []
        if slotCount > 0 {
            for i in 1...slotCount where cellularDataController.getDeviceSlotEnabled(slotID: i) {
                detected.append(i)
            }
        }
        if detected.isEmpty {
            detected = [1]
        }

        if detected != availableSlots {
            availableSlots = detected
            slotSegmentedControl.removeAllSegments()
            for (index, slot) in availableSlots.enumerated() {
                slotSegmentedControl.insertSegment(withTitle: slotTitle(for: slot), at: index, animated: false)
            }
        } else {
            // 卡槽集合没变，但名称可能被改过
            for (index, slot) in availableSlots.enumerated() {
                slotSegmentedControl.setTitle(slotTitle(for: slot), forSegmentAt: index)
            }
        }

        if !availableSlots.contains(slotID) {
            let preferred = cellularDataController.getDataPreferredSlotID()
            slotID = availableSlots.contains(preferred) ? preferred : availableSlots[0]
        }
        slotSegmentedControl.selectedSegmentIndex = availableSlots.firstIndex(of: slotID) ?? 0
    }

    /// 卡槽显示名：自定义名称优先，否则用默认的「卡 N」
    private func slotTitle(for slotID: Int) -> String {
        if let custom = SlotNameUtils.shared.name(for: slotID) {
            return custom
        }
        return String.localizedStringWithFormat(NSLocalizedString("SlotNumber", comment: ""), slotID)
    }

    /// 给当前卡槽改名（由点击当前卡槽触发）
    @objc private func onClickRenameSlot() {
        let alert = UIAlertController(
            title: "卡槽名称",
            message: "当前卡槽：\(slotTitle(for: slotID))",
            preferredStyle: .alert
        )

        alert.addTextField { [weak self] textField in
            guard let self else {
                return
            }
            textField.text = SlotNameUtils.shared.name(for: self.slotID)
            textField.placeholder = self.slotTitle(for: self.slotID)
            textField.clearButtonMode = .whileEditing
        }

        alert.addAction(UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel))
        alert.addAction(UIAlertAction(title: NSLocalizedString("Confirm", comment: ""), style: .default) { [weak self] _ in
            guard let self else {
                return
            }
            let text = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // 留空等于恢复默认的「卡 N」
            SlotNameUtils.shared.setName(text, for: self.slotID)
            self.refreshAvailableSlots()
        })

        present(alert, animated: true)
    }

    // MARK: - 版本说明

    /// 版本说明文案：固定署名 + 当前安装包的真实版本号
    ///
    /// 版本号不再写死：CI 每次构建都会把 `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`
    /// 改成自增值（见 workflows/build-ipa.yml 的 Auto version 步骤），
    /// 这里直接从 Info.plist 读，装哪个包就显示哪个版本。
    private static var versionNote: String {
        let short = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "-"
        let build = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "-"
        return "陈乐明开发设计🤣仅供娱乐\n版本 \(short)（build \(build)）"
    }

    /// 导航栏 info 按钮：弹出固定文案
    @objc private func onClickVersionInfo() {
        let alert = UIAlertController(title: "版本说明", message: Self.versionNote, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: NSLocalizedString("Confirm", comment: ""), style: .default))
        present(alert, animated: true)
    }

    /// 刷新数据
    /// force = 是否强制刷新数据
    private func reloadData(force: Bool = false) {

        // 先重新检测哪些卡槽有卡（插拔卡后能自动反映）
        refreshAvailableSlots()

        // 判断是否允许编辑
        canEdit = cellularDataController.getDeviceSlotEnabled(slotID: slotID)

        // 获取基本信息
        let allInfoGroups = cellularDataController.getConfigureNetworkBandInfoGroup(slotID: slotID)

        if canEdit {
            // 可编辑时只保留运营商名称 / 当前使用频段 / 信噪比，收紧界面
            configureNetworkBandInfoGroup = filteredInfoGroups(allInfoGroups)
        } else {
            // 卡槽不可编辑（无 SIM 卡 / 未启用）时全量展示，用来说明为什么不能改
            configureNetworkBandInfoGroup = allInfoGroups
        }
        
        if force {
            // 这一次 reload 是完整重新读取 Modem 状态，
            // 因此旧的未保存修改会被丢弃。
            hasUnsavedChanges = false
        }
        
        if hasUnsavedChanges == false { // 如果有未保存的频段信息则只刷新基本信息

            groupOptions.removeAll()
            visibleNetworkGroups.removeAll()
            supportedBands.removeAll()
            activeBands.removeAll()

            originalBandInfo = nil
            loadingError = nil
            
            do {
                // 获取 CTBandInfo
                let bandInfo = try cellularDataController.getSlotBandInfo(slotID: slotID)

                guard let bandInfo else {
                    return
                }
                
                originalBandInfo = bandInfo

                let activeDictionary = (bandInfo.fActiveBands as? [String: Any]) ?? [:]

                for (ratKey, values) in activeDictionary {
                    let numbers = (values as? [NSNumber] ?? [])
                    activeBands[ratKey] = Set(numbers.map(\.intValue))
                }

                /*
                 fSupportedBands：
                 当前设备允许显示/配置的 Band。
                 这里绝对不能把 SupportedBands 添加到 activeBands。
                 Supported ≠ Active。
                 Supported 只负责决定 UI 显示哪些按钮。
                 */
                let supportedDictionary = (bandInfo.fSupportedBands as? [String: Any]) ?? [:]

                for (ratKey, values) in supportedDictionary {

                    let bandValues = Set((values as? [NSNumber] ?? []).map(\.intValue))
                    supportedBands[ratKey] = bandValues

                    // 根据 SupportedBands 构建 UI
                    let rat = BandRadioAccessTechnology.from(key: ratKey)

                    guard networkGroups.contains(rat) else {
                        continue
                    }

                    // 只展示两个预设用到的频段，其余频段按钮全部隐藏。
                    // 注意：这里只是不显示，supportedBands / activeBands 仍保留完整数据，
                    // 保存时未显示的频段会按 Modem 原值写回，不会被意外关闭。
                    let visibleValues: Set<Int>
                    if let whitelist = visibleBands(for: rat) {
                        visibleValues = bandValues.intersection(whitelist)
                    } else {
                        visibleValues = bandValues
                    }

                    guard !visibleValues.isEmpty else {
                        continue
                    }

                    groupOptions[rat, default: []].append(contentsOf: visibleValues.map {
                        Band(rat: rat, value: $0)
                    })

                }

                // 按照rat排序
                for group in networkGroups {
                    groupOptions[group]?.sort {
                        $0.value < $1.value
                    }
                }

                // 只显示实际存在 Band 的网络制式
                visibleNetworkGroups = networkGroups.filter {
                    guard let bands = groupOptions[$0] else {
                        return false
                    }

                    return !bands.isEmpty
                }

            } catch {
                loadingError = error
            }
        }
        
        // UI刷新
        tableView.reloadData()
    }

    // MARK: - 设置总分组数量
    func numberOfSections(in tableView: UITableView) -> Int {
        if canEdit { // 已启用SIM卡的时候再允许编辑
            // 顶部信息 + 频段分组 + 网络模式 + 模式按钮（恢复默认已移到导航栏）
            return modeSectionIndex + 1
        } else {
            return infoGroupCount
        }
    }
    
    // MARK: - 设置每个分组的Cell数量
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section < infoGroupCount {
            return configureNetworkBandInfoGroup[section].items.count
        } else {
            return 1
        }
    }

    // MARK: 设置每一组Section的HeaderView
    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {

        guard section >= infoGroupCount else {
            return nil
        }

        let bandSection = section - infoGroupCount

        guard bandSection < visibleNetworkGroups.count else {
            return nil
        }

        let group = visibleNetworkGroups[bandSection]

        let header = BandSectionHeaderView(reuseIdentifier: nil)

        header.titleLabel.text = group.displayName

        header.onSelectAll = { [weak self] in
            self?.selectAllBands(in: group)
        }

        header.onDeselectAll = { [weak self] in
            self?.deselectAllBands(in: group)
        }

        return header
    }

    // MARK: 设置Section的HeadView的高度
    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        // 选择频段的HeadView高度为40 其余section为系统默认
        if section >= infoGroupCount && section < networkModeSectionIndex {
            return 40
        }
        // 网络模式 / 模式按钮分组没有标题，留一小段间距即可
        if section == networkModeSectionIndex || section == modeSectionIndex {
            return 8
        }
        return UITableView.automaticDimension
    }
    
    // MARK: - 设置每个分组的顶部标题
    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return nil
    }
    
    // MARK: - 设置每个分组的底部标题 可以为分组设置尾部文本，如果没有尾部可以返回 nil
    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return section == modeSectionIndex
            ? loadingError?.localizedDescription
            : nil
    }

    // MARK: - 构造每个Cell
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {

        if indexPath.section < infoGroupCount { // 基本信息组（仅在不可编辑时展示）
            let cell = UITableViewCell(style: .default, reuseIdentifier: "Cell")
            // 获取数据
            let item = configureNetworkBandInfoGroup[indexPath.section].items[indexPath.row]
            cell.textLabel?.text = item.text
            cell.textLabel?.numberOfLines = 0 // 允许换行
            cell.selectionStyle = .none // 取消点击特效
            return cell
        } else if indexPath.section >= infoGroupCount &&
                    indexPath.section < (infoGroupCount + visibleNetworkGroups.count) { // 设置频段组
            // 设置频段的Cell
            let cell = tableView.dequeueReusableCell(withIdentifier: BandSelectionCell.reuseIdentifier, for: indexPath) as! BandSelectionCell

            let group = visibleNetworkGroups[indexPath.section - infoGroupCount]

            /*
             options = SupportedBands
             activeBands = ActiveBands
             Cell 根据这两个数据决定：
             1. 显示哪些 Band
             2. 哪些 Band 显示为选中
             */
            cell.configure(options: groupOptions[group] ?? [], activeBands: activeBands)

            cell.onToggle = { [weak self] band in
                self?.toggleBands(band)
            }

            return cell
        } else if indexPath.section == networkModeSectionIndex { // 网络模式锁定行
            return makeNetworkModeCell()
        }

        // 最后一组：模式按钮（恢复默认已移到导航栏）
        return makeModeButtonCell()
    }

    /// 网络模式锁定行：仅 4G / 仅 5G
    ///
    /// 选中后立即写入 Modem 并落盘，之后每次写频段都会按这个值强制重放，
    /// 不会再出现「锁了 4G 点模式按钮却跳回 5G」。
    private func makeNetworkModeCell() -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none

        let control = UISegmentedControl(items: NetworkModeOption.allCases.map { $0.title })
        control.translatesAutoresizingMaskIntoConstraints = false
        // 没有有效锁定时不高亮任何一段，避免显示出一个并不存在的状态
        if let current = currentNetworkModeOption(),
           let index = NetworkModeOption.allCases.firstIndex(of: current) {
            control.selectedSegmentIndex = index
        } else {
            control.selectedSegmentIndex = UISegmentedControl.noSegment
        }
        control.addTarget(self, action: #selector(onNetworkModeChanged(_:)), for: .valueChanged)
        cell.contentView.addSubview(control)

        NSLayoutConstraint.activate([
            control.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
            control.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            control.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
            control.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -10),
            control.heightAnchor.constraint(equalToConstant: 34)
        ])

        return cell
    }

    /// 当前生效的网络模式选项
    /// 优先用 App 内显式锁定的值；没有锁定时按 Modem 当前值推断，仅用于界面展示。
    /// - Returns: nil 表示当前没有可识别出的锁定状态
    private func currentNetworkModeOption() -> NetworkModeOption? {
        if let locked = cellularDataController.getNetworkModeLock(slotID: slotID) {
            return locked
        }

        if let raw = cellularDataController.getSlotNetworkModeRaw(slotID: slotID) {
            // Dual = 4G + 5G 都允许（仅 5G 用的就是这种掩码，见 NetworkModeOption）
            if raw.selection.contains("Dual") {
                return .nrOnly
            }
            if raw.selection.contains("NR") {
                return .nrOnly
            }
            if raw.selection.contains("LTE") {
                return .lteOnly
            }
        }

        return nil
    }

    /// 网络模式分段选择变化：立即写入并落盘
    @objc private func onNetworkModeChanged(_ sender: UISegmentedControl) {
        guard NetworkModeOption.allCases.indices.contains(sender.selectedSegmentIndex) else {
            return
        }

        let option = NetworkModeOption.allCases[sender.selectedSegmentIndex]

        if cellularDataController.setNetworkModeLock(slotID: slotID, option: option) {
            showToast(message: "网络模式：\(option.title)")
        } else {
            showToast(message: NSLocalizedString("SettingFailed", comment: ""))
            // 写入失败时把分段选择器恢复到真实状态
            reloadData(force: true)
        }
    }

    /// 把两个模式按钮装进一个 cell
    /// 每次都新建 cell，并把按钮容器重新挂到新 cell 上，
    /// 避免复用时约束残留。
    private func makeModeButtonCell() -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        cell.selectionStyle = .none
        cell.backgroundColor = .clear

        // 每次重建 cell 都按 Modem 当前频段刷新一次高亮
        updateModeButtonAppearance()

        modeButtonStack.removeFromSuperview()
        cell.contentView.addSubview(modeButtonStack)

        NSLayoutConstraint.activate([
            modeButtonStack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 10),
            modeButtonStack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            modeButtonStack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16),
            modeButtonStack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -10),
            modeButtonStack.heightAnchor.constraint(equalToConstant: 72)
        ])

        return cell
    }
    
    // MARK: - Cell的点击事件
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        // 「恢复默认」已改成导航栏按钮，表格里不再有可点击的行
        tableView.deselectRow(at: indexPath, animated: true)
    }

    // MARK: - UITableView滚动滚动条
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if #unavailable(iOS 26.0) { // iOS 26.0取消了横线效果 但是去掉横线很难看，因此保留横线常驻
            if #available(iOS 15.0, *) { // 只有iOS 15.0开始才有这个效果，低版本不需要
                let showLine = scrollView.contentOffset.y > 5
                segmentedSeparator.isHidden = !showLine
            }
        }
    }

    /// 点击单个频段
    private func toggleBands(_ band: Band) {

        let ratKey = activeBands.keys.first {
            BandRadioAccessTechnology.from(key: $0) == band.rat
        }

        guard let ratKey else {
            return
        }

        var values = activeBands[ratKey, default: []]

        if values.contains(band.value) {
            // 当前已启用 → 删除
            values.remove(band.value)
        } else {
            // 当前未启用 → 添加
            values.insert(band.value)
        }

        activeBands[ratKey] = values

        // 点一下复选框立即生效，不需要再点保存
        applyImmediately()
    }
    
    /// 全选当前网络制式
    private func selectAllBands(in rat: BandRadioAccessTechnology) {

        for band in groupOptions[rat] ?? [] {

            guard let ratKey = supportedBands.keys.first(where: {
                BandRadioAccessTechnology.from(key: $0) == band.rat
            }) else {
                continue
            }

            activeBands[
                ratKey,
                default: []
            ].insert(band.value)
        }

        applyImmediately()
    }

    /// 取消当前网络制式的全部 Band
    private func deselectAllBands(in rat: BandRadioAccessTechnology) {

        for band in groupOptions[rat] ?? [] {

            guard let ratKey = supportedBands.keys.first(where: {
                BandRadioAccessTechnology.from(key: $0) == band.rat
            }) else {
                continue
            }

            activeBands[
                ratKey,
                default: []
            ].remove(band.value)
        }

        applyImmediately()
    }

    /// 把当前界面上的勾选状态立即写入 Modem 并落盘
    ///
    /// 勾选 / 取消勾选 / 全选 / 取消全选都会走到这里，
    /// 因此界面上不再需要「保存 / 提交」按钮。
    private func applyImmediately() {

        guard canEdit else {
            showToast(message: NSLocalizedString("SettingFailed", comment: ""))
            return
        }

        let success = cellularDataController.applyCustomActiveBands(slotID: slotID, activeBands: activeBands)

        if success {
            // 勾选本身就是一种锁定状态，需要落盘，
            // 否则 IPCC 重载后这套组合会被 CommCenter 冲掉。
            BandLockPersistenceUtils.shared.saveLock(slotID: slotID, activeBands: activeBands)
            hasUnsavedChanges = false
            tableView.reloadData()
        } else {
            showToast(message: NSLocalizedString("SettingFailed", comment: ""))
            // 写入失败时以 Modem 真实状态为准，把界面回滚
            reloadData(force: true)
            return
        }

        // 稍后从 Modem 回读一次，确认写入确实生效（同时避免勾选框闪烁）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.reloadData(force: true)
        }
    }
    
    /// 导航栏「恢复默认」按钮
    @objc private func onClickRestoreDefault() {
        restoreDefaultActiveBands()
    }

    /// 恢复默认网络频段设置
    private func restoreDefaultActiveBands() {
        
        // 设置一个弹窗
        let alert = UIAlertController(
            title: NSLocalizedString("Alert", comment: ""),
            message: NSLocalizedString("RestoreDefaultActiveBandsWarningMessage", comment: ""),
            preferredStyle: .alert
        )

        // 确定按钮 红色
        let confirmAction = UIAlertAction(title: NSLocalizedString("Confirm", comment: ""), style: .destructive) { _ in
            if self.cellularDataController.restoreSlotActiveBand(slotID: self.slotID) != nil {
                // 「恢复默认」= 恢复所有频段，等于用户明确放弃锁定，
                // 因此需要清掉持久化快照，否则 IPCC 变更后会把旧的锁定内容重新写回 Modem。
                BandLockPersistenceUtils.shared.clearLock(slotID: self.slotID)
                self.sendMessage(message: NSLocalizedString("DefaultNetworkBandRestored", comment: ""))
            } else {
                UIUtils.showAlert(message: NSLocalizedString("FailedRestoreDefaultNetworkBand", comment: ""), in: self)
            }
            self.reloadData(force: true)
        }

        // 关闭按钮 蓝色
        let cancelAction = UIAlertAction(title: NSLocalizedString("Cancel", comment: ""), style: .cancel, handler: nil)

        // 添加按钮，iOS 会自动按照规范排列
        alert.addAction(confirmAction)
        alert.addAction(cancelAction)

        // 显示弹窗
        present(alert, animated: true, completion: nil)
    }
    
    private func showEntryTipsAlert() {
        if SettingsUtils.instance.getShowConfigureNetworkBandsEntryTips() {
            // 强行不让View可以点击
            self.view.isUserInteractionEnabled = false
            // 设置一个弹窗
            let alert = UIAlertController(
                title: NSLocalizedString("Alert", comment: ""),
                message: NSLocalizedString("ConfigureNetworkBandsEntryTipsMessage", comment: ""),
                preferredStyle: .alert
            )
            
            // 继续 按钮
            let continueAction = UIAlertAction(title: NSLocalizedString("Continue", comment: ""), style: .destructive) { _ in
                // 恢复View点击
                self.view.isUserInteractionEnabled = true
            }
            
            // 关闭 按钮
            let exitAction = UIAlertAction(title: NSLocalizedString("Exit", comment: ""), style: .cancel) { _ in
                SettingsUtils.instance.setShowConfigureNetworkBands(show: false) // 关闭进入权限
                self.finish() // 关闭当前界面
            }
            
            // 不再提示 按钮
            let disableAlertAction = UIAlertAction(title: NSLocalizedString("DontShowAgain", comment: ""), style: .default) { _ in
                // 设置不再显示提示
                SettingsUtils.instance.setShowConfigureNetworkBandsEntryTips(show: false)
                // 恢复View点击
                self.view.isUserInteractionEnabled = true
            }
            
            alert.addAction(disableAlertAction)
            alert.addAction(continueAction)
            alert.addAction(exitAction)
            
            // 显示弹窗
            self.present(alert, animated: true, completion: nil)
        }
    }

    // MARK: - 模式按钮

    /// 配置模式大按钮的外观与点击事件
    private func configureModeButton(_ button: UIButton, mode: BandPresetMode, action: Selector) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.backgroundColor = .secondarySystemGroupedBackground
        button.layer.cornerRadius = 14
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.separator.cgColor
        button.addTarget(self, action: action, for: .touchUpInside)

        // 标题 + 副标题（说明保留哪些频段）
        let titleLabel = UILabel()
        titleLabel.text = mode.title
        titleLabel.font = .systemFont(ofSize: 18, weight: .medium)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        let subtitleLabel = UILabel()
        subtitleLabel.text = mode.subtitle
        subtitleLabel.font = .systemFont(ofSize: 12)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 2
        subtitleLabel.adjustsFontSizeToFitWidth = true
        subtitleLabel.minimumScaleFactor = 0.8
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        button.addSubview(titleLabel)
        button.addSubview(subtitleLabel)

        NSLayoutConstraint.activate([
            titleLabel.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            titleLabel.topAnchor.constraint(equalTo: button.topAnchor, constant: 14),
            subtitleLabel.centerXAnchor.constraint(equalTo: button.centerXAnchor),
            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            subtitleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: button.leadingAnchor, constant: 6),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: button.trailingAnchor, constant: -6)
        ])
    }

    /// 当前生效的预设模式（按 Modem 实际频段判断）
    ///
    /// 判定方式：把两个预设的 4G / 5G 频段与 `activeBands` 逐个比对，
    /// 完全一致的那个就是「当前模式」；两个都不一致（例如手动勾选过、
    /// 或点了恢复默认）就返回 nil，两个按钮都不高亮。
    ///
    /// 注意要和设备实际支持的频段取交集后再比：
    /// 写入 Modem 时就是 `预设 ∩ 支持`，不支持的频段本来就不会被写进去。
    ///
    /// ⚠️ 锁定了「仅 4G / 仅 5G」时**只比被锁定的那个制式**：
    /// 点模式按钮只改锁定制式的频段，另一个制式保持 Modem 原值，
    /// 拿它去和预设比会永远对不上，导致两个按钮都不高亮。
    private func currentPresetMode() -> BandPresetMode? {
        func bands(of dict: [String: Set<Int>], for rat: BandRadioAccessTechnology) -> Set<Int>? {
            for (key, values) in dict where BandRadioAccessTechnology.from(key: key) == rat {
                return values
            }
            return nil
        }

        let locked = cellularDataController.getNetworkModeLock(slotID: slotID)
        let checkNR = (locked != .lteOnly)
        let checkLTE = (locked != .nrOnly)

        let activeNR = checkNR ? bands(of: activeBands, for: .NR) : nil
        let activeLTE = checkLTE ? bands(of: activeBands, for: .LTE) : nil

        if checkNR && activeNR == nil {
            return nil
        }
        if checkLTE && activeLTE == nil {
            return nil
        }

        let supportedNR = bands(of: supportedBands, for: .NR) ?? []
        let supportedLTE = bands(of: supportedBands, for: .LTE) ?? []

        let candidates: [BandPresetMode] = [.speed, .compatible]
        for mode in candidates {
            let expectedNR = supportedNR.isEmpty ? mode.nrBands : mode.nrBands.intersection(supportedNR)
            let expectedLTE = supportedLTE.isEmpty ? mode.lteBands : mode.lteBands.intersection(supportedLTE)

            if checkNR {
                guard !expectedNR.isEmpty, let activeNR, activeNR == expectedNR else {
                    continue
                }
            }

            if checkLTE {
                guard !expectedLTE.isEmpty, let activeLTE, activeLTE == expectedLTE else {
                    continue
                }
            }

            return mode
        }

        return nil
    }

    /// 指定预设当前是否生效
    private func isPresetModeActive(_ mode: BandPresetMode) -> Bool {
        guard let current = currentPresetMode() else {
            return false
        }
        switch (current, mode) {
        case (.speed, .speed), (.compatible, .compatible):
            return true
        default:
            return false
        }
    }

    /// 刷新两个模式按钮的高亮：当前生效的那个显示为淡蓝色
    private func updateModeButtonAppearance() {
        applyModeButtonStyle(speedModeButton, isActive: isPresetModeActive(.speed))
        applyModeButtonStyle(compatibleModeButton, isActive: isPresetModeActive(.compatible))
    }

    private func applyModeButtonStyle(_ button: UIButton, isActive: Bool) {
        if isActive {
            // 淡蓝色底 + 蓝色描边，和未选中的灰白按钮一眼能分开
            button.backgroundColor = UIColor.systemBlue.withAlphaComponent(0.15)
            button.layer.borderWidth = 1.5
            button.layer.borderColor = UIColor.systemBlue.withAlphaComponent(0.55).cgColor
        } else {
            button.backgroundColor = .secondarySystemGroupedBackground
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor.separator.cgColor
        }
    }

    /// 点击「极速模式」：立即生效，不弹窗
    @objc private func onClickSpeedMode() {
        applyPresetMode(.speed)
    }

    /// 点击「兼容模式」：立即生效，不弹窗
    @objc private func onClickCompatibleMode() {
        applyPresetMode(.compatible)
    }

    /// 应用预设模式：直接写入 Modem 并落盘，无确认弹窗
    private func applyPresetMode(_ mode: BandPresetMode) {
        guard canEdit else {
            showToast(message: NSLocalizedString("SettingFailed", comment: ""))
            return
        }

        guard let appliedBands = cellularDataController.applyBandPreset(slotID: slotID, mode: mode) else {
            showToast(message: NSLocalizedString("SettingFailed", comment: ""))
            return
        }

        // 预设本身就是一种锁定状态，需要落盘，
        // 否则 IPCC 重载后这套组合会被 CommCenter 冲掉。
        BandLockPersistenceUtils.shared.saveLock(slotID: slotID, activeBands: appliedBands)

        // 提示里带上「锁定值」和「基带实际驻留的制式」。
        // 刚写完 Modem 时基带正在重新注册，这一瞬间读到的必然是无服务，
        // 直接显示「实际 无服务」会让人以为写坏了 ——
        // 这时只报「重新注册中」，最终结果交给服务看护回报。
        let modeText = currentNetworkModeOption()?.title ?? "未锁定"
        if cellularDataController.hasRegisteredService(slotID: slotID) {
            showToast(message: "\(mode.title) 已生效 · 锁定 \(modeText) · 实际 \(actualGenerationText())")
        } else {
            showToast(message: "\(mode.title) 已生效 · 锁定 \(modeText) · 网络重新注册中…")
        }
        reloadData(force: true)
    }

    /// 基带当前实际驻留的制式文字
    private func actualGenerationText() -> String {
        switch cellularDataController.getSlotActualGeneration(slotID: slotID) {
        case ._2G:
            return "2G"
        case ._3G:
            return "3G"
        case ._4G:
            return "4G"
        case ._5G:
            return "5G"
        case .noService:
            return "无服务"
        case .noPermission:
            return "无权限"
        case .unknown:
            return "未知"
        }
    }

    /// 轻量提示（替换原 AppBadge 动画，精简版没有 TabBar）
    private func showToast(message: String) {
        let toast = UILabel()
        toast.text = message
        toast.font = .systemFont(ofSize: 15, weight: .medium)
        toast.textColor = .white
        toast.backgroundColor = UIColor.black.withAlphaComponent(0.8)
        toast.textAlignment = .center
        toast.numberOfLines = 0
        toast.layer.cornerRadius = 10
        toast.layer.masksToBounds = true
        toast.alpha = 0
        toast.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toast)

        NSLayoutConstraint.activate([
            toast.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -40),
            toast.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -60),
            toast.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])

        UIView.animate(withDuration: 0.25) {
            toast.alpha = 1
        } completion: { _ in
            UIView.animate(withDuration: 0.3, delay: 1.2, options: []) {
                toast.alpha = 0
            } completion: { _ in
                toast.removeFromSuperview()
            }
        }
    }

    /// 展示消息（保留原方法名，内部改为 Toast）
    private func sendMessage(message: String, stay: Float = 1.5) {
        showToast(message: message)
    }
}
