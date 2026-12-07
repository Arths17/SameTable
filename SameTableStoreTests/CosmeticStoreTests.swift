import XCTest
import StoreKit
import StoreKitTest
@testable import BestieLock

@MainActor final class CosmeticStoreTests: XCTestCase {
    func testLocalPurchaseLifecycle() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "SameTableLocal", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let store = CosmeticStore()
        await store.start()
        XCTAssertEqual(store.products.count, 3, store.message ?? "Missing local catalog")
        XCTAssertTrue(store.entitled.isEmpty)
        await store.purchase(try XCTUnwrap(store.products.first { $0.id == StoreEntitlementPolicy.monthly }))
        await expect(store, products: [StoreEntitlementPolicy.monthly])
        try await session.setSimulatedError(.generic(.unknown), forAPI: .subscriptionStatus)
        await store.refresh()
        XCTAssertTrue(store.hasExtras, "A transient status failure cannot erase unexpired verified access")
        XCTAssertTrue(store.statusMessage?.contains("known deadline") == true)
        try await session.setSimulatedError(nil, forAPI: .subscriptionStatus)
        await store.refresh()
        XCTAssertNil(store.statusMessage, "A recovered status read clears the stale error")
        try session.expireSubscription(productIdentifier: StoreEntitlementPolicy.monthly)
        await store.restore()
        await expect(store, products: [])
        try await session.buyProduct(identifier: StoreEntitlementPolicy.deskSet)
        await expect(store, products: [StoreEntitlementPolicy.deskSet])
        let recovered = CosmeticStore()
        await recovered.start()
        XCTAssertTrue(recovered.hasDeskSet)
        let purchase = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == StoreEntitlementPolicy.deskSet })
        try session.refundTransaction(identifier: purchase.identifier)
        await expect(store, products: [])
        await store.purchase(try XCTUnwrap(store.products.first { $0.id == StoreEntitlementPolicy.annual }))
        await expect(store, products: [StoreEntitlementPolicy.annual])
        try session.expireSubscription(productIdentifier: StoreEntitlementPolicy.annual)
        await store.restore()
        await expect(store, products: [])
    }
    func testPendingApprovalAndCancellation() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "SameTableLocal", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions(); session.askToBuyEnabled = false }
        let store = CosmeticStore()
        await store.start()
        let product = try XCTUnwrap(store.products.first { $0.id == StoreEntitlementPolicy.deskSet })
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)
        await store.purchase(product)
        XCTAssertTrue(store.entitled.isEmpty)
        XCTAssertFalse(store.busy)
        XCTAssertNil(store.message, "Cancelling a payment must stay neutral")
        try await session.setSimulatedError(nil, forAPI: .purchase)
        session.askToBuyEnabled = true
        await store.purchase(product)
        XCTAssertTrue(store.entitled.isEmpty, "Pending permission must not grant paid access")
        XCTAssertTrue(store.message?.contains("pending") == true)
        let pending = try XCTUnwrap(session.allTransactions().last { $0.productIdentifier == StoreEntitlementPolicy.deskSet })
        try session.approveAskToBuyTransaction(identifier: pending.identifier)
        // Observe the actual transaction listener, without manually refreshing the store.
        for _ in 0..<60 {
            if store.hasDeskSet { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(store.hasDeskSet, "Approval must reach the retained observer")
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .appStoreSync)
        await store.restore()
        XCTAssertTrue(store.hasDeskSet, "Cancelling Restore cannot remove verified permanent cosmetics")
        XCTAssertNil(store.message)
        XCTAssertFalse(store.busy)
        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
    }
    func testUnfinishedPurchaseRecovery() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "SameTableLocal", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        try await session.buyProduct(identifier: StoreEntitlementPolicy.deskSet)
        var before = 0
        for await result in StoreKit.Transaction.unfinished {
            if case .verified(let transaction) = result, transaction.productID == StoreEntitlementPolicy.deskSet { before += 1 }
        }
        XCTAssertGreaterThan(before, 0, "The fixture must actually leave a transaction unfinished")
        let recovered = CosmeticStore()
        await recovered.start()
        XCTAssertTrue(recovered.hasDeskSet)
        var after = 0
        for await result in StoreKit.Transaction.unfinished {
            if case .verified(let transaction) = result, transaction.productID == StoreEntitlementPolicy.deskSet { after += 1 }
        }
        XCTAssertEqual(after, 0, "Startup must deliver and then finish the recovered purchase")
    }
    private func expect(_ store: CosmeticStore, products: Set<String>) async {
        // StoreKit publishes changes asynchronously even after a test transaction API returns.
        for _ in 0..<60 {
            await store.refresh()
            if store.entitled == products { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(store.entitled, products)
    }
}
