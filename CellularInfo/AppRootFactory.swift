import UIKit

/// 根视图工厂
/// 精简版 App 只提供一个页面：频段设置，因此直接用导航控制器包住它。
enum AppRootFactory {

    static func makeRootViewController() -> UIViewController {
        let bandsViewController = ConfigureNetworkBandsViewController()
        let navigationController = UINavigationController(rootViewController: bandsViewController)
        return navigationController
    }
}
