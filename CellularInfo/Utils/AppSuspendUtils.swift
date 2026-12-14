import UIKit

/// 小组件动作执行完后立刻回到桌面
///
/// 与 TrollSIMSwitcher 一致：点击小组件后不停留在 App 里，
/// 直接 `suspend` 回桌面（私有 API，等同于按 Home 键，进程不退出）。
///
/// ⚠️ 这里**不能**用 `exit(0)`：
/// 写完频段后 CommCenter 会异步重评估并覆盖网络模式，
/// 所以需要持续重放约 20 秒（见 `CellularDataController.scheduleNetworkModeReplay`）。
/// 进程直接退出的话重放定时器会被杀掉，表现就是「锁了 4G 却跳回 5G」。
///
/// 因此顺序是：先申请后台任务 → 再挂起回桌面，
/// 让重放定时器在后台继续跑完。
enum AppSuspendUtils {

    /// 后台任务句柄
    private static var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    /// 立刻回到桌面，并保证重放定时器还能在后台继续跑
    static func suspendToHome() {
        beginKeepAlive()

        // 私有 API：等同于按 Home 键（App Store 不允许，TrollStore 应用可用）
        UIApplication.shared.perform(#selector(NSXPCConnection.suspend))
    }

    /// 申请后台任务
    private static func beginKeepAlive() {
        guard backgroundTask == .invalid else {
            return
        }

        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "CellularBandsWidgetReplay") {
            // 系统准备回收后台时间，收尾
            endKeepAlive()
        }

        // 重放窗口最长 20 秒，留 5 秒余量后主动结束后台任务
        DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
            endKeepAlive()
        }
    }

    /// 结束后台任务
    private static func endKeepAlive() {
        guard backgroundTask != .invalid else {
            return
        }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
