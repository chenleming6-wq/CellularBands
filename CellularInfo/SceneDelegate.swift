import UIKit

@available(iOS 13.0, *)
class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?

    /// 启动时收到的小组件动作（等界面出来后再执行）
    private var pendingWidgetIdentifier: String?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {

        guard let windowScene = scene as? UIWindowScene else {
            return
        }

        window = UIWindow(windowScene: windowScene)
        window!.rootViewController = AppRootFactory.makeRootViewController()
        window!.makeKeyAndVisible()

        // 启动时把「当前预设」补写给小组件：扩展容器路径在重装 / 重启后可能变，
        // 不补写的话「极速 / 兼容 切换」的图标会和实际模式不一致。
        CellularDataController.instance.syncWidgetPresetState()

        // 点击小组件启动：优先 widgetURL，其次 NSUserActivity（activityType = widget kind）
        if let url = connectionOptions.urlContexts.first?.url {
            pendingWidgetIdentifier = url.absoluteString
        } else if let activity = connectionOptions.userActivities.first {
            pendingWidgetIdentifier = activity.activityType
        }

        if pendingWidgetIdentifier != nil {
            // 等场景连接完成再执行，避免启动流程还没走完就挂起
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.performPendingWidgetAction()
            }
        }
    }

    /// App从后台返回前台的调用方法
    func sceneDidBecomeActive(_ scene: UIScene) {
        // 发送通知
        NotificationCenter.default.post(name: CellularDataController.cellularDataRefreshNotificationName, object: nil)
    }

    /// App 已在运行时点击小组件（NSUserActivity 路径）
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        performWidgetAction(identifier: userActivity.activityType)
    }

    /// App 已在运行时点击小组件（widgetURL 路径）
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else {
            return
        }
        performWidgetAction(identifier: url.absoluteString)
    }

    // MARK: - 小组件动作

    private func performPendingWidgetAction() {
        guard let identifier = pendingWidgetIdentifier else {
            return
        }
        pendingWidgetIdentifier = nil
        performWidgetAction(identifier: identifier)
    }

    /// 执行小组件动作，然后**立刻回到桌面**
    ///
    /// 不经过界面：动作本身由 `WidgetActionHandler` 直接写 Modem，
    /// 完成后马上 `suspend` 回桌面，用户不会看到 App 界面。
    ///
    /// 回桌面后进程并不退出（`AppSuspendUtils` 里申请了后台任务），
    /// 网络模式重放定时器会继续在后台跑完，4G 锁定不会失效。
    private func performWidgetAction(identifier: String) {
        guard #available(iOS 14.0, *) else {
            return
        }

        // 认不出动作（普通启动 / 其他 URL）就什么都不做，App 正常停留
        guard let result = WidgetActionHandler.shared.handle(identifier: identifier) else {
            return
        }

        NSLog("[CellularBands]<Widget> action=%@ success=%@", identifier, result.success ? "true" : "false")

        AppSuspendUtils.suspendToHome()
    }

}
