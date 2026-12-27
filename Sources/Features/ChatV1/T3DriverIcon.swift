import SwiftUI

/// Artwork from installed T3 Code 0.1.16's ProviderIcon and driver registry.
struct T3DriverIcon: View {
    let driver: String
    let side: CGFloat
    var avatar = false

    @ViewBuilder private var artwork: some View {
        if let name = T3Catalog.driverIconAsset(driver) {
            Image(name).renderingMode(.original).resizable().scaledToFit()
        } else {
            Image(systemName: "terminal").resizable().scaledToFit().foregroundStyle(Color.tfSub)
        }
    }

    var body: some View {
        if avatar {
            ZStack {
                Circle().fill(Color.tfCard)
                artwork.padding(side * 0.23)
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
        } else {
            artwork.frame(width: side, height: side)
                .accessibilityHidden(true)
        }
    }
}
