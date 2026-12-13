import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {

        if #unavailable(iOS 12.0) {
            NSLog("[CellularBands] Not Supported current iOS version")
            exit(0)
        }

        // 设置App语言（必须在加载 UI 之前）
        ApplicationLanguageController.loadLanguageFromSettings()

        // iOS 12 没有 Scene，需要在 AppDelegate 中创建 Window
        if #unavailable(iOS 13.0) {
            window = UIWindow(frame: UIScreen.main.bounds)
            window!.rootViewController = AppRootFactory.makeRootViewController()
            window!.makeKeyAndVisible()
        }

        return true
    }

    @available(iOS 13.0, *)
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {

        let configuration = UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    @available(iOS 13.0, *)
    func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {

    }

    /// App从后台返回前台的调用方法
    func applicationDidBecomeActive(_ application: UIApplication) {
        // 发送通知
        NotificationCenter.default.post(name: CellularDataController.cellularDataRefreshNotificationName, object: nil)
    }

}
