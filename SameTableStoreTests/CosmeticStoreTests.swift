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
