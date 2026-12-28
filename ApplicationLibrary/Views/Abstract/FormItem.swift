import Foundation
import SwiftUI

public struct FormView<Content: View>: View {
    #if os(iOS)
        @Environment(\.tabBottomInset) private var bottomInset
    #endif
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        #if os(iOS)
            if #available(iOS 17.0, *) {
                Form {
                    content
                        .environment(\.tabBottomInset, 0)
                }
                .contentMargins(.bottom, bottomInset > 0 ? bottomInset : nil, for: .scrollContent)
                .contentMargins(.bottom, bottomInset > 0 ? bottomInset : nil, for: .scrollIndicators)
            } else {
                Form {
                    content
                        .environment(\.tabBottomInset, 0)
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if bottomInset > 0 {
                        Color.clear.frame(height: bottomInset)
                    }
                }
            }
        #elseif os(macOS)
            Form {
                content
            }
            .formStyle(.grouped)
            .unboundedFormWidth()
        #else
            Form {
                content
            }
        #endif
    }
}

public func FormTextItem(_ name: LocalizedStringKey, _ value: String) -> some View {
    FormTextItem(name) {
        Text(value)
    }
}

public func FormTextItem(_ name: LocalizedStringKey, @ViewBuilder _ value: () -> some View) -> some View {
    #if os(tvOS)
        Button {} label: {
            HStack {
                Text(name)
                Spacer()
                value()
                    .multilineTextAlignment(.trailing)
                    .font(Font.system(.caption, design: .monospaced))
            }
        }
    #else
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            value()
                .multilineTextAlignment(.trailing)
                .font(Font.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    #endif
}

public func FormTextItem(_ name: LocalizedStringKey, _ systemImage: String, @ViewBuilder _ value: () -> some View) -> some View {
    #if os(tvOS)
        Button {} label: {
            HStack {
                Label(name, systemImage: systemImage)
                Spacer()
                value()
                    .multilineTextAlignment(.trailing)
                    .font(Font.system(.caption, design: .monospaced))
            }
        }
    #else
        HStack(alignment: .firstTextBaseline) {
            Label(name, systemImage: systemImage)
            value()
                .multilineTextAlignment(.trailing)
                .font(Font.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    #endif
}

public func FormProgressView() -> some View {
    // ProgressView reports Double.leastNormalMagnitude as its first text baseline on iOS,
    // dragging the baseline of the enclosing stack to the top of the item.
    ProgressView()
        .controlSize(.small)
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
}

public func FormItem(_ title: String, @ViewBuilder content: () -> some View) -> some View {
    #if os(iOS)
        HStack {
            Text(title)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer()
            Spacer()
            content()
        }
    #elseif os(tvOS)
        HStack {
            Text(title)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .layoutPriority(1)
            Spacer()
            Spacer()
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)
                .layoutPriority(1)
        }
    #elseif os(macOS)
        LabeledContent(title) {
            content()
                .labelsHidden()
        }
    #endif
}

public func FormToggle(_ titleKey: LocalizedStringKey, _ subtitleKey: LocalizedStringKey, _ isOn: Binding<Bool>, header: LocalizedStringKey? = nil, _ action: @escaping (_ newValue: Bool) async -> Void) -> some View {
    #if os(macOS)
        Section {
            Toggle(isOn: isOn) {
                VStack(alignment: .leading) {
                    Text(titleKey)
                    Spacer()
                    Text(subtitleKey)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .onChangeCompat(of: isOn.wrappedValue) { newValue in
                Task {
                    await action(newValue)
                }
            }
        } header: {
            if let header {
                Text(header)
            }
        }
    #else
        Section {
            Toggle(titleKey, isOn: isOn)
                .onChangeCompat(of: isOn.wrappedValue) { newValue in
                    Task {
                        await action(newValue)
                    }
                }
        } header: {
            if let header {
                Text(header)
            }
        } footer: {
            Text(subtitleKey)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    #endif
}

public func FormButton(action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
    Button(action: action, label: label)
    #if os(macOS)
        .buttonStyle(.plain)
        .foregroundColor(.accentColor)
    #endif
}

public func FormButton(_ titleKey: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    Button(titleKey, action: action)
    #if os(macOS)
        .buttonStyle(.plain)
        .foregroundColor(.accentColor)
    #endif
}

public func FormButton(role: ButtonRole?, action: @escaping () -> Void, @ViewBuilder label: () -> some View) -> some View {
    Button(role: role, action: action, label: label)
    #if os(macOS)
        .buttonStyle(.plain)
        .foregroundColor(.accentColor)
    #endif
}

public func FormLink(destination: URL, @ViewBuilder label: () -> some View) -> some View {
    Link(destination: destination, label: label)
    #if os(macOS)
        .buttonStyle(.plain)
        .foregroundColor(.accentColor)
    #endif
}

public func FormNavigationLink(@ViewBuilder destination: () -> some View, @ViewBuilder label: () -> some View) -> some View {
    #if !os(tvOS)
        NavigationLink(destination: destination, label: label)
    #else
        NavigationLink(destination: {
            destination()
                .toolbar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        BackButton()
                    }
                }
        }, label: label)
    #endif
}

public struct FormPickerOption<Value: Hashable>: Identifiable {
    public let value: Value
    public let name: String

    public var id: Value {
        value
    }

    public init(_ value: Value, _ name: String) {
        self.value = value
        self.name = name
    }
}

public struct FormPicker<Value: Hashable>: View {
    private let title: String
    private let options: [FormPickerOption<Value>]
    @Binding private var selection: Value

    public init(_ title: String, options: [FormPickerOption<Value>], selection: Binding<Value>) {
        self.title = title
        self.options = options
        _selection = selection
    }

    public var body: some View {
        #if os(tvOS)
            FormNavigationLink {
                FormPickerListView(title: title, options: options, selection: $selection)
            } label: {
                HStack {
                    Text(title)
                    Spacer()
                    Text(options.first { $0.value == selection }?.name ?? "")
                        .foregroundStyle(.secondary)
                }
            }
        #else
            Picker(title, selection: $selection) {
                ForEach(options) { option in
                    Text(option.name).tag(option.value)
                }
            }
        #endif
    }
}

#if os(tvOS)
    private struct FormPickerListView<Value: Hashable>: View {
        let title: String
        let options: [FormPickerOption<Value>]
        @Binding var selection: Value
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            FormView {
                ForEach(options) { option in
                    Button {
                        selection = option.value
                        dismiss()
                    } label: {
                        HStack {
                            Text(option.name)
                            Spacer()
                            Image(systemName: "checkmark")
                                .opacity(selection == option.value ? 1 : 0)
                        }
                    }
                }
            }
            .navigationTitle(title)
        }
    }
#endif

#if os(macOS)
    public func FormNavigationLink(value: some Hashable, @ViewBuilder label: () -> some View) -> some View {
        NavigationLink(value: value, label: label)
    }

    public extension View {
        func formNavigationDestination<D: Hashable>(for data: D.Type, @ViewBuilder destination: @escaping (D) -> some View) -> some View {
            navigationDestination(for: data, destination: destination)
        }
    }
#endif
