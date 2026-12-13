import ApplicationLibrary
import Libbox
import Library
import Perception
import SwiftUI

struct ProfileEditorWrapperView: View {
    @Binding var text: String
    let isEditable: Bool

    @StateModel private var controller = RunestoneEditorController()
    @State private var configurationError: String?
    @State private var validationTask: Task<Void, Never>?

    var body: some View {
        WithPerceptionTracking {
            VStack(spacing: 0) {
                RunestoneTextView(text: $text, isEditable: isEditable, controller: controller)

                if isEditable {
                    EditorToolbarView(
                        canUndo: controller.canUndo,
                        canRedo: controller.canRedo,
                        onUndo: { controller.undo() },
                        onRedo: { controller.redo() },
                        onFormat: { formatConfiguration() },
                        onInsertSymbol: { controller.insertSymbol($0) },
                        configurationError: configurationError,
                        onDismissError: { configurationError = nil }
                    )
                }
            }
            .onChangeCompat(of: text) {
                if isEditable {
                    scheduleValidation()
                }
            }
        }
    }

    private func scheduleValidation() {
        configurationError = nil
        validationTask?.cancel()
        validationTask = Task {
            try? await Task.sleep(nanoseconds: 2 * NSEC_PER_SEC)
            guard !Task.isCancelled else { return }
            await checkConfiguration()
        }
    }

    private func checkConfiguration() async {
        let content = text
        if content.isEmpty {
            return
        }
        do {
            try checkConfig(content)
            configurationError = nil
        } catch {
            configurationError = error.localizedDescription
        }
    }

    private func formatConfiguration() {
        let content = text
        if content.isEmpty {
            return
        }
        do {
            let formatted = try formatConfig(content)
            if formatted != content {
                controller.setText(formatted)
            }
        } catch {
            configurationError = error.localizedDescription
        }
    }
}
