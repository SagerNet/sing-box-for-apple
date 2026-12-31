import SwiftUI

public extension Binding {
    func unwrapped<T>(_ defaultValue: T) -> Binding<T> where Value == T? {
        Binding<T>(get: {
            wrappedValue ?? defaultValue
        }, set: { newValue in
            wrappedValue = newValue
        })
    }
}

public extension Binding where Value == Int32 {
    func stringBinding() -> Binding<String> {
        Binding<String> {
            wrappedValue == 0 ? "" : String(wrappedValue)
        } set: { newValue in
            wrappedValue = Int32(newValue) ?? 0
        }
    }
}
