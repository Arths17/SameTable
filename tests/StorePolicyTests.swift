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
        let graceEnd = now.addingTimeInterval(600)
        let grace = StoreEntitlementPolicy.access(productID: StoreEntitlementPolicy.monthly, verified: true, localEnvironment: true,
            expires: now.addingTimeInterval(-60), revoked: nil, upgraded: false, state: .grace, renewalVerified: true, graceExpires: graceEnd, now: now)!
        assert(grace.validUntil == graceEnd && grace.active(at: now) && !grace.active(at: graceEnd))
        for state: StoreSubscriptionState in [.expired, .retrying, .revoked] {
            assert(StoreEntitlementPolicy.access(productID: StoreEntitlementPolicy.monthly, verified: true, localEnvironment: true,
                expires: now.addingTimeInterval(-60), revoked: nil, upgraded: false, state: state, renewalVerified: true, graceExpires: graceEnd, now: now) == nil)
        }
        assert(StoreEntitlementPolicy.access(productID: StoreEntitlementPolicy.monthly, verified: true, localEnvironment: true,
            expires: now.addingTimeInterval(-60), revoked: nil, upgraded: false, state: .grace, renewalVerified: false, graceExpires: graceEnd, now: now) == nil)
        let permanent = StoreEntitlementPolicy.access(productID: StoreEntitlementPolicy.deskSet, verified: true, localEnvironment: true,
            expires: nil, revoked: nil, upgraded: false, now: now)!
        var book = StoreAccessBook()
        book.replace([grace, grace, permanent], at: now)
        assert(book.products(at: now) == [StoreEntitlementPolicy.monthly, StoreEntitlementPolicy.deskSet])
        assert(book.nextExpiration(after: now) == graceEnd)
        assert(book.products(at: graceEnd) == [StoreEntitlementPolicy.deskSet], "Known access expires without a StoreKit callback")
        book.revoke(StoreEntitlementPolicy.deskSet)
        assert(book.products(at: graceEnd).isEmpty)
        print("PASS: verified grace periods, finite offline access, duplicate observations and clock-driven expiration")
        print("PASS: verified local-only entitlements, expiry, revocation, upgrades and product separation")
    }
}
