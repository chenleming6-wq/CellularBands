import WidgetKit
import SwiftUI

@main
struct CellularBandsWidgetBundle: WidgetBundle {

    var body: some Widget {
        CellularBands4GWidget()
        CellularBands5GWidget()
        CellularBandsSpeedWidget()
        CellularBandsCompatibleWidget()
        CellularBandsToggleNetworkModeWidget()
    }
}
