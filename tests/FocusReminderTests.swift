import Foundation

@MainActor
final class TestReminderDelivery: ReminderDelivery {
    var status = ReminderPermission.allowed
    var requests = 0
    var scheduled: [String: Date] = [:]
    var holdNext = false
    var holdPermission = false
    var permissionWaiter: CheckedContinuation<Bool, Error>?
    var held: (String, Date, CheckedContinuation<Void, Error>)?
    func permission() async -> ReminderPermission { status }
    func requestPermission() async throws -> Bool {
        requests += 1
        if holdPermission { return try await withCheckedThrowingContinuation { permissionWaiter = $0 } }
        return status == .allowed
    }
    func schedule(identifier: String, at date: Date) async throws {
        if holdNext {
            holdNext = false
            try await withCheckedThrowingContinuation { held = (identifier, date, $0) }
        } else { scheduled[identifier] = date }
    }
    func cancel(identifier: String) { scheduled[identifier] = nil }
    func releaseHeld() {
        guard let (id, date, continuation) = held else { return }
        held = nil
        scheduled[id] = date
        continuation.resume()
    }
}

@main
struct FocusReminderTests {
    @MainActor static func main() async throws {
        let suite = "sametable-reminders-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let delivery = TestReminderDelivery()
        let service = FocusReminderService(delivery: delivery, defaults: defaults)
        let now = Date.now
        var session = Participation(tableId: "", tableName: "Private table", sessionId: "one", goal: "Private goal",
                                    joinedAt: now, startedAt: now, plannedMinutes: 25, lockedMyself: false)
        func settle() async { for _ in 0..<12 { await Task.yield() } }
        service.reconcile(session: session, owner: "a")
        await settle()
        assert(delivery.requests == 0 && delivery.scheduled.isEmpty, "Starting focus must never request notification permission automatically")
        await service.setEnabled(true, session: session, owner: "a")
        await settle()
        assert(service.enabled && delivery.scheduled.count == 1)
        let first = delivery.scheduled.keys.first!
        service.reconcile(session: session, owner: "a")
        await settle()
        assert(delivery.scheduled.keys.first == first, "Repeated snapshots must not duplicate/reschedule the same reminder")
        session.finishedAt = .now
        service.reconcile(session: session, owner: "a")
        assert(delivery.scheduled.isEmpty)
        session.finishedAt = nil
        delivery.holdNext = true
        service.reconcile(session: session, owner: "a")
        await settle()
        assert(delivery.held != nil)
        var next = session; next.sessionId = "other-account"
        service.reconcile(session: next, owner: "b")
        await settle()
        delivery.releaseHeld()
        await settle()
        assert(delivery.scheduled.count == 1, "Late scheduling completion must not resurrect another account's reminder")
        await service.setEnabled(false, session: next, owner: "b")
        assert(!service.enabled && delivery.scheduled.isEmpty)
        delivery.status = .denied
        await service.setEnabled(true, session: next, owner: "b")
        await settle()
        assert(!service.enabled && delivery.scheduled.isEmpty)
        delivery.status = .allowed
        await service.setEnabled(true, session: next, owner: "b")
        await settle()
        delivery.status = .denied
        service.reconcile(session: next, owner: "b", force: true)
        await settle()
        assert(!service.enabled && delivery.scheduled.isEmpty, "Revoked notification permission clears pending reminders")
        delivery.status = .allowed
        var expired = session; expired.startedAt = .distantPast
        await service.setEnabled(true, session: expired, owner: "a")
        await settle()
        assert(delivery.scheduled.isEmpty, "No stale notification after recovering an expired timer")
        await service.setEnabled(false, session: nil, owner: "a")
        delivery.holdPermission = true
        let enabling = Task { await service.setEnabled(true, session: session, owner: "a") }
        await settle()
        assert(delivery.permissionWaiter != nil)
        service.reconcile(session: nil, owner: "b", force: true)
        delivery.permissionWaiter?.resume(returning: true)
        delivery.permissionWaiter = nil
        await enabling.value
        await settle()
        assert(delivery.scheduled.isEmpty, "Late permission approval must not resurrect a previous account's session")
        let denying = Task { await service.setEnabled(true, session: next, owner: "b") }
        await settle()
        service.reconcile(session: next, owner: "c", force: true)
        await settle()
        delivery.permissionWaiter?.resume(returning: false)
        delivery.permissionWaiter = nil
        await denying.value
        await settle()
        assert(!service.enabled && delivery.scheduled.isEmpty, "Late permission denial cancels the current context too")
        let dailyDelivery = TestReminderDelivery()
        let dailyCore = FocusReminderService(delivery: dailyDelivery, defaults: defaults, preferenceKey: "test.daily")
        let daily = DailyCommitmentReminder(service: dailyCore)
        daily.reconcile(owner: "a", hasCommitments: true)
        await settle()
        assert(!dailyCore.enabled && dailyDelivery.scheduled.isEmpty)
        let originalZone = NSTimeZone.default
        defer { NSTimeZone.default = originalZone }
        NSTimeZone.default = TimeZone(identifier: "America/Chicago")!
        let chosenHour = Calendar.current.component(.hour, from: daily.time)
        NSTimeZone.default = TimeZone(identifier: "Asia/Tokyo")!
        assert(Calendar.current.component(.hour, from: daily.time) == chosenHour, "Daily reminder follows the chosen local clock time when travelling")
        NSTimeZone.default = originalZone
        let nextDaily = daily.session(hasCommitments: true, now: now)!
        assert(nextDaily.endsAt > now && nextDaily.endsAt.timeIntervalSince(now) <= 25 * 3600)
        assert(daily.session(hasCommitments: false) == nil)
        await dailyCore.setEnabled(true, session: nextDaily, owner: "a")
        await settle()
        assert(dailyDelivery.scheduled.count == 1)
        daily.reconcile(owner: "b", hasCommitments: false)
        await settle()
        assert(dailyDelivery.scheduled.isEmpty, "No reminders after leaving an account with commitments")
        print("PASS: opt-in reminders, deduplication, early completion, account changes, asynchronous cancellation, denial/revocation, expired recovery")
    }
}
