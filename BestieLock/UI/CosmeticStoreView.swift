#if DEBUG
import SwiftUI
import StoreKit

struct CosmeticStoreView: View {
    @Environment(AppModel.self) private var model
    private var store: CosmeticStore { model.commerce }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("A few little extras").font(Theme.display).foregroundStyle(Theme.ink)
                Text("Local purchase lab").font(Theme.hand(28)).foregroundStyle(Theme.green)
                Text("Test prices only. No real money, approved pricing or live products. Monthly and annual subscriptions unlock the same cosmetic preview; the keepsake desk set is a separate one-time test purchase.")
                NibView(mood: .happy, size: 80, accessory: store.hasExtras ? .flower : .none)
                if store.hasDeskSet { Label("Keepsake desk set · local test owned", systemImage: "pencil.and.ruler") }
                Text("Always included").font(Theme.title)
                Text("Solo focus, voluntary blocking, private friend tables, every personal and shared commitment, standard room progression, privacy and safety remain free. A subscription never changes anyone else's access.")
                if CosmeticStore.testingEnabled {
                    ForEach(store.products) { product in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(product.displayName).font(Theme.headline)
                            Text(terms(product)).font(.footnote)
                            Button(store.entitled.contains(product.id) ? "Owned in local test" : "Test purchase · \(product.displayPrice)") {
                                Task { await store.purchase(product) }
                            }.buttonStyle(OutlineButtonStyle()).disabled(store.busy || store.entitled.contains(product.id))
                        }
                    }
                    Button("Restore local test purchases") { Task { await store.restore() } }.disabled(store.busy)
                } else {
                    Text("Open the SameTableLocalStore scheme in Xcode to run this lab. Purchase APIs are disabled in this launch.").font(.footnote)
                }
                if store.busy { ProgressView().accessibilityLabel("Loading local test purchases") }
                if let status = store.statusMessage { Text(status).font(.footnote).accessibilityAddTraits(.updatesFrequently) }
                if let message = store.message { Text(message).font(.footnote).accessibilityAddTraits(.updatesFrequently) }
            }.padding(Theme.Space.xl)
        }.background(PaperBackground()).navigationTitle("Cosmetic lab")
            .task { await store.start() }
    }
    private func terms(_ product: Product) -> String {
        switch product.id {
        case StoreEntitlementPolicy.monthly: return "LOCAL TEST: \(product.displayPrice) per month, automatically renews until cancelled in the test environment."
        case StoreEntitlementPolicy.annual: return "LOCAL TEST: \(product.displayPrice) per year, automatically renews until cancelled in the test environment."
        default: return "LOCAL TEST: \(product.displayPrice) once; a permanent cosmetic test entitlement."
        }
    }
}
#endif
