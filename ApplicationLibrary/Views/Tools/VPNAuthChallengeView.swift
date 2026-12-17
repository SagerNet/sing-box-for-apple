import Libbox
import Library
import SwiftUI

@MainActor
struct VPNAuthChallengeView: View {
    let viewModel: VPNStatusViewModel
    let challenge: VPNAuthChallenge

    @State private var values: [String: String]
    @State private var submitting = false
    @Binding var alert: AlertState?
    @State private var showBrowser = false

    init(viewModel: VPNStatusViewModel, challenge: VPNAuthChallenge, alert: Binding<AlertState?>) {
        self.viewModel = viewModel
        self.challenge = challenge
        _alert = alert
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: challenge.form.fields.map { ($0.submissionKey, $0.value) }))
    }

    var body: some View {
        Section("Authentication") {
            if !challenge.banner.isEmpty {
                Text(challenge.banner)
                    .foregroundStyle(.secondary)
                #if !os(tvOS)
                    .textSelection(.enabled)
                #endif
            }
            if !challenge.message.isEmpty {
                Text(challenge.message)
                #if !os(tvOS)
                    .textSelection(.enabled)
                #endif
            }
            if !challenge.username.isEmpty {
                FormTextItem("Username", challenge.username)
            }
            challengeContent
                .disabled(submitting)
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
                submit {
                    try await viewModel.submitForm(challenge.target, values: values)
                }
            } label: {
                if submitting {
                    ProgressView()
                } else {
                    Text(challenge.form.fields.isEmpty ? "Continue" : "Submit")
                }
            }
        } else if challenge.hasBrowser {
            #if !os(tvOS)
                FormButton {
                    showBrowser = true
                } label: {
                    if submitting {
                        ProgressView()
                    } else {
                        Text("Open Auth URL")
                    }
                }
                .platformSheet(isPresented: $showBrowser) {
                    VPNBrowserView(request: challenge.browser) { result in
                        showBrowser = false
                        submit {
                            try await viewModel.submitBrowserResult(challenge.target, result: result)
                        }
                    }
                }
            #else
                Text("Browser authentication is not supported on tvOS.")
                    .foregroundStyle(.secondary)
            #endif
        } else if challenge.hasLinks {
            VPNAuthLinksView(links: challenge.links, alert: $alert) {
                try await viewModel.requestDeviceCode(challenge.target)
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

    private func submit(action: @escaping () async throws -> Void) {
        submitting = true
        Task {
            do {
                try await action()
            } catch {
                submitting = false
                alert = AlertState(action: "submit authentication response", error: error)
            }
        }
    }
}
