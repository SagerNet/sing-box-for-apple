import Perception
import SwiftUI

#if os(tvOS)
    /// tvOS starts at 17 and observes natively; the back-ports are unavailable or deprecated there.
    typealias Bindable = SwiftUI.Bindable

    struct WithPerceptionTracking<Content: View>: View {
        @ViewBuilder let content: () -> Content

        var body: Content {
            content()
        }
    }
#else
    typealias Bindable = Perception.Bindable
#endif
