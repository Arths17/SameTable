#if DEBUG
import Foundation
import Observation
import StoreKit

/// Debug-only purchase lab. A verified local AppTransaction must exist before any product/purchase API is called.
/// Production purchases, sandbox/live products and client/database entitlement flags are deliberately absent.
@MainActor @Observable
final class CosmeticStore {
    private(set) var products: [Product] = []
    private(set) var entitled: Set<String> = []
    private(set) var busy = false
    private(set) var message: String?
    private(set) var statusMessage: String?
    private var localReady = false
    private var refreshGeneration = 0
    private var updates: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private var access = StoreAccessBook()
    private var retiredTransactions: [String: UInt64] = [:]
    var hasExtras: Bool { StoreEntitlementPolicy.hasExtras(entitled) }
    var hasDeskSet: Bool { entitled.contains(StoreEntitlementPolicy.deskSet) }
    static var testingEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-localStoreTesting")
    }
    isolated deinit { updates?.cancel(); expiry?.cancel() }
    func start() async {
        guard Self.testingEnabled, !localReady, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let app = try await AppTransaction.shared
            guard case .verified(let transaction) = app, transaction.environment == .xcode else {
                message = "Select the local StoreKit configuration in Xcode. Purchases are disabled outside that environment."
                return
            }
            localReady = true
            updates = Task { [weak self] in
                for await result in StoreKit.Transaction.updates {
                    guard !Task.isCancelled, let self else { return }
                    guard case .verified(let transaction) = result, transaction.environment == .xcode,
                          StoreEntitlementPolicy.products.contains(transaction.productID) else { continue }
                    if transaction.revocationDate != nil || transaction.isUpgraded {
                        self.retiredTransactions[transaction.productID] = transaction.id
                        self.access.revoke(transaction.productID)
                        self.entitled = self.access.products(at: .now)
                    }
                    await self.refresh()
                    await self.finishIfHandled(transaction)
                }
            }
            products = try await Product.products(for: StoreEntitlementPolicy.products).sorted { $0.id < $1.id }
            await refresh()
            await finishRecoveredTransactions()
        } catch {
            localReady = false; updates?.cancel(); updates = nil; expiry?.cancel(); expiry = nil
            access.replace([], at: .now); entitled = []; products = []; statusMessage = nil
            message = "Local StoreKit configuration couldn't be loaded. Purchases are disabled."
        }
    }
    func refresh() async {
        refreshGeneration += 1
        let token = refreshGeneration
        guard localReady else { entitled = []; return }
        var statuses: [String: (StoreSubscriptionState, Bool, Date?)] = [:]
        var statusUnavailable = false
        var statusGrants: [StoreAccessGrant] = []
        if let subscription = products.first(where: { $0.subscription != nil })?.subscription {
            do {
                let observations = try await subscription.status
                statusUnavailable = observations.isEmpty
                for status in observations {
                    guard case .verified(let transaction) = status.transaction, transaction.environment == .xcode else { continue }
                    let state: StoreSubscriptionState
                    switch status.state {
                    case .subscribed: state = .subscribed
                    case .inGracePeriod: state = .grace
                    case .inBillingRetryPeriod: state = .retrying
                    case .revoked: state = .revoked
                    default: state = .expired
                    }
                    if case .verified(let renewal) = status.renewalInfo, renewal.currentProductID == transaction.productID {
                        statuses[transaction.productID] = (state, true, renewal.gracePeriodExpirationDate)
                    } else { statuses[transaction.productID] = (state, false, nil) }
                    let evidence = statuses[transaction.productID]!
                    if retiredTransactions[transaction.productID] != transaction.id,
                       let grant = StoreEntitlementPolicy.access(productID: transaction.productID, verified: true,
                        localEnvironment: true, expires: transaction.expirationDate, revoked: transaction.revocationDate,
                        upgraded: transaction.isUpgraded, state: evidence.0, renewalVerified: evidence.1, graceExpires: evidence.2) {
                        statusGrants.append(grant)
                    }
                }
            } catch {
                statusUnavailable = true
            }
        }
        let date = Date.now
        let knownSubscriptions = access.grants.values.filter { $0.validUntil != nil && $0.active(at: date) }
        if statusUnavailable && !knownSubscriptions.isEmpty {
            statusMessage = "Couldn't refresh local subscription status. Previously verified access lasts until its known deadline."
        } else { statusMessage = nil }
        var fresh = statusGrants
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, retiredTransactions[transaction.productID] != transaction.id else { continue }
            if transaction.productID != StoreEntitlementPolicy.deskSet && statusUnavailable,
               transaction.environment == .xcode, transaction.revocationDate == nil, !transaction.isUpgraded,
               let prior = access.grants[transaction.productID], prior.active(at: date) {
                fresh.append(prior) // Never invent or extend access during a transient status failure.
                continue
            }
            let status = statuses[transaction.productID] ?? (.expired, false, nil)
            if let grant = StoreEntitlementPolicy.access(productID: transaction.productID, verified: true,
                localEnvironment: transaction.environment == .xcode, expires: transaction.expirationDate,
                revoked: transaction.revocationDate, upgraded: transaction.isUpgraded,
                state: status.0, renewalVerified: status.1, graceExpires: status.2, now: date) { fresh.append(grant) }
        }
        if statusUnavailable {
            for prior in knownSubscriptions where !fresh.contains(where: { $0.productID == prior.productID }) {
                let latest = await StoreKit.Transaction.latest(for: prior.productID)
                if case .unverified = latest { continue }
                if case .verified(let transaction) = latest {
                    guard transaction.environment == .xcode, transaction.revocationDate == nil, !transaction.isUpgraded,
                          retiredTransactions[transaction.productID] != transaction.id else { continue }
                }
                fresh.append(prior) // Finite, previously verified evidence only; a missing response cannot extend it.
            }
        }
        guard token == refreshGeneration else { return }
        let effectiveNow = Date.now
        access.replace(fresh, at: effectiveNow)
        entitled = access.products(at: effectiveNow)
        scheduleExpiry()
    }
    private func scheduleExpiry() {
        expiry?.cancel()
        entitled = access.products(at: .now)
        guard let deadline = access.nextExpiration(after: .now) else { expiry = nil; return }
        // One cancellable task; no per-second polling, background job or network sync prompt.
        let delay = min(86400, max(0.05, deadline.timeIntervalSinceNow))
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.entitled = self.access.products(at: .now)
            await self.refresh()
        }
    }
    private func finishIfHandled(_ transaction: StoreKit.Transaction) async {
        guard transaction.environment == .xcode, StoreEntitlementPolicy.products.contains(transaction.productID) else { return }
        if entitled.contains(transaction.productID) || transaction.revocationDate != nil || transaction.isUpgraded ||
            (transaction.expirationDate.map { $0 <= Date.now } ?? false) { await transaction.finish() }
    }
    private func finishRecoveredTransactions() async {
        for await result in StoreKit.Transaction.unfinished {
            guard case .verified(let transaction) = result else { continue }
            await finishIfHandled(transaction)
        }
    }
    func reconcileOnForeground() async {
        guard localReady else { return }
        await refresh()
        await finishRecoveredTransactions()
    }
    func purchase(_ product: Product) async {
        guard localReady, Self.testingEnabled, !busy, StoreEntitlementPolicy.products.contains(product.id) else { return }
        busy = true; message = nil
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result, transaction.environment == .xcode,
                      transaction.productID == product.id else {
                    message = "This local test purchase could not be verified."; return
                }
                await refresh()
                await finishIfHandled(transaction)
                message = entitled.contains(transaction.productID) ? "Local test purchase verified. No real payment was made." : "StoreKit saved the verified test purchase. Access is still refreshing; use Restore if needed."
            case .pending: message = "Test approval is pending. Nothing is unlocked yet."
            case .userCancelled: break
            @unknown default: message = "The purchase wasn't completed. Try the local test again."
            }
        } catch StoreKitError.userCancelled { /* A cancelled sheet is an ordinary choice. */ }
        catch { message = "The local test purchase failed. Your free features remain available." }
    }
    func restore() async {
        guard localReady, Self.testingEnabled, !busy else { return }
        busy = true; message = nil
        defer { busy = false }
        do {
            try await AppStore.sync(); await refresh(); await finishRecoveredTransactions()
            message = statusMessage == nil ? "Local test entitlements refreshed." : "Restore contacted StoreKit. Some subscription details aren't available yet."
        } catch StoreKitError.userCancelled { }
        catch { message = "Couldn't restore local test purchases." }
    }
}
#endif
