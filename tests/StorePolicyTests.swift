import Foundation
@main struct StorePolicyTests {
    static func main() {
        let now = Date.now
        func grants(id: String = StoreEntitlementPolicy.monthly, verified: Bool = true, local: Bool = true, expires: Date? = nil, revoked: Date? = nil, upgraded: Bool = false) -> Bool {
            StoreEntitlementPolicy.grants(productID: id, verified: verified, localEnvironment: local, expires: expires, revoked: revoked, upgraded: upgraded, now: now)
        }
        assert(!grants(), "Subscriptions require an expiration date")
        assert(grants(expires: now.addingTimeInterval(600)))
        assert(!grants(verified: false) && !grants(local: false) && !grants(id: "forged"))
        assert(!grants(expires: now) && !grants(expires: now.addingTimeInterval(-1)))
        assert(!grants(revoked: now) && !grants(upgraded: true))
        assert(grants(id: StoreEntitlementPolicy.deskSet))
        assert(StoreEntitlementPolicy.hasExtras([StoreEntitlementPolicy.annual]))
        assert(!StoreEntitlementPolicy.hasExtras([StoreEntitlementPolicy.deskSet]))
        print("PASS: verified local-only entitlements, expiry, revocation, upgrades and product separation")
    }
}
