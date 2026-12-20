import SwiftUI
import AppKit
import StudyTimerCore
import UserNotifications
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var model: AppModel
    let backup: () -> Void
    let csv: () -> Void
    let restore: () -> Void
    @State private var tab = 0
    @State private var permission: UNAuthorizationStatus?
    @State private var banners = false
    @State private var login = SMAppService.Status.notRegistered
    @State private var loginError: String?
    @State private var folderError: String?

    var body: some View {
        VStack(spacing: 21) {
            HoverSegments(title: tr("设置", "Settings"), selection: $tab,
                          items: [(0, tr("通用", "General")), (1, tr("外观与预设", "Appearance & Presets")),
                                  (2, tr("数据", "Data"))], height: 30, radius: 8)
                .frame(width: 466).padding(.top, 21)
            ScrollView {
                VStack(spacing: 17) {
                    switch tab {
                    case 0: general
                    case 1: appearance
                    default: data
                    }
                }.frame(width: 506).padding(.bottom, 18).frame(maxWidth: .infinity)
            }
        }
            .buttonStyle(HoverButtonStyle.action)
            .environment(\.locale, AppLanguage.locale)
            .task(id: model.preferences.notifications) { await refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await refresh() }
            }
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 13, weight: .semibold)).padding(.leading, 3)
            VStack(spacing: 6) { content() }
                .padding(.vertical, 9).padding(.horizontal, 16)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
        }
    }

    private func row<Content: View>(_ title: String, _ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).frame(width: 20).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title)
            Spacer()
            content()
        }.frame(minHeight: 32)
    }

    private func option(_ title: String, _ symbol: String, isOn: Binding<Bool>) -> some View {
        row(title, symbol) { Toggle(title, isOn: isOn).labelsHidden().toggleStyle(.switch) }
    }

    private func refresh() async {
        guard !model.isVerification else { return }
        login = SMAppService.mainApp.status
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        permission = settings.authorizationStatus
        banners = settings.alertSetting == .enabled
    }

    private var openAtLogin: Binding<Bool> {
        Binding(get: { login == .enabled || login == .requiresApproval }, set: { value in
            guard !model.isVerification else { return }
            loginError = nil
            do {
                if value { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
            } catch { loginError = error.localizedDescription }
            login = SMAppService.mainApp.status
        })
    }

    @ViewBuilder private var general: some View {
        group(tr("通用", "General")) {
            row(tr("语言", "Language"), "globe") {
                Picker(tr("语言", "Language"), selection: $model.preferences.language) {
                    Text(tr("跟随系统", "System Default")).tag(AppLanguage.system)
                    Text("简体中文").tag(AppLanguage.chinese)
                    Text("English").tag(AppLanguage.english)
                }.labelsHidden().frame(width: 166)
            }
            Divider()
            option(tr("登录时启动", "Open at login"), "power", isOn: openAtLogin).disabled(model.isVerification)
            if login == .requiresApproval {
                Button(tr("前往系统设置批准登录项", "Approve in Login Items")) {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
            if let loginError { Text(loginError).foregroundStyle(.red).font(.caption) }
            Divider()
            row(tr("开始、暂停或继续", "Start, pause or resume"), "keyboard") {
                ShortcutRecorder(model: model)
            }
            if model.isVerification {
                Text(tr("预览版只检测快捷键冲突，不接管正式版的快捷键。", "Preview checks for conflicts without registering a global shortcut."))
                    .foregroundStyle(.secondary).font(.caption)
            }
            if model.shortcutUnavailable {
                Text(tr("快捷键不可用，请换一个组合。", "Shortcut unavailable. Choose another combination."))
                    .foregroundStyle(.orange).font(.caption)
            }
        }
        group(tr("忘记暂停提醒", "Idle reminder")) {
            row(tr("无操作后返回时询问", "Ask when I return after"), "person.crop.circle.badge.clock") {
                Picker(tr("无操作时长", "Idle time"), selection: $model.preferences.options.idleMinutes) {
                    Text(tr("关闭", "Off")).tag(0)
                    ForEach([5,10,15,20,30,45,60], id: \.self) { n in
                        Text(tr("\(n) 分钟", "\(n) min")).tag(n)
                    }
                }
                // AppKit caches the selected item's title when the numeric tag stays the same.
                .id(model.preferences.language.resolved())
                .labelsHidden().frame(width: 114)
            }
            Text(tr("只读取系统空闲时长，继续计时直到你确认暂停。", "Uses system idle time only. Timing continues until you confirm."))
                .font(.caption).foregroundStyle(.secondary)
        }
        group(tr("自动暂停", "Auto-pause")) {
            option(tr("息屏或电脑休眠时", "When the display or Mac sleeps"), "moon.zzz", isOn: $model.preferences.pauseOnSleep)
            Divider()
            option(tr("网络断开时", "When disconnected from the network"), "wifi.slash", isOn: $model.preferences.pauseOffline)
        }
        group(tr("倒计时结束时", "When a timer ends")) {
            option(tr("播放提示音", "Play a sound"), "speaker.wave.2", isOn: $model.preferences.sound)
                .onChange(of: model.preferences.sound) { model.reminderPreferencesChanged() }
            Divider()
            option(tr("发送系统通知", "Send a notification"), "bell", isOn: $model.preferences.notifications)
                .onChange(of: model.preferences.notifications) { model.reminderPreferencesChanged() }
            if model.preferences.notifications, let permission {
                if permission == .notDetermined {
                    Text(tr("首次倒计时将请求通知权限。", "Permission will be requested on your first countdown.")).font(.caption)
                } else if permission == .denied || !banners {
                    Text(tr("系统通知或横幅未开启。", "Notifications or banners are disabled in System Settings.")).font(.caption)
                }
            }
        }
        group(tr("版本", "Version")) { UpdateCheck() }
    }

    @ViewBuilder private var appearance: some View {
        group(tr("外观", "Appearance")) {
            option(tr("跟随系统深浅色", "Follow system appearance"), "circle.lefthalf.filled", isOn: $model.preferences.options.systemAppearance)
            Divider()
            row(tr("记录配色", "Session colors"), "paintpalette") {
                HoverSegments(title: tr("记录配色", "Session colors"), selection: $model.preferences.options.palette,
                              items: RecordPalette.allCases.map { ($0, $0.title) }).frame(width: 255)
            }
            Divider()
            option(tr("显示桌面小组件", "Show desktop widget"), "rectangle.on.rectangle", isOn: $model.preferences.options.widget)
            Text(tr("随应用运行，拖动可移动，点击图表按钮查看统计。", "Runs with the app. Drag to move or click the chart for statistics."))
                .font(.caption).foregroundStyle(.secondary)
        }
        group(tr("悬浮窗", "Floating timer")) {
            row(tr("外观", "Theme"), "circle.lefthalf.filled") {
                HoverSegments(title: tr("外观", "Theme"), selection: $model.preferences.theme,
                              items: TimerTheme.allCases.map { ($0, $0.title) }).frame(width: 224).disabled(model.preferences.options.systemAppearance)
            }
            if model.preferences.theme == .glass && !model.preferences.options.systemAppearance {
                Divider()
                row(tr("玻璃深浅", "Glass opacity"), "drop") {
                    Slider(value: $model.preferences.glassOpacity, in: 0.15...0.85).frame(width: 190)
                }
            }
            Divider()
            option(tr("拖到屏幕边缘时吸附", "Snap to screen edges"), "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", isOn: $model.preferences.options.snap)
            Divider()
            option(tr("指针靠近时淡化", "Fade when pointer is near"), "cursorarrow.rays", isOn: $model.preferences.options.fade)
            Divider()
            option(tr("始终置顶", "Always on top"), "pin", isOn: $model.preferences.alwaysOnTop)
            Divider()
            option(tr("菜单栏显示计时", "Show timer in menu bar"), "menubar.rectangle", isOn: $model.preferences.menuBarTimer)
            Divider()
            option(tr("显示今日累计", "Show today’s total"), "eye", isOn: $model.preferences.showTodayTotalOnFloatingWindow)
            if model.preferences.showTodayTotalOnFloatingWindow && model.preferences.goalEnabled {
                Divider()
                option(tr("显示目标进度", "Show goal progress"), "target", isOn: $model.preferences.showFloatingGoalProgress)
            }
        }
        group(tr("快捷时长（分钟）", "Quick timers (minutes)")) {
            HStack {
                ForEach(0..<3, id: \.self) { i in
                    TimeNumber(label: tr("预设", "Preset") + " \(i + 1)", unit: tr("分钟", "minute"),
                               value: $model.preferences.presets[i], range: 1...180)
                        .frame(maxWidth: .infinity)
                    if i < 2 { Divider().frame(height: 20) }
                }
            }.padding(.vertical, 6)
            Button(tr("恢复默认时长", "Restore Default Timers")) { model.preferences.presets = [15, 25, 45] }
        }
    }

    @ViewBuilder private var data: some View {
        group(tr("记录规则", "Study history")) {
            row(tr("学习日从凌晨 04:00 开始，跨日自动保存并停止计时。", "At 04:00 a new study day begins. The timer saves and stops."), "sunrise") { EmptyView() }
            Divider()
            option(tr("日结时清理不足 1 分钟的记录", "Remove sessions under 1 minute at 04:00"), "clock.badge.xmark", isOn: $model.preferences.cleanShortSessions)
            Text(tr("只清理已结束学习日的完整短记录，启动时会补做清理。此操作无法撤销。",
                    "Applies to complete sessions from past study days, including at launch. This cannot be undone."))
                .font(.caption).foregroundStyle(.secondary)
        }
        group(tr("备份与导出", "Backup & export")) {
            option(tr("自动备份至本机", "Back up automatically on this Mac"), "internaldrive", isOn: $model.preferences.automaticBackups)
            Divider()
            HStack {
                if let last = model.lastBackup {
                    Text(tr("最近备份 ", "Last backup ") + last.formatted(.dateTime.month().day().hour().minute().locale(AppLanguage.locale)))
                } else { Text(tr("尚无自动备份", "No automatic backups yet")) }
                Spacer()
                Button(tr("打开备份文件夹", "Show Backups")) {
                    do {
                        try FileManager.default.createDirectory(at: model.backupDirectory, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(model.backupDirectory)
                        folderError = nil
                    } catch { folderError = error.localizedDescription }
                }
            }.font(.caption).foregroundStyle(.secondary)
            if let error = model.backupError ?? folderError {
                Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)
            }
            HStack {
                Button(tr("完整备份…", "Back Up…"), action: backup)
                Button(tr("恢复备份…", "Restore…"), action: restore).disabled(model.isMutating)
                Button(tr("导出 CSV…", "Export CSV…"), action: csv)
            }
        }
    }
}
