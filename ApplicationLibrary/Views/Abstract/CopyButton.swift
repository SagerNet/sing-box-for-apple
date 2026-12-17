#if !os(tvOS)
    import SwiftUI

    #if os(iOS)
        import UIKit
    #elseif os(macOS)
        import AppKit
    #endif

    @MainActor
    public struct CopyButton: View {
        private let text: String

        @State private var copied = false

        public init(_ text: String) {
            self.text = text
        }

        public var body: some View {
            Button {
                copyToClipboard()
            } label: {
                if copied {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "doc.on.doc")
                        .foregroundStyle(.blue)
                }
            }
            #if os(macOS)
            .buttonStyle(.plain)
            #endif
        }

        private func copyToClipboard() {
            #if os(iOS)
                UIPasteboard.general.string = text
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
            #elseif os(macOS)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            #endif
            withAnimation {
                copied = true
            }
            Task {
                try? await Task.sleep(nanoseconds: NSEC_PER_SEC * 2)
                withAnimation {
                    copied = false
                }
            }
        }
    }
#endif
