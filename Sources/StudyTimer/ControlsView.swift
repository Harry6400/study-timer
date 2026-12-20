import SwiftUI
import StudyTimerCore

struct ControlsView: View {
    @ObservedObject var model: AppModel
    let statistics: () -> Void
    let settings: () -> Void
    let close: () -> Void
    @State private var selection = 0
    @State private var input = ""
    @State private var choosing = false
    @State private var error: String?
    @FocusState private var editing: Bool
    private var state: TimerState { model.engine.state }
    private var ready: Bool { model.isReady || state.pauseReason == .daySettlement }
    private var configuring: Bool { ready || choosing }
    private var finished: Bool { state.status == .completed }
    private var light: Bool { model.floatingPreferences.theme == .light }
    private var accent: Color { light ? Color(red: 0, green: 0.42, blue: 0.37) : Color(red: 0.29, green: 0.89, blue: 0.81) }
    private var paused: Bool { !configuring && state.status == .paused }
    private var indicator: Color { paused ? (light ? .brown : .orange) : accent }
    private var value: String {
        switch selection {
        case 0: "0"
        case 1...3: String(model.preferences.presets[selection - 1])
        default: input
        }
    }
    private var valid: Bool {
        do { _ = try TimeInput.parse(value); return true } catch { return false }
    }

    var body: some View {
        VStack(spacing: 13) {
            ReadoutContent(readout: model.controlsReadout) { _, _ in header }
            if configuring {
                presets
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(preview).font(.callout).monospacedDigit()
                        .foregroundStyle(!valid || crossesBoundary ? Color.orange : accent)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ReadoutContent(readout: model.controlsReadout) { _, _ in progress }
            }
            actions.disabled(!model.shortcutEnabled)
            messages
            Divider()
            HStack(spacing: finished ? 2 : 6) {
                Button(action: statistics) { Label(tr("学习统计", "Statistics"), systemImage: "chart.bar.xaxis") }
                Button(action: settings) { Label(tr("设置", "Settings"), systemImage: "gearshape") }
                Spacer(minLength: 0)
                if finished && !choosing && !state.isBreak {
                    Button(tr("新计时", "New Timer")) { choosing = true }
                }
                Button(action: close) {
                    HStack(spacing: 4) {
                        Text(tr("收起", "Hide"))
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                    }
                }
                    .keyboardShortcut(.cancelAction).help(tr("收起面板", "Close controls"))
            }
            .font(.system(size: finished ? 12 : 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.9)
            .buttonStyle(HoverButtonStyle(radius: 8, inset: finished ? 5 : 8, height: 28))
            .padding(.horizontal, -6)
        }.padding(.horizontal, 20).padding(.vertical, 14).frame(width: 382).fixedSize(horizontal: false, vertical: true)
            .environment(\.locale, AppLanguage.locale)
            .onChange(of: state.status) { _, _ in choosing = false; selection = 0; input = ""; error = nil }
            .onChange(of: model.studyDay) { _, _ in choosing = false; error = nil }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Circle().fill(indicator).frame(width: 7, height: 7)
            Text(choosing ? tr("新计时", "New timer") : model.statusText).fontWeight(.semibold).lineLimit(2)
            Spacer(minLength: 0)
            let visible = model.preferences.showTodayTotalOnFloatingWindow
            let total = TimeInput.format(model.todayTotal)
            Button { model.preferences.showTodayTotalOnFloatingWindow.toggle() } label: {
                HStack(spacing: 6) {
                    Text(tr("今日", "Today"))
                    Text(total).monospacedDigit()
                    Image(systemName: visible ? "eye.fill" : "eye.slash")
                }.padding(.horizontal, 5).frame(minHeight: 32).contentShape(Rectangle())
            }.help(visible ? tr("隐藏今日累计", "Hide today’s total") : tr("显示今日累计", "Show today’s total"))
                .accessibilityLabel(tr("悬浮显示今日累计", "Show today’s total"))
                .accessibilityValue(total + (visible ? tr(" 已开启", " On") : tr(" 已关闭", " Off")))
            Divider().frame(height: 14)
            Button { model.preferences.alwaysOnTop.toggle() } label: {
                Image(systemName: model.preferences.alwaysOnTop ? "pin.fill" : "pin").frame(width: 26, height: 30)
                    .foregroundStyle(model.preferences.alwaysOnTop ? accent : .secondary)
            }.help(model.preferences.alwaysOnTop ? tr("取消置顶", "Unpin timer") : tr("始终置顶", "Keep timer on top")).accessibilityLabel(tr("始终置顶", "Always on top"))
                .accessibilityValue(model.preferences.alwaysOnTop ? tr("已开启", "On") : tr("已关闭", "Off"))
        }.buttonStyle(HoverButtonStyle(radius: 8)).font(.system(size: 13))
    }

    private var presets: some View {
        VStack(spacing: 9) {
            let names = [tr("正计时", "Stopwatch")] + model.preferences.presets.map {
                String($0) + tr(" 分", "m")
            } + [tr("自定义", "Custom")]
            HStack(spacing: 3) {
                ForEach(0..<5, id: \.self) { i in
                    Button {
                        if selection == 4 { editing = i == 4 }
                        selection = i
                        error = nil
                    } label: {
                        Text(names[i]).font(.system(size: 12, weight: selection == i ? .semibold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .frame(minWidth: i == 0 ? 76 : i == 4 ? 55 : 40, maxWidth: .infinity, minHeight: 31)
                            .background(.primary.opacity(selection == i ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 9))
                            .contentShape(Rectangle())
                    }.buttonStyle(HoverButtonStyle(radius: 9)).accessibilityAddTraits(selection == i ? .isSelected : [])
                }
            }.padding(3).background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 12))
            if selection == 4 {
                TextField(tr("分钟数、分:秒或时:分:秒", "Minutes, mm:ss or h:mm:ss"), text: $input)
                    .font(.system(size: 16).monospacedDigit()).textFieldStyle(.roundedBorder).controlSize(.large)
                    .focused($editing)
                    .task {
                        // The field joins the key view loop after the panel grows.
                        await Task.yield()
                        if !Task.isCancelled { editing = true }
                    }
                    .onSubmit { if configuring && valid { perform() } }
            }
        }
    }

    private var crossesBoundary: Bool {
        guard let seconds = try? TimeInput.parse(value) else { return false }
        return seconds >= model.engine.nextStudyDayBoundary.timeIntervalSince(model.now)
    }
    private func ends(in seconds: TimeInterval) -> String {
        let end = model.now.addingTimeInterval(seconds)
        if end >= model.engine.nextStudyDayBoundary {
            return tr("凌晨 04:00 将结算并停止计时", "The timer will stop at 04:00")
        }
        let time = end.formatted(.dateTime.hour().minute().locale(AppLanguage.locale))
        return tr("预计 \(time) 结束", "Ends at \(time)")
    }
    private var preview: String {
        guard valid else { return tr("请输入时长，如 25、25:00 或 1:30:00", "Enter a duration like 25, 25:00 or 1:30:00") }
        guard let seconds = try? TimeInput.parse(value) else { return tr("正计时 · 不限时长", "Stopwatch · No limit") }
        return ends(in: seconds)
    }

    @ViewBuilder private var progress: some View {
        let elapsed = model.engine.elapsed
        if let target = state.target, !finished {
            VStack(spacing: 10) {
                HStack {
                    Text((state.isBreak ? tr("休息 ", "Break ") : tr("已专注 ", "Focused ")) +
                         TimeInput.format(elapsed) + " / " + TimeInput.format(target))
                    Spacer(minLength: 4)
                    if paused {
                        if let pause = model.pauseElapsed {
                            Text(tr("已暂停 ", "Paused for ") + TimeInput.format(pause)).foregroundStyle(indicator)
                        }
                    } else { Text(ends(in: target - elapsed)).foregroundStyle(accent) }
                }.font(.callout).monospacedDigit().lineLimit(1).minimumScaleFactor(0.82)
                GeometryReader { proxy in
                    Capsule().fill(.primary.opacity(0.12)).overlay(alignment: .leading) {
                        Capsule().fill(indicator).frame(width: proxy.size.width * min(1, elapsed / target))
                    }
                }.frame(height: 5)
            }
        } else if finished {
            Text((state.isBreak ? tr("已休息 ", "Break · ") : tr("已记录 ", "Saved ")) + TimeInput.format(elapsed))
                .monospacedDigit().foregroundStyle(accent)
        } else if paused && state.pauseReason == .manual {
            if let end = model.committedThrough {
                Text(tr("已保存至 ", "Saved through ") + end.formatted(.dateTime.hour().minute().second().locale(AppLanguage.locale)))
                    .foregroundStyle(indicator)
            }
        } else {
            Text(tr("本段 ", "Elapsed ") + TimeInput.format(elapsed)).monospacedDigit().foregroundStyle(indicator)
        }
    }

    private var primaryTitle: String {
        if configuring { return model.isRunning ? tr("开始新计时", "Start New Timer") : tr("开始计时", "Start") }
        if model.isRunning { return state.target == nil ? tr("保存并暂停", "Save & Pause") : tr("暂停", "Pause") }
        if finished { return state.isBreak ? tr("开始正计时", "Start Stopwatch") : tr("再来一轮", "Repeat") }
        if state.target == nil && state.pauseReason == .manual { return tr("开始下一段", "Start Next Session") }
        return tr("继续  ", "Resume  ") + model.engine.display
    }

    private func perform() {
        guard model.shortcutEnabled else { return }
        error = nil
        if configuring {
            do { try model.start(text: value); choosing = false; selection = 0; input = "" }
            catch { self.error = error.localizedDescription }
        } else { model.toggle() }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if !ready {
                let canRest = !choosing && finished && !state.isBreak
                Button {
                    if canRest { model.startBreak() }
                    else { choosing.toggle(); selection = 0; input = ""; error = nil }
                } label: {
                    Text(canRest ? tr("休息 5 分钟", "5 min break") : choosing ? tr("返回", "Back") : tr("新计时", "New Timer"))
                        .fontWeight(.medium).frame(width: 112, height: 40)
                        .background(.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
                }
            }
            Button(action: perform) {
                HStack(spacing: 7) {
                    Image(systemName: !configuring && model.isRunning ? "pause.fill" : finished && !configuring && !state.isBreak ? "arrow.clockwise" : "play.fill")
                    Text(primaryTitle).monospacedDigit()
                }.font(.system(size: 14, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 40)
                    .foregroundStyle(light ? .white : Color(red: 0.07, green: 0.18, blue: 0.19))
                    .background(accent, in: RoundedRectangle(cornerRadius: 13)).contentShape(Rectangle())
            }.keyboardShortcut(.defaultAction).disabled(configuring && !valid)
        }.buttonStyle(HoverButtonStyle(radius: 13))
    }

    @ViewBuilder private var messages: some View {
        if let error { Text(error).foregroundStyle(.orange).font(.caption) }
        if !model.pendingIntervals.isEmpty {
            Text(tr("待校对 ", "Needs review · ") + TimeInput.format(model.pendingIntervals.reduce(0) { $0 + $1.duration })).font(.caption)
        }
        if let failure = model.saveFailure {
            Label(tr("保存失败，正在自动重试", "Save failed. Retrying…"), systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange).help(failure).accessibilityHint(failure)
        } else if model.isSaving {
            Text(tr("正在保存…", "Saving…")).font(.caption)
        } else if let message = model.message {
            HStack {
                Text(message).font(.caption)
                Button { model.message = nil } label: { Image(systemName: "xmark") }.buttonStyle(HoverButtonStyle(inset: 6, height: 22)).help(tr("关闭", "Dismiss"))
            }
        }
    }
}
