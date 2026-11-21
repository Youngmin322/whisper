import SwiftUI
import UIKit

/// Chooses between the one-column phone flow and the wider workspace.
///
/// Size classes decide this rather than the device model: iPhone Duo's inner
/// display is regular in both directions, while its outer display behaves like
/// any other iPhone. The inner display also ignores supported orientations, so
/// orientation is not a reliable signal either.
enum WhisperLayoutMode: Equatable {
    case compact
    case workspace

    static func resolve(
        idiom: UIUserInterfaceIdiom,
        horizontalSizeClass: UserInterfaceSizeClass?,
        verticalSizeClass: UserInterfaceSizeClass?
    ) -> WhisperLayoutMode {
        // iPad keeps the workspace in every window size; its tab view adapts on its own.
        if idiom == .pad { return .workspace }
        // A landscape iPhone is regular wide but compact tall, so it keeps the phone flow.
        return horizontalSizeClass == .regular && verticalSizeClass == .regular ? .workspace : .compact
    }
}
