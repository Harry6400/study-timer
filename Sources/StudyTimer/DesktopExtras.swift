import AppKit
import SwiftUI
import StudyTimerCore

@MainActor
extension AppModel {
    var usesLight: Bool {
        if preferences.options.systemAppearance {
            return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .aqua
        }
        return preferences.lightInterface
    }
    var floatingPreferences: Preferences {
        var value = preferences
        if value.options.systemAppearance { value.theme = usesLight ? .light : .dark }
        return value
    }
}

// A live desktop-level accessory. The app owns its lifetime and reads the same
// clock as the timer, so no second process or shared database is required.
@MainActor final class DesktopWidget {
    private(set) var panel: NSPanel?
    func update(_ model: AppModel, statistics: @escaping () -> Void) {
        guard model.preferences.options.widget else {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        guard panel == nil, let screen = NSScreen.main else { return }
        let frame = screen.visibleFrame
        let rect = CGRect(x: frame.minX + 26, y: frame.maxY - 190, width: 296, height: 160)
        let widget = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        widget.isReleasedWhenClosed = false
        widget.hidesOnDeactivate = false
        widget.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        widget.isMovableByWindowBackground = true
        widget.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        widget.isOpaque = false
        widget.backgroundColor = .clear
        widget.hasShadow = true
        widget.title = tr("今日学习", "Study today")
        widget.contentView = NSHostingView(rootView: TodayWidget(model: model, statistics: statistics))
        widget.setFrameAutosaveName("StudyTimer.desktop.\(model.isVerification ? "preview" : "main")")
        widget.orderFrontRegardless()
        panel = widget
    }
}

private struct TodayWidget: View {
    @ObservedObject var model: AppModel
    let statistics: () -> Void
    var body: some View {
        let light = model.usesLight
        let accent = light ? StudyStyle.pine : StudyStyle.aqua
        let days = model.studyCalendar.recentSevenDays(endingAt: model.now)
        let previous = model.totals(on: Array(days.dropLast()))
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(tr("今日学习", "Today"), systemImage: "timer").font(.headline)
                Spacer()
                Button(action: statistics) { Image(systemName: "chart.bar.xaxis").frame(width: 28, height: 24) }
                    .help(tr("统计", "Statistics"))
            }
            ReadoutContent(readout: model.controlsReadout) { _, _ in
                let seconds = model.todayTotal
                let totals = previous.map(\.seconds) + [seconds]
                let top = max(3600, totals.max() ?? 0)
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(TimeInput.format(seconds)).font(.system(size: 29, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(model.statusText).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.toggle() } label: {
                        Image(systemName: model.isRunning ? "pause.fill" : "play.fill")
                            .frame(width: 37, height: 37).foregroundStyle(light ? Color.white : StudyStyle.ocean)
                            .background(accent, in: Circle())
                    }.disabled(!model.shortcutEnabled).help(tr("开始、暂停或继续", "Start, pause or resume"))
                }
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(days.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 4).fill(accent.opacity(i == 6 ? 1 : 0.48))
                            .frame(height: max(3, 32 * totals[i] / top))
                            .help(days[i].formatted(.dateTime.month().day()) + " · " + StudyStyle.duration(totals[i]))
                    }
                }.frame(height: 32, alignment: .bottom)
            }
        }.buttonStyle(.plain).padding(17).frame(width: 296, height: 160)
            .background(light ? Color(white: 0.97) : Color(red: 0.08, green: 0.13, blue: 0.16), in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.12)))
            .environment(\.colorScheme, light ? .light : .dark)
            .gesture(WindowDragGesture())
    }
}

struct IdleWatch {
    private var idleStart: Date?
    private var session: UUID?

    mutating func sample(id: UUID?, start: Date?, now: Date, idle: Double, minutes: Int) -> Date? {
        guard let id, let start, minutes > 0, idle.isFinite, idle >= 0 else { self = Self(); return nil }
        if id != session { session = id; idleStart = nil }
        let since = max(start, now.addingTimeInterval(-idle))
        if now.timeIntervalSince(since) >= Double(minutes * 60) {
            if idleStart == nil { idleStart = since }
        } else if let cutoff = idleStart, idle < 5 {
            idleStart = nil
            return cutoff
        }
        return nil
    }
}

struct IdleReview: Identifiable {
    let id: UUID
    let cutoff: Date
    let until: Date
}

struct UpdateCheck: View {
    @State private var status = ""
    @State private var busy = false
    @State private var newer = false
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.3.1"
    private struct Release: Decodable { let tag_name: String }

    static func compare(_ tag: String, installed: String) -> ComparisonResult? {
        let version = String(tag.dropFirst(tag.hasPrefix("v") ? 1 : 0))
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
        return version.compare(installed, options: .numeric)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("StudyTimer \(version)").fontWeight(.medium)
                Spacer()
                if newer { Link(tr("查看发布页", "View release"), destination: URL(string: "https://github.com/Harry6400/study-timer/releases/latest")!) }
                Button(busy ? tr("检查中…", "Checking…") : tr("检查更新", "Check for Updates")) {
                    Task { await check() }
                }.disabled(busy)
            }
            Text(status.isEmpty ? tr("仅在点击时查询 GitHub，不自动下载或安装。", "Queries GitHub on click. No automatic downloads or installation.") : status)
                .foregroundStyle(.secondary).font(.callout).textSelection(.enabled)
        }.padding(.vertical, 4)
    }
    private func check() async {
        busy = true; newer = false
        defer { busy = false }
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/Harry6400/study-timer/releases/latest")!,
                                     cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            request.setValue("StudyTimer/\(version)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let tag = try JSONDecoder().decode(Release.self, from: data).tag_name
            guard let result = Self.compare(tag, installed: version) else { throw URLError(.cannotParseResponse) }
            newer = result == .orderedDescending
            status = newer ? tr("有新版本 \(tag)", "Update available · \(tag)") :
                tr("最新发布版为 \(tag)，无需更新。", "Latest release · \(tag). No update needed.")
        } catch {
            status = tr("检查失败，请稍后重试。", "Update check failed. Try again later.") + " " + error.localizedDescription
        }
    }
}
