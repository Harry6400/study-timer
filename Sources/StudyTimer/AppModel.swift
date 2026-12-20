import AppKit
import Combine
import Network
import StudyTimerCore
import Darwin

private final class InstanceLock {
    private let descriptor: Int32
    init(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fd = Darwin.open(directory.appendingPathComponent("instance.lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw StudyError.storage(tr("无法创建应用实例锁", "Couldn’t lock the data folder")) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            Darwin.close(fd)
            throw StudyError.storage(tr("这个数据目录已在另一个学习计时器中使用，请先退出已有实例", "Another StudyTimer instance is using this folder. Quit it first"))
        }
        descriptor = fd
    }
    deinit { flock(descriptor, LOCK_UN); Darwin.close(descriptor) }
}

@MainActor final class LiveReadout: ObservableObject {
    @Published private(set) var now = Date()
    private(set) var interval: StudyInterval?
    func update(now: Date, interval: StudyInterval?) {
        self.interval = interval
        self.now = now
    }
}

@MainActor final class AppModel: ObservableObject {
    let directory: URL
    let store: HistoryStore
    private(set) var engine: TimerEngine
    private(set) var index: StatisticsIndex
    let statisticsReadout = LiveReadout()
    let controlsReadout = LiveReadout()
    var statisticsVisible = false {
        didSet {
            guard statisticsVisible != oldValue else { return }
            if statisticsVisible { statisticsReadout.update(now: now, interval: engine.liveInterval) }
            scheduleStatisticsClock()
        }
    }
    @Published private(set) var records: [StudyInterval] = []
    @Published private(set) var pendingIntervals: [PendingStudyInterval] = []
    @Published private(set) var studyDay = StudyCalendar().dayStart(for: Date())
    @Published private(set) var isMutating = false
    @Published private(set) var settlementPending = false
    @Published private(set) var clockRecoveryPending = false
    var previewDay: Date?
    @Published var correctionDraft: StudyInterval?
    var showFloatingControls: (() -> Void)?
    var mainWindowVisible = false {
        didSet { statisticsVisible = mainWindowVisible && page == .statistics }
    }
    @Published var page: MainPage = .statistics {
        didSet { statisticsVisible = mainWindowVisible && page == .statistics }
    }
    @Published private(set) var statisticsPresentation = 0
    @Published var shortcutUnavailable = false
    @Published var modalDepth = 0
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var lastBackup: Date?
    @Published private(set) var backupError: String?
    @Published private(set) var saveFailure: String?
    @Published private var notice: String?
    var message: String? {
        get { saveFailure ?? notice }
        set { notice = newValue }
    }
    var isSaving: Bool { saveFailure == nil && (!pendingWrites.isEmpty || shortCleanupPending) }
    var committedThrough: Date? {
        guard !isSaving, saveFailure == nil, !timerWriteBlocked else { return nil }
        return engine.state.savedThrough
    }
    @Published var preferences: Preferences {
        didSet {
            if preferences.language != oldValue.language {
                preferences.language.activate()
                scheduleReminder()
            }
            if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: "preferences") }
            if !oldValue.automaticBackups && preferences.automaticBackups { queueDailyBackup() }
            onUpdate?()
        }
    }
    var didLearnControls: Bool {
        get { defaults.bool(forKey: "learnedControls") }
        set { defaults.set(newValue, forKey: "learnedControls") }
    }
    let isVerification = CommandLine.arguments.contains("--data-directory") || Bundle.main.object(forInfoDictionaryKey: "StudyTimerVerificationDirectory") != nil
    var onUpdate: (() -> Void)?
    private let defaults: UserDefaults
    private let instanceLock: InstanceLock
    private let backups: BackupService
    private let notifications: NotificationService?
    private let networkMonitor: NWPathMonitor?
    private var networkAvailable: Bool?
    private let time: any TimeSource
    private let calendarOverride: StudyCalendar?
    var now: Date { time.date }
    var studyCalendar: StudyCalendar { calendarOverride ?? StudyCalendar() }
    private let pauseTimer: TransientPauseTimer
    private var lastManualSave: (end: Date, duration: TimeInterval)?
    private var history = RecordHistory()
    private var ticker: Timer?
    private var boundaryTimer: Timer?
    private var statisticsClock: Timer?
    private var lastCheckpoint = ContinuousClock.now
    private var lastDaily = ContinuousClock.now
    private var pendingWrites: [TimerUpdate] = []
    private var shortCleanupPending = true
    private var dailyRequested = false
    private var dailyTask: Task<Void, Never>?

    init(directoryOverride: URL? = nil, time: any TimeSource = SystemTimeSource(), calendar: StudyCalendar? = nil) throws {
        self.time = time; calendarOverride = calendar
        pauseTimer = TransientPauseTimer(time: time)
        let currentCalendar = calendar ?? StudyCalendar()
        studyDay = currentCalendar.dayStart(for: time.date)
        let fallback = Bundle.main.object(forInfoDictionaryKey: "StudyTimerVerificationDirectory") as? String
        let args = CommandLine.arguments + (fallback.map { ["--data-directory", $0] } ?? [])
        if let directoryOverride {
            directory = directoryOverride
            defaults = UserDefaults(suiteName: "local.harry64.studytimer.verify." + directory.lastPathComponent)!
        } else if let position = args.firstIndex(of: "--data-directory"), args.indices.contains(position + 1) {
            directory = URL(fileURLWithPath: args[position + 1], isDirectory: true)
            defaults = UserDefaults(suiteName: "local.harry64.studytimer.verify." + directory.lastPathComponent)!
        } else {
            directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("StudyTimer", isDirectory: true)
            defaults = .standard
        }
        let saved = defaults.data(forKey: "preferences")
        let isNew = saved == nil && !FileManager.default.fileExists(atPath: directory.appendingPathComponent("history.sqlite3").path)
        let demo = fallback != nil && Bundle.main.object(forInfoDictionaryKey: "StudyTimerDemo") as? Bool == true
        var initial = saved.flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
            ?? (isNew ? .firstLaunch : Preferences())
        if demo && saved == nil {
            initial.language = .chinese
            initial.dailyGoalMinutes = 300
            initial.pauseOffline = false
            initial.showTodayTotalOnFloatingWindow = true
            initial.windowX = 36; initial.windowY = 126
            initial.setGoal(.week, minutes: 2100, on: time.date, calendar: currentCalendar)
            initial.setGoal(.month, minutes: 9300, on: time.date, calendar: currentCalendar)
        }
        preferences = initial
        if isNew || (demo && saved == nil) { defaults.set(try JSONEncoder().encode(initial), forKey: "preferences") }
        if directoryOverride == nil {
            initial.language.activate()
            if !isNew && defaults.object(forKey: "learnedControls") == nil { defaults.set(true, forKey: "learnedControls") }
        }
        instanceLock = try InstanceLock(directory: directory)
        store = try HistoryStore(directory: directory, now: time.date)
        engine = TimerEngine(state: try store.timerState(), time: time, calendar: currentCalendar)
        let loaded = try store.intervals()
        index = StatisticsIndex(records: loaded, calendar: currentCalendar)
        records = loaded
        pendingIntervals = try store.pendingIntervals()
        backups = BackupService(directory: directory)
        notifications = directoryOverride == nil && !isVerification ? NotificationService() : nil
        networkMonitor = directoryOverride == nil && !isVerification ? NWPathMonitor() : nil
        lastBackup = defaults.object(forKey: "lastAutomaticBackup") as? Date
        if let recovered = engine.recoveredAt {
            let formatter = DateFormatter(); formatter.locale = AppLanguage.locale; formatter.dateFormat = tr("M月d日 HH:mm:ss", "MMM d HH:mm:ss")
            message = tr("上次未正常退出，已恢复到 \(formatter.string(from: recovered)) 并暂停。", "Unexpected quit. Recovered to \(formatter.string(from: recovered)) and paused.")
        }
        if let update = engine.initialUpdate {
            settlementPending = engine.settledOnLoad
            if settlementPending { notifications?.cancel() }
            persist(update)
        } else { persist() }
        restorePauseReadout()
        configureTicker(); scheduleBoundary(); publishReadings(); queueDailyBackup()
        let workspaceNotifications = NSWorkspace.shared.notificationCenter
        workspaceNotifications.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspaceNotifications.addObserver(self, selector: #selector(screensDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspaceNotifications.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(calendarChanged), name: NSNotification.Name.NSSystemTimeZoneDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(calendarChanged), name: NSNotification.Name.NSSystemClockDidChange, object: nil)
        networkMonitor?.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            MainActor.assumeIsolated { self?.networkAvailabilityChanged(available) }
        }
        networkMonitor?.start(queue: .main)
    }
    var liveRecords: [StudyInterval] {
        guard let live = engine.liveInterval else { return records }
        return records + [live]
    }
    func entries(on date: Date, live: StudyInterval? = nil) -> [StudyInterval] { index.intervals(on: date, live: live) }
    func total(on date: Date, live: StudyInterval? = nil) -> TimeInterval { index.total(on: date, live: live) }
    func totals(on days: [Date], live: StudyInterval? = nil) -> [DayTotal] { index.totals(on: days, live: live) }
    func liveAffects(_ days: [Date]) -> Bool {
        guard !engine.state.isBreak, let start = engine.state.activeStart else { return false }
        let now = engine.liveInterval?.end ?? self.now
        let calendar = studyCalendar
        return days.contains { $0 <= now && calendar.nextDay($0) > start }
    }
    var todayTotal: TimeInterval { index.total(on: now, live: engine.liveInterval) }
    var pauseElapsed: TimeInterval? { pauseTimer.elapsed }
    var pauseReceipt: TimeInterval? {
        guard let saved = lastManualSave, engine.state.pauseReason == .manual,
              saved.end == committedThrough, let elapsed = pauseElapsed, elapsed < 2.5 else { return nil }
        return saved.duration
    }
    var isReady: Bool {
        let state = engine.state
        return state.status == .paused && state.pauseReason == nil && state.elapsed == 0 && state.target == nil && state.savedThrough == nil
    }
    var isRunning: Bool { engine.state.status == .running }
    var activeID: UUID? { engine.state.isBreak ? nil : engine.state.activeID }
    var timerWriteBlocked: Bool { settlementPending || clockRecoveryPending }
    var shortcutEnabled: Bool { modalDepth == 0 && !isMutating && !timerWriteBlocked }
    var backupDirectory: URL { directory.appendingPathComponent("自动备份", isDirectory: true) }
    var statusText: String {
        if settlementPending { return tr("日结算待保存", "Day end pending") }
        if clockRecoveryPending { return tr("校时记录待保存", "Clock correction pending") }
        if engine.state.isBreak {
            switch engine.state.status {
            case .completed: return tr("休息结束", "Break over")
            case .running: return tr("休息中", "On break")
            case .paused: break
            }
        }
        if let reason = engine.state.pauseReason { return reason.title }
        if isReady { return tr("准备开始", "Ready") }
        return switch engine.state.status { case .running: tr("计时中", "Running"); case .paused: tr("已暂停", "Paused"); case .completed: tr("已完成", "Complete") }
    }
    func start(text: String) throws {
        reconcileDay()
        guard !timerWriteBlocked else { throw StudyError.storage(statusText) }
        let target = try TimeInput.parse(text)
        pauseTimer.clear(); persist(engine.start(target: target))
        scheduleReminder(); transition()
    }
    func startBreak() {
        reconcileDay()
        guard shortcutEnabled, engine.state.status == .completed, !engine.state.isBreak else { return }
        pauseTimer.clear()
        persist(engine.startBreak())
        scheduleReminder(); transition(); queueDailyBackup()
    }
    func toggle() {
        let wasRunning = isRunning
        reconcileDay()
        guard !timerWriteBlocked else { return }
        if wasRunning && !isRunning { return }
        if isRunning {
            pauseRunning(.manual)
            return
        }
        if engine.state.isBreak && engine.state.status == .completed {
            try? start(text: "0")
            return
        }
        pauseTimer.clear(); persist(engine.resume()); scheduleReminder()
        transition(); queueDailyBackup()
    }
    private func pauseRunning(_ reason: PauseReason) {
        let update = engine.pause(reason: reason)
        if engine.state.status == .paused && !update.isDaySettlement { pauseTimer.start() } else { pauseTimer.clear() }
        persist(update)
        if engine.state.status == .completed { notifications?.finished(preferences: preferences) }
        else { notifications?.cancel() }
        transition(); queueDailyBackup()
    }
    private func restorePauseReadout() {
        guard engine.state.status == .paused, let start = engine.state.pausedAt else { return }
        pauseTimer.start(since: start)
    }
    private func pauseForInterruption(_ reason: PauseReason) {
        reconcileDay()
        guard isRunning, !timerWriteBlocked else { return }
        pauseRunning(reason)
    }
    func networkAvailabilityChanged(_ available: Bool) {
        let lostConnection = networkAvailable == true && !available
        networkAvailable = available
        if lostConnection && preferences.pauseOffline { pauseForInterruption(.offline) }
    }
    func resumeAfterUpdate(continuing id: UUID? = nil) {
        reconcileDay()
        guard !engine.settledOnLoad, !timerWriteBlocked, engine.state.pauseReason == nil,
              engine.state.pausedAt == nil, engine.state.status == .paused else { return }
        pauseTimer.clear()
        let update: TimerUpdate
        if let id, let row = records.last, row.id == id, let continued = engine.continueAfterUpdate(row) {
            // Active time is counted via liveInterval, not via the saved checkpoint as well.
            index.replace(id: id, with: nil)
            records = index.records
            update = continued
        } else {
            update = engine.resume(allowNewDay: false)
        }
        persist(update)
        if !update.isDaySettlement { scheduleReminder() }
        reconcileDay(); transition(); queueDailyBackup()
    }
    func reset() {
        reconcileDay()
        guard !timerWriteBlocked else { return }
        pauseTimer.clear(); persist(engine.reset()); notifications?.cancel(); transition(); queueDailyBackup()
    }
    private func transition() {
        objectWillChange.send(); configureTicker(); publishReadings(); onUpdate?()
    }
    private func scheduleReminder() {
        if let remaining = countdownReminderDelay {
            notifications?.schedule(after: remaining, preferences: preferences, isBreak: engine.state.isBreak)
        } else { notifications?.cancel() }
    }
    var countdownReminderDelay: TimeInterval? {
        guard isRunning, let target = engine.state.target else { return nil }
        let remaining = max(0, target - engine.elapsed)
        return remaining > 0 && remaining < engine.nextStudyDayBoundary.timeIntervalSince(now) ? remaining : nil
    }
    func reminderPreferencesChanged() { scheduleReminder() }
    private func configureTicker() {
        ticker?.invalidate(); ticker = nil
        guard isRunning || pauseTimer.isActive || !pendingWrites.isEmpty || shortCleanupPending else { return }
        let value = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.synchronizeTime() }
        }
        value.tolerance = 0.06; RunLoop.main.add(value, forMode: .common); ticker = value
    }
    private func publishReadings() {
        let now = self.now, live = engine.liveInterval
        controlsReadout.update(now: now, interval: live)
        if statisticsVisible && (live != nil || statisticsReadout.interval != nil ||
            floor(now.timeIntervalSinceReferenceDate / 60) != floor(statisticsReadout.now.timeIntervalSinceReferenceDate / 60)) {
            statisticsReadout.update(now: now, interval: live)
        }
    }
    private func scheduleStatisticsClock() {
        statisticsClock?.invalidate(); statisticsClock = nil
        guard statisticsVisible else { return }
        let elapsed = now.timeIntervalSinceReferenceDate
        let delay = (floor(elapsed / 60) + 1) * 60 - elapsed
        let timer = Timer(fire: Date().addingTimeInterval(delay), interval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.statisticsVisible, self.ticker == nil else { return }
                self.statisticsReadout.update(now: self.now, interval: nil)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        statisticsClock = timer
    }
    func synchronizeTime() {
        reconcileDay()
        if isRunning {
            if let finished = engine.tick() {
                pauseTimer.clear(); persist(finished)
                if finished.isDaySettlement { notifications?.cancel() }
                else { notifications?.finished(preferences: preferences) }
                transition(); queueDailyBackup()
            } else if lastCheckpoint.duration(to: .now) >= .seconds(15) { checkpoint() }
            if lastDaily.duration(to: .now) >= .seconds(1800) { queueDailyBackup() }
        }
        publishReadings(); onUpdate?()
    }
    func checkpoint() {
        reconcileDay()
        guard !timerWriteBlocked else { return }
        let wasRunning = isRunning
        let update = engine.checkpoint()
        persist(update)
        if wasRunning && !isRunning {
            pauseTimer.clear()
            if update.isDaySettlement { notifications?.cancel() }
            else { notifications?.finished(preferences: preferences) }
            transition(); queueDailyBackup()
        }
    }
    @discardableResult private func persist(_ update: TimerUpdate? = nil) -> Bool {
        if let update {
            if update.isDaySettlement {
                settlementPending = true; shortCleanupPending = true
                pauseTimer.clear(); notifications?.cancel()
            }
            if update.clockCorrection != nil { clockRecoveryPending = true }
            pendingWrites.append(update)
        }
        do {
            while let next = pendingWrites.first {
                if let indexOfCorrection = pendingWrites.firstIndex(where: { $0.clockCorrection != nil }) {
                    let correction = pendingWrites[indexOfCorrection]
                    let savedThrough = try store.recoverClock(correction, following: Array(pendingWrites.prefix(indexOfCorrection)))
                    let loaded = try store.intervals()
                    let unresolved = try store.pendingIntervals()
                    pendingWrites.removeFirst(indexOfCorrection + 1)
                    engine.finishClockRecovery(savedThrough: savedThrough)
                    index = StatisticsIndex(records: loaded, calendar: studyCalendar)
                    records = loaded
                    pendingIntervals = unresolved
                    history.clear(); canUndo = false; canRedo = false
                    continue
                }
                let cutoff = next.isDaySettlement && preferences.cleanShortSessions ? studyCalendar.dayStart(for: now) : nil
                let removed = try store.save(next, clearingShortIntervalsThrough: cutoff)
                if let interval = next.interval, interval.id != activeID, !removed.contains(interval.id) {
                    index.replace(id: interval.id, with: interval); records = index.records
                    if next.state.pauseReason == .manual {
                        lastManualSave = (interval.end, interval.duration)
                    }
                }
                removeShortIntervalsFromIndex(removed)
                if cutoff != nil { shortCleanupPending = false }
                pendingWrites.removeFirst()
            }
            if !preferences.cleanShortSessions { shortCleanupPending = false }
            if shortCleanupPending {
                let removed = try store.clearShortIntervals(endingBy: studyCalendar.dayStart(for: now))
                removeShortIntervalsFromIndex(removed)
                shortCleanupPending = false
            }
            let wasBlocked = timerWriteBlocked || saveFailure != nil
            lastCheckpoint = .now
            if settlementPending { settlementPending = false }
            if clockRecoveryPending { clockRecoveryPending = false }
            if wasBlocked {
                saveFailure = nil
                configureTicker(); queueDailyBackup()
            }
            return true
        } catch {
            let prefix = clockRecoveryPending ? tr("校时记录尚未保存：", "Clock adjustment pending. ") : settlementPending ? tr("凌晨4点结算尚未保存：", "04:00 update pending. ") :
                shortCleanupPending ? tr("短时段清理尚未保存：", "Cleanup pending. ") : ""
            let detail = prefix + error.localizedDescription
            if saveFailure != detail { saveFailure = detail }
            configureTicker(); return false
        }
    }
    private func scheduleBoundary() {
        boundaryTimer?.invalidate()
        let next = studyCalendar.nextDay(studyCalendar.dayStart(for: now))
        let timer = Timer(timeInterval: max(0.01, next.timeIntervalSince(now)), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.synchronizeTime(); self?.scheduleBoundary() }
        }
        RunLoop.main.add(timer, forMode: .common); boundaryTimer = timer
    }
    private func reconcileDay() {
        let wasRunning = isRunning
        let day = studyCalendar.dayStart(for: now)
        if day > studyDay { shortCleanupPending = true }
        let lastRecordedEnd = clockRecoveryPending ? nil : records.last?.end
        if let correction = engine.checkClock(lastRecordedEnd: lastRecordedEnd) {
            notifications?.cancel()
            if wasRunning && !pauseTimer.isActive { pauseTimer.start() }
            persist(correction); transition(); queueDailyBackup()
        } else if clockRecoveryPending {
            persist()
        } else if let update = engine.settleDayIfNeeded(calendar: studyCalendar) {
            settlementPending = true
            pauseTimer.clear(); notifications?.cancel()
            persist(update); transition(); queueDailyBackup()
        } else if !pendingWrites.isEmpty || shortCleanupPending { persist() }
        if studyDay != day { studyDay = day; queueDailyBackup() }
    }
    @objc private func calendarChanged() {
        reconcileDay()
        index = StatisticsIndex(records: records, calendar: studyCalendar); objectWillChange.send()
        scheduleBoundary(); scheduleStatisticsClock(); publishReadings(); onUpdate?()
    }
    @objc func willSleep() { if preferences.pauseOnSleep { pauseForInterruption(.sleep) } }
    @objc func screensDidSleep() { if preferences.pauseOnSleep { pauseForInterruption(.sleep) } }
    @objc func didWake() { calendarChanged(); synchronizeTime() }
    func openedStatistics() {
        synchronizeTime(); statisticsPresentation &+= 1
    }
    @discardableResult func quit() async -> Bool {
        reconcileDay()
        guard !timerWriteBlocked else { return false }
        notifications?.cancel()
        guard persist(engine.pause()) else { return false }
        ticker?.invalidate(); boundaryTimer?.invalidate(); statisticsClock?.invalidate()
        networkMonitor?.cancel()
        queueDailyBackup(); await dailyTask?.value
        return true
    }

    func saveInterval(_ interval: StudyInterval) async throws {
        try await perform(RecordChange(before: index.record(id: interval.id), after: interval), mode: 0)
    }
    func archive(_ pending: PendingStudyInterval, as interval: StudyInterval) async throws {
        try await perform(RecordChange(before: nil, after: interval, pendingBefore: pending), mode: 0)
    }
    func deleteInterval(id: UUID) async throws {
        guard let old = index.record(id: id) else { return }
        try await perform(RecordChange(before: old, after: nil), mode: 0)
    }
    var shortIntervalIDsToday: Set<UUID> {
        let currentTime = now
        let day = studyCalendar.dayStart(for: currentTime)
        let candidates = index.intervals(on: day).compactMap { part -> UUID? in
            guard part.id != activeID, let original = index.record(id: part.id), original.isShort,
                  original.start >= day, original.end <= currentTime else { return nil }
            return original.id
        }
        return Set(candidates)
    }
    func clearShortIntervals(on day: Date, confirmed: Set<UUID>) throws {
        reconcileDay()
        guard day == studyDay, day == studyCalendar.dayStart(for: now) else { return }
        guard !timerWriteBlocked && pendingWrites.isEmpty else { throw StudyError.storage(tr("计时记录尚未保存，请稍后重试", "Waiting for a session to save. Try again shortly")) }
        guard !isMutating else { throw StudyError.storage(tr("正在处理上一项操作", "Another operation is in progress")) }
        let candidates = shortIntervalIDsToday.intersection(confirmed)
        guard !candidates.isEmpty else { return }
        let removed = try store.clearShortIntervals(endingBy: now, startingAt: day, matching: candidates)
        guard !removed.isEmpty else { return }
        removeShortIntervalsFromIndex(removed)
        publishReadings(); onUpdate?(); queueDailyBackup()
    }
    private func removeShortIntervalsFromIndex(_ removed: [UUID]) {
        guard !removed.isEmpty else { return }
        let ids = Set(removed)
        for id in ids { index.replace(id: id, with: nil) }
        records = index.records
        history.discardChanges(for: ids)
        canUndo = history.undo != nil; canRedo = history.redo != nil
    }
    func undoRecord() async throws { if let change = history.undoBatch { try await perform(change.reversed().map(\.reversed), mode: -1) } }
    func redoRecord() async throws { if let change = history.redoBatch { try await perform(change, mode: 1) } }
    private func perform(_ change: RecordChange, mode: Int) async throws {
        try await perform([change], mode: mode)
    }

    func split(_ entry: StudyInterval, at time: Date) async throws {
        guard time > entry.start, time < entry.end else { throw StudyError.invalidInterval }
        var left = entry
        left.end = time
        let right = StudyInterval(start: time, end: entry.end, source: entry.source)
        try await perform([RecordChange(before: entry, after: left), RecordChange(before: nil, after: right)], mode: 0)
    }

    func merge(_ first: StudyInterval, with second: StudyInterval) async throws {
        guard first.id != second.id, first.end <= second.start else { throw StudyError.invalidInterval }
        var merged = first
        merged.end = second.end
        try await perform([RecordChange(before: second, after: nil), RecordChange(before: first, after: merged)], mode: 0)
    }

    private func validateBatch(_ changes: [RecordChange]) throws {
        var rows = liveRecords
        for change in changes {
            rows.removeAll { $0.id == change.id }
            if let after = change.after {
                try HistoryStore.validate(after, against: rows, now: now)
                rows.append(after)
            }
        }
    }

    private func perform(_ changes: [RecordChange], mode: Int) async throws {
        reconcileDay()
        guard !timerWriteBlocked else { throw StudyError.storage(statusText) }
        guard !isMutating else { throw StudyError.storage(tr("正在处理上一项操作", "Another operation is in progress")) }
        guard changes.contains(where: { $0.before != $0.after }) else { return }
        guard changes.allSatisfy({ $0.id != activeID }) else { throw StudyError.storage(tr("请先暂停，再修改当前时段", "Pause before editing this session")) }
        isMutating = true; defer { isMutating = false }
        try validateBatch(changes)
        guard pendingWrites.isEmpty else { throw StudyError.storage(tr("计时检查点尚未保存，请稍后重试", "Waiting for a checkpoint. Try again shortly")) }
        if preferences.automaticBackups { try await beforeChangeBackup() }
        reconcileDay()
        guard !timerWriteBlocked && pendingWrites.isEmpty else { throw StudyError.storage(tr("计时记录尚未保存，请稍后重试", "Waiting for a session to save. Try again shortly")) }
        try validateBatch(changes)
        try store.apply(changes, now: now)
        for change in changes { index.replace(id: change.id, with: change.after) }
        records = index.records
        if changes.contains(where: { $0.pendingBefore != nil || $0.pendingAfter != nil }) { pendingIntervals = try store.pendingIntervals() }
        if mode == -1 { history.didUndo() } else if mode == 1 { history.didRedo() } else { history.record(changes) }
        canUndo = history.undo != nil; canRedo = history.redo != nil
        publishReadings(); onUpdate?(); queueDailyBackup()
    }
    func snapshot() -> Backup {
        reconcileDay()
        let value = engine.snapshot()
        var saved = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        for update in pendingWrites { if let interval = update.interval { saved[interval.id] = interval } }
        if let live = value.interval { saved[live.id] = live }
        return Backup(intervals: saved.values.sorted { $0.start < $1.start }, timer: value.state, preferences: preferences,
                      createdAt: now, pending: pendingIntervals)
    }
    private func backupSucceeded(_ date: Date) {
        lastBackup = date; backupError = nil; defaults.set(date, forKey: "lastAutomaticBackup")
        if notice?.hasPrefix("自动备份失败：") == true || notice?.hasPrefix("Automatic backup failed. ") == true { notice = nil }
    }
    private func beforeChangeBackup() async throws {
        do {
            let backup = snapshot()
            guard !clockRecoveryPending else { throw StudyError.storage(statusText) }
            backupSucceeded(try await backups.beforeChange(backup))
        }
        catch { backupError = error.localizedDescription; throw StudyError.storage(tr("操作前备份失败，记录未更改。\(error.localizedDescription)", "Snapshot failed. Records are unchanged. \(error.localizedDescription)")) }
    }
    private func queueDailyBackup() {
        guard preferences.automaticBackups else { return }
        dailyRequested = true; lastDaily = .now
        guard dailyTask == nil else { return }
        dailyTask = Task { [weak self] in
            guard let self else { return }
            while self.dailyRequested {
                self.dailyRequested = false
                guard self.preferences.automaticBackups else { break }
                let backup = self.snapshot()
                guard !self.timerWriteBlocked && !self.shortCleanupPending else { break }
                do { self.backupSucceeded(try await self.backups.daily(backup)) }
                catch {
                    let detail = error.localizedDescription
                    if self.backupError != detail { self.message = tr("自动备份失败：", "Automatic backup failed. ") + detail }
                    self.backupError = detail
                }
            }
            self.dailyTask = nil
        }
    }
    func exportBackup(to url: URL) async throws {
        let backup = snapshot()
        guard !clockRecoveryPending else { throw StudyError.storage(statusText) }
        try await backups.export(backup, to: url)
    }
    func exportCSV(to url: URL) throws {
        reconcileDay()
        guard !clockRecoveryPending else { throw StudyError.storage(statusText) }
        try Data(studyCalendar.csv(liveRecords).utf8).write(to: url, options: .atomic)
    }
    func restore(from url: URL) async throws {
        reconcileDay()
        guard !timerWriteBlocked else { throw StudyError.storage(statusText) }
        guard !isMutating else { throw StudyError.storage(tr("正在处理上一项操作", "Another operation is in progress")) }
        let replacement = try Backup.decode(Data(contentsOf: url), now: now)
        isMutating = true; defer { isMutating = false }
        // 完整恢复无论自动备份开关如何，始终先保留原始数据。
        try await beforeChangeBackup()
        reconcileDay()
        guard !timerWriteBlocked else { throw StudyError.storage(statusText) }
        try store.restore(replacement, now: now)
        notifications?.cancel(); pauseTimer.clear(); pendingWrites.removeAll()
        engine = TimerEngine(state: try store.timerState(), time: time, calendar: studyCalendar)
        let loaded = try store.intervals(); index = StatisticsIndex(records: loaded, calendar: studyCalendar); records = loaded
        pendingIntervals = try store.pendingIntervals()
        preferences = replacement.preferences
        if let update = engine.initialUpdate {
            settlementPending = engine.settledOnLoad
            persist(update)
        }
        restorePauseReadout()
        history.clear(); canUndo = false; canRedo = false
        reconcileDay(); transition(); queueDailyBackup()
    }
}
