#if DEBUG
import SwiftUI

/// Source for the bundled icon assets: original Nib art, rendered locally at 1024px without user data.
struct BrandArtwork: View {
    var dark = false
    var body: some View {
        ZStack {
            Color(UIColor(hex: dark ? 0x17110C : 0x1E3A2B))
            Circle().fill(Color(UIColor(hex: dark ? 0x3B2B1D : 0xF1E7D0))).frame(width: 870, height: 870)
            NibView(mood: .idle, size: 600, staticArtwork: true)
        }.frame(width: 1024, height: 1024)
    }
}
#endif
