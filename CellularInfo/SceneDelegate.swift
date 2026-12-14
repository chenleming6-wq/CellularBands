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

        // 点击小组件启动：优先 widgetURL，其次 NSUserActivity（activityType = widget kind）
        if let url = connectionOptions.urlContexts.first?.url {
            pendingWidgetIdentifier = url.absoluteString
        } else if let activity = connectionOptions.userActivities.first {
            pendingWidgetIdentifier = activity.activityType
        }

        if pendingWidgetIdentifier != nil {
            // 等根界面加载完成再执行，保证能弹出提示
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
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

    /// 把动作交给频段设置界面执行（由它负责提示与刷新）
    ///
    /// 注意：执行完不退出 App —— 网络模式锁定需要持续重放约 20 秒，
    /// 立刻退出的话重放定时器会被杀掉，4G 锁定会失效。
    private func performWidgetAction(identifier: String) {
        guard #available(iOS 14.0, *) else {
            return
        }

        guard let navigationController = window?.rootViewController as? UINavigationController,
              let bandsViewController = navigationController.viewControllers.first as? ConfigureNetworkBandsViewController else {
            return
        }

        bandsViewController.handleWidgetAction(identifier: identifier)
    }

}
