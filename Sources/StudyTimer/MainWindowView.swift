import AppKit
import SwiftUI
import StudyTimerCore

enum MainPage { case statistics, settings }

enum StudyStyle {
    static let aqua = Color(red: 0.29, green: 0.89, blue: 0.81)
    static let pine = Color(red: 0.01, green: 0.42, blue: 0.37)
    static let ocean = Color(red: 0.07, green: 0.18, blue: 0.19)
    static let tones = [aqua, Color(red: 0.37, green: 0.73, blue: 0.96),
                        Color(red: 1, green: 0.71, blue: 0.37), Color(red: 0.76, green: 0.64, blue: 0.99), .pink]
    static func tone(_ index: Int) -> Color { tones[index % tones.count] }
    static func accent(_ scheme: ColorScheme) -> Color { scheme == .dark ? aqua : pine }
    static func duration(_ seconds: TimeInterval) -> String {
        if seconds <= 0 { return tr("0 分钟", "0 min") }
        if seconds < 60 { return TimeInput.format(seconds) }
        return TimeInput.formatMinutes(seconds)
    }
}

struct MainWindowView: View {
    @ObservedObject var model: AppModel
    let backup: () -> Void
    let csv: () -> Void
    let restore: () -> Void
    private var light: Bool { model.usesLight }
    private var language: Binding<AppLanguage> {
        Binding(get: { model.preferences.language.resolved() }, set: { model.preferences.language = $0 })
    }
    private func tab(_ page: MainPage, _ title: String, _ icon: String) -> some View {
        let selected = model.page == page
        return Button { model.page = page } label: {
            HStack(spacing: 5) { Image(systemName: icon); Text(title).fixedSize() }
                .font(.system(size: 13, weight: selected ? .semibold : .medium))
                .padding(.horizontal, 12).frame(height: 31)
                .background(.primary.opacity(selected ? 0.12 : 0.001), in: Capsule()).contentShape(Capsule())
        }.buttonStyle(HoverButtonStyle(radius: 16)).accessibilityAddTraits(selected ? .isSelected : [])
    }
    private var navigation: some View {
        HStack(spacing: 6) {
            HStack(spacing: 9) {
                Image(nsImage: NSImage(named: "StudyTimerMark") ?? NSApp.applicationIconImage).resizable().frame(width: 33, height: 33)
                VStack(alignment: .leading, spacing: 1) {
                    Text("StudyTimer").font(.system(size: 14, weight: .bold))
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }.frame(width: 164, alignment: .leading)
            Spacer(minLength: 0)
            tab(.statistics, tr("统计", "Statistics"), "chart.bar.xaxis")
            tab(.settings, tr("设置", "Settings"), "gearshape")
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                Button {
                    var next = model.preferences
                    next.lightInterface = !light
                    next.options.systemAppearance = false
                    model.preferences = next
                } label: {
                    Image(systemName: light ? "moon" : "sun.max").frame(width: 27, height: 29)
                }.buttonStyle(HoverButtonStyle()).help(tr("切换主窗口深浅外观", "Toggle window appearance"))
                    .accessibilityLabel(tr("切换主窗口深浅外观", "Toggle window appearance"))
                HoverSegments(title: tr("语言", "Language"), selection: language,
                              items: [(.chinese, "中文"), (.english, "EN")]).frame(width: 96)
            }.frame(width: 164, alignment: .trailing)
        }.padding(.horizontal, 20).frame(height: 48)
    }
    var body: some View {
        VStack(spacing: 0) {
            navigation
            Divider()
            switch model.page {
            case .statistics: StatisticsView(model: model)
            case .settings:
                SettingsView(model: model, backup: backup, csv: csv, restore: restore)
                WindowFooter(model: model)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(light ? Color(white: 0.965) : Color(red: 0.1, green: 0.115, blue: 0.133))
            .tint(light ? StudyStyle.pine : Color(red: 0.1, green: 0.61, blue: 0.53))
            .environment(\.recordPalette, model.preferences.options.palette)
            .environment(\.locale, AppLanguage.locale)
            .environment(\.colorScheme, light ? .light : .dark)
    }
}

struct WindowFooter: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Divider()
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
            Text(model.isVerification ? tr("预览版 · 独立数据，正式记录不受影响", "Preview · Separate from your study history") :
                    tr("学习记录保存在本机，凌晨 04:00 开始新的学习日。", "Saved on this Mac. A new study day starts at 04:00."))
            Spacer()
            Button(tr("打开悬浮计时器", "Show Floating Timer")) { model.showFloatingControls?() }
                .buttonStyle(HoverButtonStyle(inset: 8, height: 28)).foregroundStyle(StudyStyle.accent(scheme))
        }.padding(.horizontal, 24).frame(height: 33).foregroundStyle(.secondary)
    }
}
