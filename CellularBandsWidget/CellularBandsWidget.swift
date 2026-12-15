import WidgetKit
import SwiftUI

// MARK: - Timeline

struct CellularBandsEntry: TimelineEntry {
    let date: Date
}

/// 小组件本身不读任何状态：点击后由系统拉起 App，在 App 里执行动作。
/// 因此时间线只需要一条「永不刷新」的静态条目。
struct CellularBandsProvider: TimelineProvider {

    func placeholder(in context: Context) -> CellularBandsEntry {
        return CellularBandsEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (CellularBandsEntry) -> Void) {
        completion(CellularBandsEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CellularBandsEntry>) -> Void) {
        let entry = CellularBandsEntry(date: Date())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

// MARK: - 动作定义

/// 小组件支持的动作
///
/// ⚠️ 这里的 `rawValue` 同时是 widget 的 kind、点击后系统传给 App 的
/// NSUserActivity.activityType，以及 widgetURL 里的动作名，
/// 必须与 App 侧 `WidgetAction` 的 rawValue 保持完全一致。
enum CellularBandsWidgetAction: String, CaseIterable {

    /// 仅 4G
    case lteOnly = "CellularBands4G"

    /// 仅 5G
    case nrOnly = "CellularBands5G"

    /// 极速模式
    case speed = "CellularBandsSpeed"

    /// 兼容模式
    case compatible = "CellularBandsCompatible"

    /// 在 4G / 5G 之间来回切换
    case toggleNetworkMode = "CellularBandsToggleNetMode"

    /// 在极速 / 兼容模式之间来回切换
    case togglePresetMode = "CellularBandsTogglePreset"

    /// 小组件库里显示的名称
    var title: String {
        switch self {
        case .lteOnly:
            return "仅 4G"
        case .nrOnly:
            return "仅 5G"
        case .speed:
            return "极速模式"
        case .compatible:
            return "兼容模式"
        case .toggleNetworkMode:
            return "4G / 5G 切换"
        case .togglePresetMode:
            return "极速 / 兼容 切换"
        }
    }

    /// 小组件库里的说明
    var subtitle: String {
        switch self {
        case .lteOnly:
            return "锁定 4G (LTE)"
        case .nrOnly:
            return "锁定 5G (NR)"
        case .speed:
            return "5G n78 · 4G B3"
        case .compatible:
            return "5G n1 / n78 / n77 · 4G B1 / B3 / B5"
        case .toggleNetworkMode:
            return "点一下在 4G 与 5G 之间切换"
        case .togglePresetMode:
            return "点一下在极速与兼容之间切换"
        }
    }

    /// 主图标（文字型动作为 nil）
    var mainSymbol: String? {
        switch self {
        case .lteOnly, .nrOnly:
            return nil
        case .speed:
            return "bolt.fill"
        case .compatible:
            return "shield.fill"
        case .toggleNetworkMode:
            return "antenna.radiowaves.left.and.right"
        case .togglePresetMode:
            return "arrow.triangle.2.circlepath"
        }
    }

    /// 主文字（图标型动作为 nil）
    var mainText: String? {
        switch self {
        case .lteOnly:
            return "4G"
        case .nrOnly:
            return "5G"
        default:
            return nil
        }
    }

    /// 右下角角标（用来区分「锁定」和「切换」）
    var badgeSymbol: String? {
        switch self {
        case .lteOnly, .nrOnly:
            return "lock.fill"
        case .toggleNetworkMode, .togglePresetMode:
            return "repeat"
        case .speed, .compatible:
            return nil
        }
    }

    /// 点击后打开 App 的 URL
    var url: URL {
        return URL(string: "cellularbands://action/\(rawValue)")!
    }
}

// MARK: - 视图

/// 锁屏圆形小组件右下角的角标
private struct BadgeView: View {

    let systemName: String

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white)
                .frame(width: 20, height: 20)

            Image(systemName: systemName)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.black)
        }
        .offset(x: 12, y: 12)
    }
}

struct CellularBandsWidgetView: View {

    @Environment(\.widgetFamily) private var family

    let action: CellularBandsWidgetAction

    var body: some View {
        Group {
            if family == .systemSmall {
                smallBody
            } else {
                circularBody
            }
        }
        .widgetURL(action.url)
        .modifier(WidgetBackgroundModifier())
    }

    /// 锁屏 / 灵动岛下方的圆形样式
    private var circularBody: some View {
        ZStack {
            if let text = action.mainText {
                Text(text)
                    .font(.system(size: 22, weight: .bold))
                    .minimumScaleFactor(0.5)
                    .padding(6)
            } else if let symbol = action.mainSymbol {
                Image(systemName: symbol)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundColor(.primary)
            }

            if let badge = action.badgeSymbol {
                BadgeView(systemName: badge)
            }
        }
        .frame(width: 44, height: 44)
    }

    /// 桌面小号小组件样式
    private var smallBody: some View {
        VStack(spacing: 6) {
            if let text = action.mainText {
                Text(text)
                    .font(.system(size: 40, weight: .bold))
                    .minimumScaleFactor(0.5)
            } else if let symbol = action.mainSymbol {
                Image(systemName: symbol)
                    .font(.system(size: 36, weight: .semibold))
            }

            Text(action.title)
                .font(.system(size: 15, weight: .semibold))

            Text(action.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(12)
    }
}

/// iOS 17 起必须显式声明容器背景，否则小组件会被系统裁成空白
private struct WidgetBackgroundModifier: ViewModifier {

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOSApplicationExtension 17.0, *) {
            content.containerBackground(.fill.tertiary, for: .widget)
        } else {
            content.background(Color.clear)
        }
    }
}

// MARK: - Widget

// 每个动作单独一个 Widget。
// 名称 / 说明这里刻意用**字面量**而不是变量：
// configurationDisplayName(_:) / description(_:) 的参数是 LocalizedStringResource，
// 只有字面量才能自动转换，传 String 变量会编译失败。

/// 仅 4G
@available(iOSApplicationExtension 16.0, *)
struct CellularBands4GWidget: Widget {

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: CellularBandsWidgetAction.lteOnly.rawValue,
                            provider: CellularBandsProvider()) { _ in
            CellularBandsWidgetView(action: .lteOnly)
        }
        .configurationDisplayName("仅 4G")
        .description("锁定 4G (LTE)")
        .supportedFamilies([.accessoryCircular, .systemSmall])
    }
}

/// 仅 5G
@available(iOSApplicationExtension 16.0, *)
struct CellularBands5GWidget: Widget {

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: CellularBandsWidgetAction.nrOnly.rawValue,
                            provider: CellularBandsProvider()) { _ in
            CellularBandsWidgetView(action: .nrOnly)
        }
        .configurationDisplayName("仅 5G")
        .description("锁定 5G (NR)")
        .supportedFamilies([.accessoryCircular, .systemSmall])
    }
}

/// 极速模式
@available(iOSApplicationExtension 16.0, *)
struct CellularBandsSpeedWidget: Widget {

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: CellularBandsWidgetAction.speed.rawValue,
                            provider: CellularBandsProvider()) { _ in
            CellularBandsWidgetView(action: .speed)
        }
        .configurationDisplayName("极速模式")
        .description("5G n78 · 4G B3")
        .supportedFamilies([.accessoryCircular, .systemSmall])
    }
}

/// 兼容模式
@available(iOSApplicationExtension 16.0, *)
struct CellularBandsCompatibleWidget: Widget {

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: CellularBandsWidgetAction.compatible.rawValue,
                            provider: CellularBandsProvider()) { _ in
            CellularBandsWidgetView(action: .compatible)
        }
        .configurationDisplayName("兼容模式")
        .description("5G n1 / n78 / n77 · 4G B1 / B3 / B5")
        .supportedFamilies([.accessoryCircular, .systemSmall])
    }
}

/// 4G / 5G 来回切换
@available(iOSApplicationExtension 16.0, *)
struct CellularBandsToggleNetworkModeWidget: Widget {

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: CellularBandsWidgetAction.toggleNetworkMode.rawValue,
                            provider: CellularBandsProvider()) { _ in
            CellularBandsWidgetView(action: .toggleNetworkMode)
        }
        .configurationDisplayName("4G / 5G 切换")
        .description("点一下在 4G 与 5G 之间切换")
        .supportedFamilies([.accessoryCircular, .systemSmall])
    }
}

/// 极速 / 兼容 来回切换
@available(iOSApplicationExtension 16.0, *)
struct CellularBandsTogglePresetWidget: Widget {

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: CellularBandsWidgetAction.togglePresetMode.rawValue,
                            provider: CellularBandsProvider()) { _ in
            CellularBandsWidgetView(action: .togglePresetMode)
        }
        .configurationDisplayName("极速 / 兼容 切换")
        .description("点一下在极速与兼容模式之间切换")
        .supportedFamilies([.accessoryCircular, .systemSmall])
    }
}
