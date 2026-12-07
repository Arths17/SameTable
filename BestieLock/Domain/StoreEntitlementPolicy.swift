import Foundation

/// Local prototype only. Never an authorization field and never uploaded to Firestore.
nonisolated enum StoreEntitlementPolicy {
    static let monthly = "com.sametable.localtest.monthly"
    static let annual = "com.sametable.localtest.annual"
    static let deskSet = "com.sametable.localtest.deskset"
    static let products = [monthly, annual, deskSet]
    static func grants(productID: String, verified: Bool, localEnvironment: Bool, expires: Date?, revoked: Date?, upgraded: Bool, now: Date = .now) -> Bool {
        products.contains(productID) && (productID == deskSet || expires != nil) && verified && localEnvironment && revoked == nil && !upgraded && (expires == nil || expires! > now)
    }
    static func hasExtras(_ products: Set<String>) -> Bool { products.contains(monthly) || products.contains(annual) }
}
