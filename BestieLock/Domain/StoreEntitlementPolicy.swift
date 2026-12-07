import Foundation

nonisolated enum StoreSubscriptionState: Sendable { case subscribed, grace, expired, retrying, revoked }

/// An in-memory deadline derived by the StoreKit adapter from verified transactions/renewal info.
/// No Codable conformance: this is never a persisted client premium flag or Firestore authorization.
nonisolated struct StoreAccessGrant: Equatable, Sendable {
    let productID: String
    let validUntil: Date?
    fileprivate init(productID: String, validUntil: Date?) { self.productID = productID; self.validUntil = validUntil }
    func active(at date: Date) -> Bool { validUntil.map { $0 > date } ?? true }
}

nonisolated struct StoreAccessBook: Equatable {
    private(set) var grants: [String: StoreAccessGrant] = [:]
    mutating func replace(_ values: [StoreAccessGrant], at date: Date) {
        grants = [:]
        for value in values where value.active(at: date) {
            if let old = grants[value.productID], (old.validUntil ?? .distantFuture) >= (value.validUntil ?? .distantFuture) { continue }
            grants[value.productID] = value
        }
    }
    mutating func revoke(_ productID: String) { grants[productID] = nil }
    func products(at date: Date) -> Set<String> { Set(grants.values.filter { $0.active(at: date) }.map(\.productID)) }
    func nextExpiration(after date: Date) -> Date? { grants.values.compactMap(\.validUntil).filter { $0 > date }.min() }
}

/// Local-test SKU catalog until production products/benefits/pricing are explicitly approved.
nonisolated enum StoreEntitlementPolicy {
    static let monthly = "com.sametable.localtest.monthly"
    static let annual = "com.sametable.localtest.annual"
    static let deskSet = "com.sametable.localtest.deskset"
    static let products = [monthly, annual, deskSet]
    static func access(productID: String, verified: Bool, localEnvironment: Bool, expires: Date?, revoked: Date?, upgraded: Bool,
                       state: StoreSubscriptionState = .subscribed, renewalVerified: Bool = false, graceExpires: Date? = nil, now: Date = .now) -> StoreAccessGrant? {
        guard products.contains(productID), verified, localEnvironment, revoked == nil, !upgraded else { return nil }
        if productID == deskSet { return StoreAccessGrant(productID: productID, validUntil: nil) }
        guard let expires else { return nil }
        switch state {
        case .subscribed where expires > now: return StoreAccessGrant(productID: productID, validUntil: expires)
        case .grace where renewalVerified && (graceExpires ?? .distantPast) > now:
            return StoreAccessGrant(productID: productID, validUntil: graceExpires)
        default: return nil
        }
    }
    static func grants(productID: String, verified: Bool, localEnvironment: Bool, expires: Date?, revoked: Date?, upgraded: Bool, now: Date = .now) -> Bool {
        access(productID: productID, verified: verified, localEnvironment: localEnvironment, expires: expires, revoked: revoked, upgraded: upgraded, now: now) != nil
    }
    static func hasExtras(_ products: Set<String>) -> Bool { products.contains(monthly) || products.contains(annual) }
}
