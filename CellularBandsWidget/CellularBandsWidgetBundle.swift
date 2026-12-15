import WidgetKit
import SwiftUI

// ⚠️ WidgetBundleBuilder 的 buildBlock 最多接受 5 个 widget，
// 写第 6 个会直接报「Extra argument in call」。
// 现有 5 个动作已经占满，所以把两个「来回切换」放进第二个 bundle，
// 再在主 bundle 里用 `SecondBundle().body` 顶一个位置。
@main
struct CellularBandsWidgetBundle: WidgetBundle {

    var body: some Widget {
        CellularBands4GWidget()
        CellularBands5GWidget()
        CellularBandsSpeedWidget()
        CellularBandsCompatibleWidget()
        CellularBandsToggleWidgetsBundle().body
    }
}

/// 放「来回切换」类动作的第二个 bundle（不能加 @main）
struct CellularBandsToggleWidgetsBundle: WidgetBundle {

    var body: some Widget {
        CellularBandsToggleNetworkModeWidget()
        CellularBandsTogglePresetWidget()
    }
}
