import SwiftUI

/// Some displays have no top safe area. On iPhone Duo's outer display the status
/// bar sits beside the content, so a screen without a navigation bar would touch
/// the top edge. This adds only the part of `length` the safe area doesn't cover.
private struct MinimumTopMargin: ViewModifier {
    let length: CGFloat
    @State private var topInset: CGFloat?

    func body(content: Content) -> some View {
        content
            .padding(.top, max(0, length - (topInset ?? length)))
            // Measured outside the padding, so the padding never feeds back into the inset.
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { topInset = $0 }
    }
}

extension View {
    func minimumTopMargin(_ length: CGFloat) -> some View {
        modifier(MinimumTopMargin(length: length))
    }
}
