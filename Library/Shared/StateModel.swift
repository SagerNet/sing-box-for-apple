import Perception
import SwiftUI

#if os(tvOS)
    public typealias StateModelObject = AnyObject & Observable
#else
    public typealias StateModelObject = AnyObject & Perceptible
#endif

private final class StateModelStorage: ObservableObject {
    var model: AnyObject?
}

@propertyWrapper
public struct StateModel<Model: StateModelObject>: DynamicProperty, Equatable {
    @StateObject private var storage = StateModelStorage()
    private let initialValue: () -> Model

    public init(wrappedValue: @autoclosure @escaping () -> Model) {
        initialValue = wrappedValue
    }

    public var wrappedValue: Model {
        if let model = storage.model {
            return unsafeDowncast(model, to: Model.self)
        }
        let model = initialValue()
        storage.model = model
        return model
    }

    #if os(tvOS)
        public var projectedValue: SwiftUI.Bindable<Model> {
            SwiftUI.Bindable(wrappedValue)
        }
    #else
        public var projectedValue: Perception.Bindable<Model> {
            Perception.Bindable(wrappedValue)
        }
    #endif

    public static func == (_: Self, _: Self) -> Bool {
        true
    }
}
