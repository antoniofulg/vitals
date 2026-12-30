import AppKit
import SwiftUI
import VitalsCore

public struct MenuBarLabelView: View, Equatable {
    public let presentation: MenuBarPresentation
    @Environment(\.colorScheme) private var colorScheme

    public init(presentation: MenuBarPresentation) {
        self.presentation = presentation
    }

    public nonisolated static func == (lhs: MenuBarLabelView, rhs: MenuBarLabelView) -> Bool {
        lhs.presentation == rhs.presentation
    }

    public var body: some View {
        let image = MenuBarRenderer.renderImage(for: presentation, colorScheme: colorScheme)
        Image(nsImage: image)
            .renderingMode(image.isTemplate ? .template : .original)
            .accessibilityLabel(presentation.accessibilitySummary)
    }
}
