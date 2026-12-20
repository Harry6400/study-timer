import Foundation
import Testing
import StudyTimerCore
import AppKit
import Carbon.HIToolbox
@testable import StudyTimer

@MainActor struct Version031Tests {
    private let study = StudyCalendar(timeZone: TimeZone(identifier: "Asia/Shanghai")!)
    private let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private func cleanup() {
        try? FileManager.default.removeItem(at: dir)
        UserDefaults.standard.removePersistentDomain(forName: "local.harry64.studytimer.verify." + dir.lastPathComponent)
    }
    private func day(_ n: Int) -> Date {
        study.calendar.date(from: DateComponents(year: 2026, month: 12, day: n, hour: 4))!
    }
    private func session(_ n: Int, _ start: Int, _ length: Int) -> StudyInterval {
        let date = day(n).addingTimeInterval(Double(start))
        return StudyInterval(start: date, end: date.addingTimeInterval(Double(length)))
    }

    @Test func draggingNeverCreatesFutureTime() {
        let row = session(6, 3599, 1803)
        let now = row.end.addingTimeInterval(16.5)
        for fine in [true, false] {
            let end = StudyClock.adjusted(row, target: .end, seconds: 77777, fine: fine, latest: now)
            #expect(end.end == now && end.start == row.start)
            let whole = StudyClock.adjusted(row, target: .move, seconds: 77777, fine: fine, latest: now)
            #expect(whole.end == now && whole.duration == row.duration)
            let start = StudyClock.adjusted(row, target: .start, seconds: 77777, fine: fine, latest: now)
            #expect(start.duration == 1 && start.end == row.end)
            let back = StudyClock.adjusted(whole, target: .move, seconds: -60, fine: fine, latest: now)
            #expect(back.end == now.addingTimeInterval(-60) && back.duration == row.duration)
        }
    }

    @Test func cutAndGapUseTheFullOriginalRecord() {
        let row = session(6, 41940, 4020)
        let second = session(6, 52500, 2640)
        let split = RecordTool(first: row, next: nil)
        #expect(split.cut(fraction: 0.5) == row.start.addingTimeInterval(2010))
        #expect(split.cut(fraction: -1) == row.start.addingTimeInterval(1))
        #expect(split.cut(fraction: 1.01) == row.end.addingTimeInterval(-1))
        let merge = RecordTool(first: row, next: second)
        #expect(merge.gap == 6540 && merge.duration == 13200)
        let tiny = RecordTool(first: session(6, 72000, 2), next: nil)
        #expect(tiny.cut(fraction: 0) == tiny.cut(fraction: 1))
    }

    @Test func goalsUseStudyDaysAndSurviveBackup() throws {
        var p = try JSONDecoder().decode(Preferences.self, from: Data(#"{"dailyGoalMinutes":300}"#.utf8))
        #expect(p.options.palette == .cycle)
        p.setGoal(.day, minutes: 420, on: day(9), calendar: study)
        p.setGoal(.day, minutes: 480, on: day(9), calendar: study)
        p.setGoal(.day, minutes: 0, on: day(11), calendar: study)
        p.setGoal(.week, minutes: 1200, on: day(10), calendar: study)
        p.setGoal(.month, minutes: 6000, on: day(10), calendar: study)
        p.options.palette = .daylight
        p.options.shortcut = KeyCombo(code: 0, modifiers: controlKey | optionKey, label: "⌃⌥A")
        p.shortcut = .custom
        let saved = try Backup.decode(Backup(intervals: [], timer: TimerState(), preferences: p).encoded()).preferences
        #expect(saved == p)
        #expect(saved.options.plans.count == 4)
        #expect(saved.goal(.day, on: day(8), calendar: study) == 300)
        #expect(saved.goal(.day, on: day(10), calendar: study) == 480)
        #expect(saved.goal(.day, on: day(11), calendar: study) == 0)
        #expect(saved.goal(.week, on: day(6), calendar: study) == 0)
        #expect(saved.goal(.week, on: day(7), calendar: study) == 1200)
        #expect(saved.goal(.month, on: day(1), calendar: study) == 6000)
        #expect(saved.goal(.month, on: day(0), calendar: study) == 0)
    }

    @Test func historicDenominatorExcludesUnplannedAndFutureDays() {
        var p = Preferences.firstLaunch
        p.setGoal(.day, minutes: 60, on: day(2), calendar: study)
        p.setGoal(.day, minutes: 30, on: day(3), calendar: study)
        let stats = StudySummary((1...4).map { DayTotal(date: day($0), seconds: 1800) }, today: day(3), preferences: p, calendar: study)
        #expect(stats.goalCount == 2 && stats.count == 3 && stats.reached == 1)
        #expect(stats.average == 1800)
    }

    @Test func reviewClipsCrossDayUsesMediansAndBreaksStreaks() {
        var p = Preferences()
        p.dailyGoalMinutes = 30
        let index = StatisticsIndex(records: [session(1, 84600, 4500), session(3, 3600, 2700), session(5, 60, 7200)], calendar: study)
        let s = ReviewMetrics(index: index, from: day(2), through: day(5), preferences: p, live: nil)
        #expect(s.total == 12600 && s.sessions == 3 && s.days == 4 && s.active == 3)
        #expect(s.streak == 2 && s.streakEnd == day(3) && s.met == 3)
        #expect(s.bestDay?.date == day(5) && s.bestSession?.duration == 7200)
        #expect(s.typicalLength == 2700 && s.typicalStart == 60 && s.typicalEnd == 6300)
        let empty = ReviewMetrics(index: index, from: day(6), through: day(7), preferences: p, live: nil)
        #expect(empty.total == 0 && empty.typicalLength == nil && empty.bestDay == nil && empty.streak == 0)
    }

    @Test func sameTimeWeeklyComparisonIncludesLiveAndCutsPriorAtLocalTime() {
        let prior = session(7, 600, 3600)
        let index = StatisticsIndex(records: [prior, session(8,60,1800)], calendar: study)
        let report = WeekReport(index: index, now: day(14).addingTimeInterval(1200), live: session(14,0,1200))
        #expect(report.current == 1200 && report.previous == 600)
        #expect(report.days.first?.date == day(14))
        let overnight = WeekReport(index: index, now: day(15).addingTimeInterval(-1), live: nil)
        #expect(overnight.previous == 3600)
    }

    @Test func semesterAndMidnightFollowFourAM() {
        let jan = study.calendar.date(from: DateComponents(year: 2026, month: 1, day: 11, hour: 4))!
        #expect(study.dayKey(ReviewSpan.termStart(jan, calendar: study.calendar)) == 20250801)
        var p = Preferences.firstLaunch
        p.setGoal(.day, minutes: 50, on: day(9).addingTimeInterval(-1), calendar: study)
        #expect(p.goal(.day, on: day(8), calendar: study) == 50)
        #expect(p.goal(.day, on: day(7), calendar: study) == 0)
        #expect(p.goal(.day, on: day(8).addingTimeInterval(-1), calendar: study) == 0)
        #expect(p.goal(.day, on: day(8).addingTimeInterval(1), calendar: study) == 50)
    }

    @Test func splitMergeUndoRedoSingleAction() async throws {
        defer { cleanup() }
        let m = try AppModel(directoryOverride: dir)
        m.preferences.automaticBackups = false
        let a = StudyInterval(start: .now.addingTimeInterval(-3600), end: .now.addingTimeInterval(-2400))
        let b = StudyInterval(start: a.end.addingTimeInterval(120), end: a.end.addingTimeInterval(620))
        try await m.saveInterval(a); try await m.saveInterval(b)
        try await m.merge(a, with: b)
        #expect(m.records.count == 1 && m.records[0].end == b.end)
        try await m.undoRecord()
        #expect(m.records == [a,b])
        try await m.redoRecord()
        let merged = try #require(m.records.first)
        try await m.split(merged, at: a.end)
        #expect(m.records.count == 2 && m.records[1].start == a.end && m.records[0] == a)
        try await m.undoRecord()
        #expect(m.records == [merged])
        try await m.redoRecord()
        #expect(try m.store.intervals().count == 2)
        await #expect(throws: (any Error).self) { try await m.split(a, at: a.start) }
        #expect(await m.quit())
    }

    @Test func secondChangeFailureRollsBackFirst() throws {
        defer { cleanup() }
        let store = try HistoryStore(directory: dir)
        let a = session(1, 10, 60), b = session(1, 120, 100)
        let now = day(2)
        try store.upsert(a, now: now); try store.upsert(b, now: now)
        var stale = a
        stale.end.addTimeInterval(1)
        #expect(throws: (any Error).self) {
            try store.apply([RecordChange(before:b, after:nil), RecordChange(before:stale, after:nil)], now: now)
        }
        #expect(try store.intervals() == [a,b])
    }

    @Test func reminderOnlyOnReturnAndNeverTransfersToAnotherSession() {
        var watcher = IdleWatch()
        let id = UUID(), start = day(5)
        #expect(watcher.sample(id:id, start:start, now:start.addingTimeInterval(200), idle:800, minutes:5) == nil)
        #expect(watcher.sample(id:id, start:start, now:start.addingTimeInterval(500), idle:400, minutes:5) == nil)
        #expect(watcher.sample(id:id, start:start, now:start.addingTimeInterval(501), idle:0, minutes:5) == start.addingTimeInterval(100))
        #expect(watcher.sample(id:id, start:start, now:start.addingTimeInterval(502), idle:0, minutes:5) == nil)
        _ = watcher.sample(id:id, start:start, now:start.addingTimeInterval(900), idle:350, minutes:5)
        #expect(watcher.sample(id:UUID(), start:start, now:start.addingTimeInterval(901), idle:0, minutes:5) == nil)
    }

    @Test func snapToSecondaryDisplayAndLeaveInteriorAlone() {
        let workspace = CGRect(x:-1024,y:0,width:1024,height:760)
        let near = CGRect(x:-1006,y:10,width:150,height:58)
        #expect(FloatingController.snapOffset(near, in:workspace) == CGPoint(x:-12,y:-4))
        #expect(FloatingController.snapOffset(near.offsetBy(dx:40,dy:40), in:workspace) == .zero)
    }

    @Test func updateVersionsAndShortcutGuardrails() {
        #expect(UpdateCheck.compare("v0.3.10", installed:"0.3.9") == .orderedDescending)
        #expect(UpdateCheck.compare("v0.3.0", installed:"0.3.1") == .orderedAscending)
        #expect(UpdateCheck.compare("v0.3.1-beta", installed:"0.3.1") == nil)
        #expect(!KeyCapture.allowed(KeyCombo(code:kVK_ANSI_Q,modifiers:cmdKey,label:"⌘Q")))
        #expect(!KeyCapture.allowed(KeyCombo(code:kVK_ANSI_A,modifiers:0,label:"A")))
        #expect(KeyCapture.allowed(KeyCombo(code:kVK_ANSI_R,modifiers:controlKey | optionKey,label:"⌃⌥R")))
    }
}
