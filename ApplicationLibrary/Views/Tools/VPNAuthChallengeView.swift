import Libbox
import Library
import SwiftUI

struct VPNBrowserSession: Identifiable {
    let id: String
    let request: VPNBrowserRequest
    let onResult: (VPNBrowserResult) -> Void
}

@MainActor
struct VPNAuthChallengeView: View {
    let viewModel: VPNStatusViewModel
    let challenge: VPNAuthChallenge

    private enum Phase {
        case editing
        case submitting
        case submitted
        case cancelling
    }

    @State private var values: [String: String]
    @State private var phase: Phase = .editing
    @Binding var alert: AlertState?
    @Binding var showAuthURLQRCode: Bool
    @Binding var browserSession: VPNBrowserSession?

    init(
        viewModel: VPNStatusViewModel,
        challenge: VPNAuthChallenge,
        alert: Binding<AlertState?>,
        showAuthURLQRCode: Binding<Bool>,
        browserSession: Binding<VPNBrowserSession?>
    ) {
        self.viewModel = viewModel
        self.challenge = challenge
        _alert = alert
        _showAuthURLQRCode = showAuthURLQRCode
        _browserSession = browserSession
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: challenge.form.fields.map { ($0.submissionKey, $0.value) }))
    }

    var body: some View {
        Section("Authentication") {
            if !challenge.banner.isEmpty {
                Text(challenge.banner)
                    .foregroundStyle(.secondary)
            }
            if !challenge.message.isEmpty {
                Text(challenge.message)
            }
            if !challenge.username.isEmpty {
                FormTextItem("Username", challenge.username)
            }
            if challenge.deadline > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(challenge.deadline) - Int(context.date.timeIntervalSince1970))
                    FormTextItem("Expires", String(format: "%d:%02d", seconds / 60, seconds % 60))
                }
            }
            if phase == .submitted {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Verifying")
                }
            } else {
                challengeContent
                    .disabled(phase != .editing)
            }
            FormButton(role: .destructive) {
                perform(.cancelling) {
                    try await viewModel.cancelChallenge(challenge.target)
                }
            } label: {
                if phase == .cancelling {
                    ProgressView()
                } else {
                    Text("Cancel")
                }
            }
            .disabled(phase != .editing)
        }
        .task(id: challenge.error) {
            if !challenge.error.isEmpty {
                alert = AlertState(errorMessage: challenge.error)
            }
        }
    }

    @ViewBuilder
    private var challengeContent: some View {
        if challenge.hasForm {
            ForEach(challenge.form.fields, id: \.submissionKey) { field in
                fieldView(field)
            }
            FormButton {
                perform(.submitting) {
                    try await viewModel.submitForm(challenge.target, values: values)
                }
            } label: {
                if phase == .submitting {
                    ProgressView()
                } else {
                    Text(challenge.form.fields.isEmpty ? "Continue" : "Submit")
                }
            }
        } else if challenge.hasBrowser {
            #if !os(tvOS)
                FormButton("Continue") {
                    browserSession = VPNBrowserSession(id: challenge.target.challengeID, request: challenge.browser) { result in
                        browserSession = nil
                        perform(.submitting) {
                            try await viewModel.submitBrowserResult(challenge.target, result: result)
                        }
                    }
                }
            #else
                Text("Browser authentication is not supported on tvOS.")
                    .foregroundStyle(.secondary)
            #endif
        } else if !challenge.openURL.isEmpty, let url = URL(string: challenge.openURL) {
            #if !os(tvOS)
                FormLink(destination: url) {
                    Text("Open Auth URL")
                }
            #endif
            FormButton("Open Auth URL as QR Code") {
                showAuthURLQRCode = true
            }
        }
    }

    @ViewBuilder
    private func fieldView(_ field: VPNAuthFormField) -> some View {
        let value = Binding(
            get: { values[field.submissionKey] ?? "" },
            set: { values[field.submissionKey] = $0 }
        )
        switch field.kind {
        case "select":
            FormPicker(field.label, options: field.options.map { FormPickerOption($0.value, $0.label) }, selection: value)
        case "password":
            FormItem(field.label) {
                SecureField(field.label, text: value)
                    .multilineTextAlignment(.trailing)
            }
        default:
            FormItem(field.label) {
                TextField(field.label, text: value)
                    .multilineTextAlignment(.trailing)
                #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                #endif
            }
        }
    }

    private func perform(_ operation: Phase, action: @escaping () async throws -> Void) {
        phase = operation
        Task {
            do {
                try await action()
                if operation == .submitting {
                    phase = .submitted
                }
            } catch {
                phase = .editing
                alert = AlertState(action: operation == .submitting ? "submit authentication response" : "cancel authentication", error: error)
            }
        }
    }
}
