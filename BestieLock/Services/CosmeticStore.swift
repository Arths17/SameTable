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
    private var localReady = false
    private var refreshGeneration = 0
    private var updates: Task<Void, Never>?
    var hasExtras: Bool { StoreEntitlementPolicy.hasExtras(entitled) }
    var hasDeskSet: Bool { entitled.contains(StoreEntitlementPolicy.deskSet) }
    static var testingEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("-localStoreTesting")
    }
    isolated deinit { updates?.cancel() }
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
                    await self.refresh()
                    if case .verified(let transaction) = result, transaction.environment == .xcode { await transaction.finish() }
                }
            }
            products = try await Product.products(for: StoreEntitlementPolicy.products).sorted { $0.id < $1.id }
            await refresh()
        } catch { localReady = false; message = "Local StoreKit configuration couldn't be loaded. Purchases are disabled." }
    }
    func refresh() async {
        refreshGeneration += 1
        let token = refreshGeneration
        guard localReady else { entitled = []; return }
        var activeSubscriptions: Set<String> = []
        if let subscription = products.first(where: { $0.subscription != nil })?.subscription {
            do {
                for status in try await subscription.status where status.state == .subscribed {
                    if case .verified(let transaction) = status.transaction, transaction.environment == .xcode {
                        activeSubscriptions.insert(transaction.productID)
                    }
                }
            } catch { message = "Couldn't refresh local subscription status. Core features remain free." }
        }
        var current: Set<String> = []
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            guard transaction.productID == StoreEntitlementPolicy.deskSet || activeSubscriptions.contains(transaction.productID) else { continue }
            if StoreEntitlementPolicy.grants(productID: transaction.productID, verified: true, localEnvironment: transaction.environment == .xcode,
                expires: transaction.expirationDate, revoked: transaction.revocationDate, upgraded: transaction.isUpgraded) {
                current.insert(transaction.productID)
            }
        }
        if token == refreshGeneration { entitled = current }
    }
    func purchase(_ product: Product) async {
        guard localReady, Self.testingEnabled, !busy, StoreEntitlementPolicy.products.contains(product.id) else { return }
        busy = true; message = nil
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result, transaction.environment == .xcode else {
                    message = "This local test purchase could not be verified."; return
                }
                await refresh()
                await transaction.finish()
                message = "Local test purchase verified. No real payment was made."
            case .pending: message = "Test approval is pending. Nothing is unlocked yet."
            case .userCancelled: break
            @unknown default: message = "The purchase wasn't completed. Try the local test again."
            }
        } catch { message = "The local test purchase failed. Your free features remain available." }
    }
    func restore() async {
        guard localReady, Self.testingEnabled, !busy else { return }
        busy = true
        defer { busy = false }
        do { try await AppStore.sync(); await refresh(); message = "Local test entitlements refreshed." }
        catch { message = "Couldn't restore local test purchases." }
    }
}
#endif
