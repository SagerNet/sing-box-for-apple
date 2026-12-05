import Perception
import SwiftUI

/// `View.environment(_:)` and `Environment(_:)` each resolve to either SwiftUI's or Perception's
/// storage depending on the availability context of the call site, and the two do not see each
/// other. The generic parameter here is not statically `Observable`, which pins both ends to
/// Perception's storage on every platform.
@propertyWrapper
public struct EnvironmentModel<Model: AnyObject & Perceptible>: DynamicProperty {
    @Environment(Model.self) private var model

    public init() {}

    public var wrappedValue: Model {
        model
    }
}

public extension View {
    func environmentModel(_ model: some AnyObject & Perceptible) -> some View {
        environment(model)
    }
}
