import Foundation
import Combine
import Testing
import StudyTimerCore
@testable import StudyTimer

private final class SessionClock: TimeSource {
    var date = ISO8601DateFormatter().date(from: "2026-12-15T13:00:00+08:00")!
    var continuousSeconds: Double = 0
    func advance(_ seconds: Double) { date.addTimeInterval(seconds); continuousSeconds += seconds }
}

@MainActor struct Version030Tests {
    private let calendar = StudyCalendar(timeZone: TimeZone(identifier: "Asia/Shanghai")!)
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private func clean() {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults.standard.removePersistentDomain(forName: "local.harry64.studytimer.verify." + dir.lastPathComponent)
    }

    @Test func timerResizeGripsDoNotActivateEitherButton() {
        for (width, height) in [(100.0, 38.0), (150.0, 58.0), (800.0, 400.0)] {
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            func target(_ x: Double, _ y: Double) -> TimerHit {
                TimerHit.target(at: CGPoint(x: x, y: y), in: bounds)
            }
            #expect(target(-1, 12) == .outside)
            #expect(target(width, 12) == .outside)
            #expect(target(5, 12) == .resizeWidth)
            #expect(target(width - 6, 12) == .resizeWidth)
            #expect(target(width - 7, height - 6) == .resizeHeight)
            #expect(target(7, 5) == .resizeHeight)
            #expect(target(6, 6) == .controls)
            #expect(target(width / 2 - 1, 12) == .controls)
            #expect(target(width / 2, 12) == .timer)
            #expect(target(width - 7, height - 7) == .timer)
        }
    }

    @Test func localeAndLegacyDefaults() throws {
        #expect(AppLanguage.system.resolved(preferred: ["zh-Hans-CN"]) == .chinese)
        #expect(AppLanguage.system.resolved(preferred: ["pl-PL", "zh-Hans"]) == .english)
        #expect(AppLanguage.chinese.resolved(preferred: ["en-US"]) == .chinese)
        let legacy = try JSONDecoder().decode(Preferences.self, from: Data(#"{"dailyGoalMinutes":305,"theme":"dark"}"#.utf8))
        #expect(!legacy.lightInterface)
        #expect(legacy.goalEnabled && legacy.dailyGoalMinutes == 305 && legacy.theme == .dark)
        #expect(legacy.pauseOffline && legacy.pauseOnSleep && legacy.cleanShortSessions)
        #expect(legacy.language == .system && legacy.shortcut == .standard)
        #expect(legacy.presets == [15, 25, 45])
        let fresh = Preferences.firstLaunch
        #expect(!fresh.goalEnabled && !fresh.pauseOffline && !fresh.hasReachedDailyGoal(seconds: 70000))
        let malformed = try JSONDecoder().decode(Preferences.self, from: Data(#"{"presets":[99,-1]}"#.utf8))
        #expect(malformed.presets == [15, 25, 45])
    }

    @Test func backupCarriesNewOptions() throws {
        var options = Preferences.firstLaunch
        options.presets = [3, 23, 180]
        options.shortcut = .timer
        options.language = .english
        options.lightInterface = true
        options.pauseOnSleep = false
        options.cleanShortSessions = false
        let backup = Backup(intervals: [], timer: TimerState(), preferences: options)
        #expect(try Backup.decode(backup.encoded()).preferences == options)
    }

    @Test func savingAnActiveCheckpointDoesNotInvalidateTheWindow() async throws {
        defer { clean() }
        let time = SessionClock()
        let model = try AppModel(directoryOverride: dir, time: time, calendar: calendar)
        model.preferences.automaticBackups = false
        try model.start(text: "25")
        var changes = 0
        let observer = model.objectWillChange.sink { changes += 1 }
        time.advance(15)
        model.checkpoint()
        observer.cancel()
        #expect(changes == 0)
        #expect(try model.store.intervals().first?.duration == 15)
        #expect(model.isRunning && model.engine.display == "24:45")
        #expect(await model.quit())
    }

    @Test func navigationAndWindowAppearancePreserveSession() async throws {
        defer { clean() }
        let time = SessionClock()
        let model = try AppModel(directoryOverride: dir, time: time, calendar: calendar)
        model.preferences.automaticBackups = false
        model.preferences.theme = .glass
        try model.start(text: "25")
        let id = try #require(model.activeID)
        model.mainWindowVisible = true
        for page in [MainPage.statistics, .settings, .statistics, .settings] {
            model.page = page
            #expect(model.statisticsVisible == (page == .statistics))
            model.preferences.lightInterface.toggle()
            time.advance(15)
            model.synchronizeTime()
            #expect(model.activeID == id && model.preferences.theme == .glass)
        }
        #expect(model.engine.display == "24:00" && model.todayTotal == 60)
        #expect(await model.quit())
    }

    @Test func previewSessionsSplitAcrossRings() throws {
        let day = calendar.dayStart(for: SessionClock().date)
        let clock = StudyClock(day: day, calendar: calendar)
        let records = [(490,55), (572,78), (845,48), (940,65), (1110,26)].map { minute, length in
            let start = day.addingTimeInterval(Double((minute - 240) * 60))
            return StudyInterval(start: start, end: start.addingTimeInterval(Double(length * 60)))
        }
        let totals = (0...1).map { ring in
            records.compactMap { clock.clippedOffsets($0, ring: ring) }
                .reduce(0.0) { $0 + $1.upperBound - $1.lowerBound }
        }
        let expected: [TimeInterval] = [201 * 60.0, 71 * 60.0]
        #expect(totals == expected)
        #expect(StudyStyle.duration(0) == "0 分钟")
        #expect(StudyStyle.duration(totals.reduce(0,+)) == "4 小时 32 分")
    }

    @Test func breakNeverBecomesStudyTime() async throws {
        defer { clean() }
        let time = SessionClock()
        let model = try AppModel(directoryOverride: dir, time: time, calendar: calendar)
        model.preferences.automaticBackups = false
        try model.start(text: "2")
        model.startBreak()
        #expect(!model.engine.state.isBreak)
        time.advance(120); model.synchronizeTime()
        #expect(model.engine.state.status == .completed)
        model.startBreak()
        #expect(model.engine.state.isBreak && model.activeID == nil && model.countdownReminderDelay == 300)
        time.advance(74); model.checkpoint()
        #expect(model.todayTotal == 120 && model.records.count == 1 && model.engine.liveInterval == nil)
        #expect(try model.store.intervals().count == 1)
        let saved = model.snapshot()
        #expect(saved.timer.isBreak && saved.intervals.count == 1 && saved.timer.elapsed == 74)
        let restored = TimerEngine(state: try model.store.timerState(), time: time, calendar: calendar)
        #expect(restored.state.isBreak && restored.state.status == .paused && restored.display == "03:46")
        model.toggle(); time.advance(80); model.toggle()
        time.advance(226); model.synchronizeTime()
        #expect(model.engine.state.status == .completed && model.todayTotal == 120)
        model.toggle()
        #expect(!model.engine.state.isBreak && model.engine.state.target == nil)
        time.advance(70); model.toggle()
        #expect(model.todayTotal == 190 && model.records.count == 2)
        #expect(await model.quit())
    }

    @Test func sleepingBreakAndDayBoundary() throws {
        let time = SessionClock()
        time.date = ISO8601DateFormatter().date(from: "2026-12-16T03:58:30+08:00")!
        let engine = TimerEngine(time: time, calendar: calendar)
        engine.startBreak()
        time.advance(70)
        let saved = engine.checkpoint()
        #expect(saved.interval == nil && saved.state.isBreak)
        time.advance(30)
        let recovered = TimerEngine(state: saved.state, time: time, calendar: calendar)
        #expect(recovered.settledOnLoad && recovered.initialUpdate?.interval == nil && !recovered.state.isBreak)
        let update = try #require(engine.tick())
        #expect(update.isDaySettlement && update.interval == nil && !update.state.isBreak)
    }

    @Test func interruptionAndCleanupChoicesAreRespected() async throws {
        defer { clean() }
        let time = SessionClock()
        let model = try AppModel(directoryOverride: dir, time: time, calendar: calendar)
        model.preferences.automaticBackups = false
        #expect(!model.preferences.pauseOffline && !model.preferences.goalEnabled)
        model.preferences.pauseOnSleep = false
        model.preferences.cleanShortSessions = false
        try model.start(text: "0")
        time.advance(20)
        model.networkAvailabilityChanged(true); model.networkAvailabilityChanged(false)
        model.screensDidSleep(); model.willSleep()
        #expect(model.isRunning)
        model.toggle()
        time.advance(86400); model.synchronizeTime()
        #expect(model.records.count == 1 && model.records.first?.duration == 20)
        #expect(try model.store.intervals().count == 1)
        model.preferences.pauseOnSleep = true
        try model.start(text: "0")
        time.advance(70); model.screensDidSleep()
        #expect(!model.isRunning && model.engine.state.pauseReason == .sleep)
        #expect(await model.quit())
    }
}
