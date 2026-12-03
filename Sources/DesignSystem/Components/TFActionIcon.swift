import SwiftUI

/// Единый вход для универсальных иконок приложения — Lucide
/// (решение владельца 03.12.2026, правило закреплено в `AGENT-CYCLE.md`).
///
/// Геометрия — официальная, из `Resources/Assets.xcassets/Lucide-<имя>`:
/// 24×24, stroke 1.5 (уточнение владельца 03.12.2026), шаблонная окраска. Своей перерисовки и веб-рендерера нет.
/// Системные контролы Apple (`Button`, `NavigationLink`, тулбар) остаются на
/// SF Symbols, брендовые логотипы провайдеров — на своих ассетах.
public struct TFActionIcon: View {
    let name: String
    var size: CGFloat

    public init(name: String, size: CGFloat = 20) {
        self.name = name
        self.size = size
    }

    private var assetName: String {
        name.hasPrefix("Lucide-") ? name : "Lucide-\(name)"
    }

    public var body: some View {
        Image(assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
