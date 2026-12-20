import AppKit
import SwiftUI
import UniformTypeIdentifiers
import StudyTimerCore

@MainActor final class RecordWindow: NSWindow {
    var undoRecordAction: (() -> Void)?
    var redoRecordAction: (() -> Void)?
    var canUndoRecord: (() -> Bool)?
    var canRedoRecord: (() -> Bool)?
    @objc(undo:) func undoRecord(_ sender: Any?) { undoRecordAction?() }
    @objc(redo:) func redoRecord(_ sender: Any?) { redoRecordAction?() }
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(undoRecord(_:)) { return canUndoRecord?() ?? false }
        if item.action == #selector(redoRecord(_:)) { return canRedoRecord?() ?? false }
        return super.validateMenuItem(item)
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var model: AppModel!
    private var preview = false
    private var floating: FloatingController!
    private var statusItem: NSStatusItem!
    private var pauseItem: NSMenuItem!
    private let pauseShortcut = PauseShortcut()
    private var visibilityItem: NSMenuItem!
    private var mainWindow: NSWindow?
    private var terminationStarted = false
    private var occlusionObservers: [NSObjectProtocol] = []
    private var lastMenuBarTimer: Bool?
    private var lastStatus: String?
    private var lastVisibility: Bool?
    private var lastCombo: KeyCombo?
    private var lastShortcut: ShortcutChoice?
    private var quickPanel: NSPopover?
    private var statusMenu = NSMenu()
    private let desktop = DesktopWidget()
    private var idleWatch = IdleWatch()
    private var idleReview: IdleReview?
    private var observingAppearance: NSKeyValueObservation?
    private var lastLanguage: AppLanguage?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let verification = CommandLine.arguments.contains("--data-directory") || Bundle.main.object(forInfoDictionaryKey: "StudyTimerVerificationDirectory") != nil
        NSApp.setActivationPolicy(verification ? .regular : .accessory)
        AppLanguage.system.activate()
        do { model = try AppModel() }
        catch {
            alert(tr("无法打开学习记录", "Couldn’t open study history"), detail: error.localizedDescription); NSApp.terminate(nil); return
        }
        preview = model.isVerification && Bundle.main.object(forInfoDictionaryKey: "StudyTimerDemo") as? Bool == true
        if preview {
            model.previewDay = model.studyCalendar.calendar.date(byAdding: .day, value: -1, to: model.studyDay)
            model.preferences.statisticsLayout = .timeline
        }
        if model.isVerification {
            if CommandLine.arguments.contains("--verification-light") { model.preferences.lightInterface = true }
            if CommandLine.arguments.contains("--english") { model.preferences.language = .english }
            if CommandLine.arguments.contains("--chinese") { model.preferences.language = .chinese }
            if CommandLine.arguments.contains("--verification-run") { try? model.start(text: "0") }
            if CommandLine.arguments.contains("--verification-month") { model.preferences.statisticsLayout = .trend }
        }
        if CommandLine.arguments.contains("--resume-after-update"), model.engine.state.status == .paused {
            let row = CommandLine.arguments.drop(while: { $0 != "--continue-interval" }).dropFirst().first
            model.resumeAfterUpdate(continuing: row.flatMap(UUID.init(uuidString:)))
        }
        refreshMenus()
        floating = FloatingController(model: model, initiallyVisible: !preview)
        model.showFloatingControls = { [weak self] in self?.showTimer() }
        floating.showStatistics = { [weak self] in self?.showStatistics() }
        floating.showSettings = { [weak self] in self?.showSettings() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        configureStatusMenu()
        observingAppearance = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.model.preferences.options.systemAppearance else { return }
                self.model.objectWillChange.send()
                self.update()
            }
        }
        model.onUpdate = { [weak self] in self?.update() }
        update()
        if CommandLine.arguments.contains("--timer") { showTimer() }
        if preview || CommandLine.arguments.contains("--statistics") { showStatistics() }
        if verification && CommandLine.arguments.contains("--settings") { showSettings() }
        if verification && CommandLine.arguments.contains("--controls") { floating.toggleControls() }
        else if !verification { floating.showFirstUseHint() }
    }
    private func refreshMenus() {
        if lastCombo != model.preferences.options.shortcut || lastShortcut != model.preferences.shortcut {
            lastCombo = model.preferences.options.shortcut
            lastShortcut = model.preferences.shortcut
            if !model.isVerification { pauseShortcut.register(model.preferences.shortcut, combo: lastCombo) { [weak self] in self?.toggle() } }
            model.shortcutUnavailable = !model.isVerification && model.preferences.shortcut != .disabled && !pauseShortcut.isRegistered
        }
        lastLanguage = model.preferences.language
        configureMainMenu()
        lastMenuBarTimer = nil; lastStatus = nil; lastVisibility = nil
        if statusItem != nil { configureStatusMenu() }
    }
    private func configureStatusMenu() {
        let menu = NSMenu()
        pauseItem = item(pauseMenuTitle(tr("继续计时", "Resume")), action: #selector(toggle), menu: menu)
        visibilityItem = item(tr("隐藏悬浮窗", "Hide Floating Timer"), action: #selector(toggleVisibility), menu: menu)
        menu.addItem(.separator())
        _ = item(tr("悬浮计时器…", "Floating Timer…"), action: #selector(showTimer), menu: menu, shortcut: "0")
        _ = item(tr("学习统计…", "Statistics…"), action: #selector(showStatistics), menu: menu, shortcut: "1")
        _ = item(tr("设置…", "Settings…"), action: #selector(showSettings), menu: menu, shortcut: ",")
        menu.addItem(.separator())
        _ = item(tr("退出学习计时器", "Quit StudyTimer"), action: #selector(quit), menu: menu, shortcut: "q")
        statusMenu = menu
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func statusClicked() {
        guard let button = statusItem.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            quickPanel?.close()
            statusMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
            return
        }
        if let panel = quickPanel, panel.isShown { panel.close(); return }
        guard model.modalDepth == 0 else { return }
        let pop = NSPopover()
        pop.behavior = .transient
        let controls = ControlsView(model: model,
            statistics: { [weak self] in self?.quickPanel?.close(); self?.showStatistics() },
            settings: { [weak self] in self?.quickPanel?.close(); self?.showSettings() },
            close: { [weak self] in self?.quickPanel?.close() })
        pop.contentViewController = NSHostingController(rootView: controls)
        pop.appearance = NSAppearance(named: model.floatingPreferences.theme == .light ? .aqua : .darkAqua)
        quickPanel = pop
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func checkIdle() {
        let minutes = model.preferences.options.idleMinutes
        guard minutes > 0 else { idleWatch = IdleWatch(); idleReview = nil; return }
        guard let id = model.activeID else { idleWatch = IdleWatch(); return }
        guard let input = CGEventType(rawValue: UInt32.max) else { return }
        let seconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: input)
        if let cutoff = idleWatch.sample(id: id, start: model.engine.state.activeStart, now: model.now, idle: seconds, minutes: minutes) {
            idleReview = IdleReview(id: id, cutoff: cutoff, until: model.now)
        }
        guard let review = idleReview, model.shortcutEnabled, mainWindow?.attachedSheet == nil else { return }
        idleReview = nil
        guard review.id == id else { return }
        DispatchQueue.main.async { [weak self] in self?.askAboutIdle(review) }
    }

    private func askAboutIdle(_ review: IdleReview) {
        guard model.activeID == review.id, model.shortcutEnabled else { return }
        let alert = NSAlert()
        let duration = TimeInput.formatMinutes(review.until.timeIntervalSince(review.cutoff))
        alert.messageText = tr("刚才的 \(duration) 没有操作电脑，还在学习吗？", "No activity for \(duration). Still studying?")
        alert.informativeText = tr("可以继续计时，或先暂停并检查结束时间。只有保存修改才会缩短记录。",
                                   "Keep timing or pause to check the end time. Only saving an edit shortens the session.")
        alert.addButton(withTitle: tr("继续计时", "Keep timing"))
        alert.addButton(withTitle: tr("暂停并检查", "Pause and review"))
        model.modalDepth += 1
        NSApp.activate(ignoringOtherApps: true)
        let choice = alert.runModal()
        model.modalDepth -= 1
        guard choice == .alertSecondButtonReturn else { return }
        if model.activeID == review.id { model.toggle() }
        guard var row = model.index.record(id: review.id) else { return }
        if review.cutoff > row.start && review.cutoff < row.end { row.end = review.cutoff }
        model.preferences.statisticsLayout = .timeline
        showStatistics()
        model.correctionDraft = row
    }
    private func item(_ title: String, action: Selector, menu: NSMenu, shortcut: String = "") -> NSMenuItem {
        let value = NSMenuItem(title: title, action: action, keyEquivalent: shortcut)
        value.target = self; menu.addItem(value); return value
    }
    private func pauseMenuTitle(_ title: String) -> String {
        guard model.preferences.shortcut != .disabled else { return title }
        let hint = model.isVerification ? tr("预览模式", "Preview") : pauseShortcut.isRegistered ? model.preferences.shortcutTitle : tr("快捷键不可用", "Shortcut unavailable")
        return tr("\(title)（\(hint)）", "\(title) (\(hint))")
    }
    private func configureMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(), appMenu = NSMenu(title: tr("学习计时器", "StudyTimer"))
        _ = item(tr("设置…", "Settings…"), action: #selector(showSettings), menu: appMenu, shortcut: ",")
        _ = item(pauseMenuTitle(tr("暂停／继续计时", "Pause or Resume")), action: #selector(toggle), menu: appMenu)
        appMenu.addItem(.separator())
        _ = item(tr("退出学习计时器", "Quit StudyTimer"), action: #selector(quit), menu: appMenu, shortcut: "q")
        appItem.submenu = appMenu; main.addItem(appItem)
        let editItem = NSMenuItem(), editMenu = NSMenu(title: tr("编辑", "Edit"))
        for (title, selector, key) in [(tr("撤销", "Undo"), "undo:", "z"), (tr("剪切", "Cut"), "cut:", "x"), (tr("拷贝", "Copy"), "copy:", "c"), (tr("粘贴", "Paste"), "paste:", "v"), (tr("全选", "Select All"), "selectAll:", "a")] {
            editMenu.addItem(NSMenuItem(title: title, action: Selector(selector), keyEquivalent: key))
        }
        let redo = NSMenuItem(title: tr("重做", "Redo"), action: #selector(redo(_:)), keyEquivalent: "Z")
        redo.keyEquivalent = "z"; redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.insertItem(redo, at: 1)
        editItem.submenu = editMenu; main.addItem(editItem)
        let windowItem = NSMenuItem(), windowMenu = NSMenu(title: tr("窗口", "Window"))
        _ = item(tr("悬浮计时器…", "Floating Timer…"), action: #selector(showTimer), menu: windowMenu, shortcut: "0")
        _ = item(tr("学习统计…", "Statistics…"), action: #selector(showStatistics), menu: windowMenu, shortcut: "1")
        windowItem.submenu = windowMenu; main.addItem(windowItem)
        NSApp.mainMenu = main
    }
    private func update() {
        guard model != nil, statusItem != nil else { return }
        if lastCombo != model.preferences.options.shortcut || lastShortcut != model.preferences.shortcut || lastLanguage != model.preferences.language { refreshMenus() }
        if let mainWindow { applyAppearance(to: mainWindow) }
        floating.update()
        desktop.update(model) { [weak self] in self?.showStatistics() }
        checkIdle()
        if lastMenuBarTimer != model.preferences.menuBarTimer {
            statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            statusItem.button?.image = model.preferences.menuBarTimer ? nil : NSImage(systemSymbolName: "timer", accessibilityDescription: tr("学习计时器", "StudyTimer"))
            lastMenuBarTimer = model.preferences.menuBarTimer
        }
        let readout = model.preferences.menuBarTimer ? model.engine.display : ""
        let title = preview ? tr("预览", "Preview") + (readout.isEmpty ? "" : " " + readout) : readout
        if statusItem.button?.title != title { statusItem.button?.title = title }
        if lastStatus != model.statusText {
            statusItem.button?.toolTip = tr("学习计时器 · \(model.statusText) · 右键打开菜单", "StudyTimer · \(model.statusText) · Right-click for menu")
            let startsStopwatch = model.isReady || (model.engine.state.isBreak && model.engine.state.status == .completed)
            let pauseTitle = startsStopwatch ? tr("开始正计时", "Start Stopwatch") : model.isRunning ? tr("暂停计时", "Pause") : model.engine.state.status == .completed ? tr("重新开始", "Repeat") : tr("继续计时", "Resume")
            pauseItem.title = pauseMenuTitle(pauseTitle)
            lastStatus = model.statusText
        }
        if lastVisibility != floating.panel.isVisible {
            visibilityItem.title = floating.panel.isVisible ? tr("隐藏悬浮窗", "Hide Floating Timer") : tr("显示悬浮窗", "Show Floating Timer")
            lastVisibility = floating.panel.isVisible
        }
    }
    @objc private func toggle() { if !terminationStarted && model.shortcutEnabled { model.toggle() } }
    @objc func undo(_ sender: Any?) { recordHistory(undo: true) }
    @objc func redo(_ sender: Any?) { recordHistory(undo: false) }
    private func recordHistory(undo: Bool) {
        guard model.shortcutEnabled, model.page == .statistics && NSApp.keyWindow === mainWindow else { return }
        Task {
            do { if undo { try await model.undoRecord() } else { try await model.redoRecord() } }
            catch { alert(tr("无法修改记录", "Couldn’t update session"), detail: error.localizedDescription) }
        }
    }
    @objc func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggle) { return model?.shortcutEnabled == true }
        if item.action == #selector(undo(_:)) { return model.canUndo && model.shortcutEnabled && model.page == .statistics && NSApp.keyWindow === mainWindow }
        if item.action == #selector(redo(_:)) { return model.canRedo && model.shortcutEnabled && model.page == .statistics && NSApp.keyWindow === mainWindow }
        return true
    }
    @objc private func toggleVisibility() { floating.toggleVisibility(); update() }
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminationStarted else { return .terminateCancel }
        guard model != nil else { return .terminateNow }
        guard !model.isMutating else { return .terminateCancel }
        terminationStarted = true
        Task {
            let saved = await model.quit()
            if !saved { terminationStarted = false }
            NSApp.reply(toApplicationShouldTerminate: saved)
        }
        return .terminateLater
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { pauseShortcut.unregister() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if preview { showStatistics(); return true }
        if !floating.panel.isVisible { floating.panel.orderFrontRegardless(); update() }
        showTimer(); return true
    }
    private func makeMainWindow(controller: NSViewController) -> NSWindow {
        let size = NSSize(width: 990, height: 704)
        let window = RecordWindow(contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.undoRecordAction = { [weak self] in self?.recordHistory(undo: true) }
        window.redoRecordAction = { [weak self] in self?.recordHistory(undo: false) }
        window.canUndoRecord = { [weak self] in self?.model.page == .statistics && self?.model.canUndo == true && self?.model.shortcutEnabled == true }
        window.canRedoRecord = { [weak self] in self?.model.page == .statistics && self?.model.canRedo == true && self?.model.shortcutEnabled == true }
        window.title = model.isVerification ? "StudyTimer  ·  Preview" : "StudyTimer"
        window.contentViewController = controller
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 780, height: 620)
        window.setContentSize(size)
        window.center()
        window.setFrameAutosaveName("StudyTimer.Workspace.v1.\(model.isVerification ? "verification" : "main")")
        applyAppearance(to: window)
        return window
    }
    private func applyAppearance(to window: NSWindow) {
        let name: NSAppearance.Name = model.usesLight ? .aqua : .darkAqua
        if window.appearance?.name != name { window.appearance = NSAppearance(named: name) }
    }
    @objc private func showTimer() {
        guard model.modalDepth == 0, mainWindow?.attachedSheet == nil else { return }
        mainWindow?.orderOut(nil)
        model.mainWindowVisible = false
        floating.showControls()
    }
    @objc private func showSettings() { showMain(.settings) }
    @objc private func showStatistics() { showMain(.statistics) }

    private func showMain(_ page: MainPage) {
        guard model.modalDepth == 0, mainWindow?.attachedSheet == nil else { return }
        model.page = page
        if page == .statistics { model.openedStatistics() }
        if mainWindow == nil {
            let controller = NSHostingController(rootView: MainWindowView(model: model,
                backup: { [weak self] in self?.exportBackup() }, csv: { [weak self] in self?.exportCSV() },
                restore: { [weak self] in self?.restoreBackup() }))
            controller.sizingOptions = []
            mainWindow = makeMainWindow(controller: controller)
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                         NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification] {
                let observer = NotificationCenter.default.addObserver(forName: name, object: mainWindow, queue: .main) { [weak self] notification in
                    let isClosing = notification.name == NSWindow.willCloseNotification
                    let isRestoring = notification.name == NSWindow.didDeminiaturizeNotification
                    MainActor.assumeIsolated {
                        guard let self, let window = self.mainWindow else { return }
                        if isRestoring { self.model.openedStatistics() }
                        self.model.mainWindowVisible = !isClosing && window.isVisible && window.occlusionState.contains(.visible) && !window.isMiniaturized
                    }
                }
                occlusionObservers.append(observer)
            }
        }
        if mainWindow?.isMiniaturized == true { mainWindow?.deminiaturize(nil) }
        NSApp.activate(ignoringOtherApps: true); mainWindow?.makeKeyAndOrderFront(nil)
        model.mainWindowVisible = true
        if model.isVerification && CommandLine.arguments.contains("--verification-minimum") {
            mainWindow?.setContentSize(NSSize(width: 780, height: 620))
        }
    }
    private func savePanel(name: String, type: UTType) -> URL? {
        model.modalDepth += 1; defer { model.modalDepth = max(0, model.modalDepth - 1) }
        let panel = NSSavePanel(); panel.nameFieldStringValue = name; panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true; NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
    private func exportBackup() {
        guard let url = savePanel(name: tr("学习计时器备份.json", "StudyTimer Backup.json"), type: .json) else { return }
        Task { do { try await model.exportBackup(to: url) } catch { alert(tr("备份失败", "Backup failed"), detail: error.localizedDescription) } }
    }
    private func exportCSV() {
        guard let url = savePanel(name: tr("学习时间.csv", "Study Sessions.csv"), type: .commaSeparatedText) else { return }
        do { try model.exportCSV(to: url) } catch { alert(tr("导出失败", "Export failed"), detail: error.localizedDescription) }
    }
    private func restoreBackup() {
        model.modalDepth += 1; defer { model.modalDepth = max(0, model.modalDepth - 1) }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try Backup.decode(Data(contentsOf: url))
            let confirm = NSAlert(); confirm.messageText = tr("用备份替换目前的学习记录和设置？", "Replace the current study history and settings?")
            confirm.informativeText = tr("当前数据会先完整备份到“自动备份／操作前”文件夹。恢复后计时保持暂停。", "A snapshot will be saved in the local backup folder before restoring. The timer will stay paused.")
            confirm.addButton(withTitle: tr("取消", "Cancel")); confirm.addButton(withTitle: tr("恢复备份", "Restore Backup"))
            guard confirm.runModal() == .alertSecondButtonReturn else { return }
            Task {
                do { try await model.restore(from: url); floating.restoreFrameFromPreferences() }
                catch { alert(tr("恢复失败", "Restore failed"), detail: error.localizedDescription) }
            }
        } catch { alert(tr("恢复失败", "Restore failed"), detail: error.localizedDescription) }
    }
    private func alert(_ title: String, detail: String) {
        if model != nil { model.modalDepth += 1 }
        defer { if model != nil { model.modalDepth = max(0, model.modalDepth - 1) } }
        let value = NSAlert(); value.messageText = title; value.informativeText = detail; value.addButton(withTitle: tr("好", "OK"))
        NSApp.activate(ignoringOtherApps: true); value.runModal()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
