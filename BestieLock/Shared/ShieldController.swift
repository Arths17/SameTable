#if canImport(FamilyControls) && canImport(ManagedSettings) && canImport(DeviceActivity)
import Foundation
import FamilyControls
import ManagedSettings
import DeviceActivity

// Shared with the extensions. This is the only code that touches ManagedSettings and DeviceActivity.

nonisolated extension ManagedSettingsStore.Name {
    static let offlimits = Self("offlimits")
}

/// Stuff kept in the App Group: the apps the user allowed (tokens never leave this phone) and the block that's up.
nonisolated enum SharedStore {
    private static var defaults: UserDefaults { UserDefaults(suiteName: SharedConfig.appGroup) ?? .standard }

    static func selection(for scope: SelectionScope) -> FamilyActivitySelection? {
        guard let data = defaults.data(forKey: "selection.\(scope.key)") else { return nil }
        return try? PropertyListDecoder().decode(FamilyActivitySelection.self, from: data)
    }

    static func save(_ selection: FamilyActivitySelection, for scope: SelectionScope) {
        if let data = try? PropertyListEncoder().encode(selection) { defaults.set(data, forKey: "selection.\(scope.key)") }
    }

    static func count(for scope: SelectionScope) -> Int {
        guard let s = selection(for: scope) else { return 0 }
        return s.applicationTokens.count + s.categoryTokens.count + s.webDomainTokens.count
    }

    static var activeBlock: AppliedBlock? {
        get { defaults.data(forKey: "activeBlock").flatMap { try? JSONDecoder().decode(AppliedBlock.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "activeBlock") }
    }

    /// The app mirrors the user's "let friends lock me" switch here so the Notification extension can respect it.
    static var blockingEnabled: Bool {
        get { defaults.object(forKey: "blockingEnabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "blockingEnabled") }
    }

    /// Set by the Notification extension when it put a shield up while the app was closed. The app clears it.
    static var appliedRemotely: Bool {
        get { defaults.bool(forKey: "appliedRemotely") }
        set { defaults.set(newValue, forKey: "appliedRemotely") }
    }

    static var lastAuthorizedApproved: Bool {
        get { defaults.bool(forKey: "lastAuthorizedApproved") }
        set { defaults.set(newValue, forKey: "lastAuthorizedApproved") }
    }
}

nonisolated enum ShieldController {
    static var store: ManagedSettingsStore { ManagedSettingsStore(named: .offlimits) }
    static let center = DeviceActivityCenter()

    static func endActivity(_ id: String) -> DeviceActivityName { DeviceActivityName("block-\(id)") }
    static func resumeActivity(_ id: String) -> DeviceActivityName { DeviceActivityName("resume-\(id)") }

    /// Puts the shield up. Returns false if there is nothing to shield or the block is already over.
    @discardableResult
    static func raise(_ block: AppliedBlock, now: Date = .now) -> Bool {
        guard block.expiresAt > now else { lower(); return false }
        if let until = block.pausedUntil, until > now { return false }      // on a break: no shield yet
        guard let sel = SharedStore.selection(for: block.scope),
              !(sel.applicationTokens.isEmpty && sel.categoryTokens.isEmpty && sel.webDomainTokens.isEmpty) else { return false }
        let s = store
        s.shield.applications = sel.applicationTokens.isEmpty ? nil : sel.applicationTokens
        s.shield.applicationCategories = sel.categoryTokens.isEmpty ? nil : .specific(sel.categoryTokens)
        s.shield.webDomains = sel.webDomainTokens.isEmpty ? nil : sel.webDomainTokens
        SharedStore.activeBlock = block
        return true
    }

    /// Takes everything down and forgets the block.
    static func lower() {
        store.clearAllSettings()
        if let b = SharedStore.activeBlock { center.stopMonitoring([endActivity(b.blockId), resumeActivity(b.blockId)]) }
        SharedStore.activeBlock = nil
    }

    /// Asks iOS to wake the Monitor extension at the lock's end so the shield comes down even if the app is dead.
    /// A lock with no end (indefinite) has nothing to schedule: it stays until the locker unlocks it.
    /// iOS wants a schedule of at least 15 minutes. A shorter lock is scheduled as a 15 minute window and the end is
    /// delivered through the "will end" warning, which iOS fires a set time before the window closes. (Untested on a device.)
    static func scheduleEnd(for block: AppliedBlock, from start: Date = .now) throws {
        let name = endActivity(block.blockId)
        center.stopMonitoring([name])
        guard !block.isIndefinite else { return }
        try center.startMonitoring(name, during: schedule(from: start, to: block.expiresAt), events: [:])
    }

    /// Takes the shield down now and arranges for it to come back at `until` (if the lock is still going then),
    /// even if the app is closed. Breaks can be 5 minutes, which is shorter than iOS's 15 minute minimum, so see `schedule`.
    static func pause(_ block: AppliedBlock, until: Date) throws {
        store.clearAllSettings()
        var paused = block
        paused.pausedUntil = until
        SharedStore.activeBlock = paused
        let name = resumeActivity(block.blockId)
        center.stopMonitoring([name])
        if until < block.expiresAt { try center.startMonitoring(name, during: schedule(from: .now, to: until)) }
    }

    /// Whole minutes only. The start is rounded down, and the end is rounded down, so a shield never comes down late
    /// (a lock can end up to a minute early).
    ///
    /// iOS's DeviceActivity schedules must be at least 15 minutes long. For anything shorter we ask for a window of 15
    /// minutes and set `warningTime` so that `intervalWillEndWarning` fires exactly when the short time is up. The Monitor
    /// extension treats that warning as the real end. If iOS ignores it, the window's real end (up to 15 minutes later)
    /// still brings the shield back, and the app and every extension call `resumeIfPauseOver` / `expireIfNeeded` when they run.
    private static func schedule(from start: Date, to end: Date) -> DeviceActivitySchedule {
        let units: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute]
        let cal = Calendar.current
        let wanted = end.timeIntervalSince(start)
        if wanted >= 15 * 60 {
            return DeviceActivitySchedule(intervalStart: cal.dateComponents(units, from: start),
                                          intervalEnd: cal.dateComponents(units, from: end), repeats: false)
        }
        let windowEnd = start.addingTimeInterval(15 * 60)
        let warning = DateComponents(minute: max(0, Int(((15 * 60) - wanted) / 60)))
        return DeviceActivitySchedule(intervalStart: cal.dateComponents(units, from: start),
                                      intervalEnd: cal.dateComponents(units, from: windowEnd), repeats: false, warningTime: warning)
    }

    /// If a break is over and the lock is still on, put the shield back. Called by anything that runs.
    @discardableResult
    static func resumeIfPauseOver(now: Date = .now) -> Bool {
        guard let b = SharedStore.activeBlock, let until = b.pausedUntil, until <= now, b.expiresAt > now,
              SharedStore.blockingEnabled else { return false }
        var live = b
        live.pausedUntil = nil
        return raise(live, now: now)
    }

    /// Safety net, called whenever any of our code runs: if the block is over, take the shield down.
    @discardableResult
    static func expireIfNeeded(now: Date = .now) -> Bool {
        guard let b = SharedStore.activeBlock, !b.isIndefinite, b.expiresAt <= now else { resumeIfPauseOver(now: now); return false }
        lower()
        return true
    }
}
#endif
