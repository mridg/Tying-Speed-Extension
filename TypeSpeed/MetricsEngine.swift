import Foundation
import Combine
import AppKit

/// Owns the keystroke monitor, turns raw key events into per-minute samples,
/// maintains the live WPM reading, and keeps the persisted aggregates current.
///
/// Each wall-clock minute is "folded" into the day / lifetime aggregates exactly
/// once, gated by `record.lastFoldedMinute`, so restarts and timer races cannot
/// double-count.
@MainActor
final class MetricsEngine: ObservableObject {

    @Published private(set) var liveWPM: Double = 0
    @Published private(set) var lastHour: [MinuteSample] = []
    @Published private(set) var today: DailyStat
    @Published private(set) var record: AllTimeRecord
    @Published private(set) var days: [DailyStat] = []
    @Published private(set) var permission: PermissionState = .checking

    /// Whether keystrokes are actually being counted right now.
    var monitoring: Bool { permission == .healthy }

    enum PermissionState: Equatable {
        case checking          // just launched, still probing
        case needsGrant        // not granted — show the blocking card
        case grantedWaiting    // OS says granted, tap is up, no keystroke seen yet
        case healthy           // events are flowing
        case stalled           // OS says granted but nothing arrives — suggest relaunch

        var isBlocking: Bool { self == .needsGrant }
    }

    /// A minute only counts toward records if it had at least this many active
    /// seconds — stops a 3-second burst from extrapolating to a nonsense number.
    private let recordMinActiveSeconds = 30
    /// Trailing window used for the "live" reading in the menu bar.
    private let liveWindow: TimeInterval = 60

    private let monitor = KeystrokeMonitor()
    private let store = Store()

    private var current: MinuteSample
    private var currentActiveSecondBuckets: Set<Int> = []
    private var recentCharacterStamps: [Date] = []

    private var liveTimer: Timer?
    private var minuteTimer: Timer?
    private var healthTimer: Timer?
    private var loaded = false

    private var grantedSince: Date?
    private var unhealthyTicks = 0

    init() {
        let now = Date()
        current = MinuteSample(minute: MetricsEngine.minuteStart(now))
        today = DailyStat(day: DayKey.string(for: now))
        record = AllTimeRecord()

        monitor.onEvent = { [weak self] kind, date in
            Task { @MainActor in self?.ingest(kind, at: date) }
        }
    }

    var dataFileURL: URL { store.fileURL }

    // MARK: Startup

    func start() {
        store.load { [weak self] data in
            guard let self else { return }
            self.apply(loaded: data)
            self.loaded = true
            self.beginMonitoring()
            self.startTimers()
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.finalizeCurrentMinute() }
        }
    }

    private func apply(loaded data: PersistedData) {
        var data = data
        if data.record.firstSeen == nil { data.record.firstSeen = Date() }
        record = data.record
        days = data.days.sorted { $0.day < $1.day }

        let todayKey = DayKey.string(for: Date())
        today = days.first { $0.day == todayKey } ?? DailyStat(day: todayKey)

        let hourAgo = Date().addingTimeInterval(-3600).timeIntervalSince1970
        lastHour = data.samples
            .filter { Double($0.minute) >= hourAgo }
            .sorted { $0.minute < $1.minute }
    }

    // MARK: Permission handling

    /// Always attempt the tap. If Input Monitoring isn't granted the tap simply
    /// won't produce events; `evaluateHealth()` keeps retrying and updates the
    /// UI once a grant lands.
    private func beginMonitoring() {
        monitor.requestAccess()               // surfaces the Input Monitoring prompt
        monitor.requestAccessibilityIfNeeded() // some macOS builds also gate on this
        monitor.start()
        // Let the tap thread settle before the first health check.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            MainActor.assumeIsolated { self?.evaluateHealth(forceRetry: false) }
        }
    }

    /// Called on a timer and by the UI "Re-check" button.
    func evaluateHealth(forceRetry: Bool = true) {
        if monitor.hasSeenEvent {
            permission = .healthy
            grantedSince = nil
            unhealthyTicks = 0
            return
        }

        let hid = monitor.accessStatus()
        switch hid {
        case .granted:
            if grantedSince == nil { grantedSince = Date() }
            if !monitor.tapCreated {
                monitor.restart()
            }
            let waited = grantedSince.map { Date().timeIntervalSince($0) } ?? 0
            permission = waited > 25 ? .stalled : .grantedWaiting

        case .unknown:
            grantedSince = nil
            monitor.requestAccess()
            permission = .needsGrant

        case .denied:
            grantedSince = nil
            permission = .needsGrant
        }

        // Rebuild the tap when it isn't up, on explicit user request, or
        // periodically while "stalled" in case a grant landed that
        // IOHIDCheckAccess is reporting stale.
        unhealthyTicks += 1
        let periodicRetry = permission == .stalled && unhealthyTicks % 5 == 0
        if forceRetry || !monitor.tapCreated || periodicRetry {
            monitor.restart()
        }
    }

    func openInputMonitoringSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
        NSWorkspace.shared.open(url)
    }

    /// Quit and relaunch — the reliable fix when macOS has granted the permission
    /// but won't hand this process a working tap until it restarts (common with
    /// ad-hoc-signed dev builds).
    func relaunchApp() {
        finalizeCurrentMinute()
        let url = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    // MARK: Timers

    private func startTimers() {
        liveTimer?.invalidate()
        liveTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.recomputeLive() }
        }

        scheduleNextMinuteFlush()

        healthTimer?.invalidate()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluateHealth(forceRetry: false) }
        }
    }

    private func scheduleNextMinuteFlush() {
        minuteTimer?.invalidate()
        let now = Date().timeIntervalSince1970
        let secondsIntoMinute = now.truncatingRemainder(dividingBy: 60)
        let delay = (60 - secondsIntoMinute) + 0.5
        minuteTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onMinuteBoundary()
                self?.scheduleNextMinuteFlush()
            }
        }
    }

    private func onMinuteBoundary() {
        let now = MetricsEngine.minuteStart(Date())
        if current.minute < now {
            finalizeCurrentMinute()
            current = MinuteSample(minute: now)
            currentActiveSecondBuckets.removeAll(keepingCapacity: true)
        }
        trimHour()
        rolloverDayIfNeeded()
        persist()
    }

    // MARK: Ingest

    private func ingest(_ kind: KeyKind, at date: Date) {
        guard loaded else { return }
        let minuteStart = MetricsEngine.minuteStart(date)
        if minuteStart != current.minute {
            finalizeCurrentMinute()
            current = MinuteSample(minute: minuteStart)
            currentActiveSecondBuckets.removeAll(keepingCapacity: true)
        }

        switch kind {
        case .character:
            current.characters += 1
            recentCharacterStamps.append(date)
        case .wordBreak:
            current.wordBreaks += 1
        case .delete:
            current.deletes += 1
        }

        currentActiveSecondBuckets.insert(Int(date.timeIntervalSince1970))
        current.activeSeconds = currentActiveSecondBuckets.count

        upsertHour(current)
    }

    // MARK: Live reading

    private func recomputeLive() {
        let cutoff = Date().addingTimeInterval(-liveWindow)
        recentCharacterStamps.removeAll { $0 < cutoff }
        liveWPM = Double(recentCharacterStamps.count) / 5.0
    }

    // MARK: Minute rollup

    private func finalizeCurrentMinute() {
        guard loaded else { return }
        let sample = current
        let hasActivity = sample.characters > 0 || sample.wordBreaks > 0 || sample.deletes > 0
        guard hasActivity else { return }

        upsertHour(sample)

        if sample.minute > record.lastFoldedMinute {
            fold(sample)
            record.lastFoldedMinute = sample.minute
        }
        persist()
    }

    private func fold(_ s: MinuteSample) {
        let dayKey = DayKey.string(for: s.date)
        var day = days.first { $0.day == dayKey } ?? DailyStat(day: dayKey)
        day.characters += s.characters
        day.wordBreaks += s.wordBreaks
        day.deletes += s.deletes
        day.activeSeconds += s.activeSeconds
        if s.activeSeconds >= recordMinActiveSeconds {
            day.peakWPM = max(day.peakWPM, s.wpm)
        }
        upsertDay(day)
        if dayKey == DayKey.string(for: Date()) { today = day }

        record.lifetimeCharacters += s.characters
        record.lifetimeWordBreaks += s.wordBreaks
        record.lifetimeDeletes += s.deletes
        record.lifetimeActiveSeconds += s.activeSeconds

        if s.activeSeconds >= recordMinActiveSeconds, s.wpm > record.bestMinuteWPM {
            record.bestMinuteWPM = s.wpm
            record.bestMinuteDate = s.date
        }
        if day.averageWPM > record.bestDayAverageWPM {
            record.bestDayAverageWPM = day.averageWPM
            record.bestDayAverageDay = day.day
        }
    }

    private func rolloverDayIfNeeded() {
        let todayKey = DayKey.string(for: Date())
        if today.day != todayKey {
            today = days.first { $0.day == todayKey } ?? DailyStat(day: todayKey)
        }
    }

    // MARK: Buffers

    private func upsertHour(_ sample: MinuteSample) {
        if let idx = lastHour.firstIndex(where: { $0.minute == sample.minute }) {
            lastHour[idx] = sample
        } else {
            lastHour.append(sample)
            lastHour.sort { $0.minute < $1.minute }
        }
        trimHour()
    }

    private func trimHour() {
        let hourAgo = Date().addingTimeInterval(-3600).timeIntervalSince1970
        lastHour.removeAll { Double($0.minute) < hourAgo }
    }

    private func upsertDay(_ day: DailyStat) {
        if let idx = days.firstIndex(where: { $0.day == day.day }) {
            days[idx] = day
        } else {
            days.append(day)
            days.sort { $0.day < $1.day }
        }
    }

    private func persist() {
        var data = PersistedData()
        data.samples = lastHour
        data.days = days
        data.record = record
        store.save(data)
    }

    // MARK: Helpers

    static func minuteStart(_ date: Date) -> Int {
        let secs = Int(date.timeIntervalSince1970)
        return secs - (secs % 60)
    }

    /// Average WPM across the samples currently in the last-hour buffer.
    var lastHourAverageWPM: Double {
        let active = lastHour.filter { $0.characters > 0 }
        guard !active.isEmpty else { return 0 }
        return active.reduce(0) { $0 + $1.wpm } / Double(active.count)
    }

    var lastHourPeakWPM: Double {
        lastHour.map(\.wpm).max() ?? 0
    }
}
