import Libbox
import Library
import Perception
import SwiftUI

@MainActor
struct VPNAuthLinksView: View {
    let links: VPNAuthLinks
    @Binding var alert: AlertState?
    let requestDeviceCode: () async throws -> Void
    @State private var requestingDeviceCode = false

    var body: some View {
        ForEach(links.urls, id: \.url) { link in
            VPNAuthURLView(link: link)
        }
        if links.canRequestDeviceCode {
            FormButton {
                requestingDeviceCode = true
            } label: {
                if requestingDeviceCode {
                    ProgressView()
                } else {
                    Label("Request Device Code", systemImage: "qrcode")
                }
            }
            .disabled(requestingDeviceCode)
            .task(id: requestingDeviceCode) {
                guard requestingDeviceCode else { return }
                defer { requestingDeviceCode = false }
                do {
                    try await requestDeviceCode()
                } catch {
                    guard !Task.isCancelled else { return }
                    alert = AlertState(action: "request device code", error: error)
                }
            }
        }
    }
}

@MainActor
private struct VPNAuthURLView: View {
    let link: VPNAuthURL
    @EnvironmentModel private var environments: ExtensionEnvironments
    @State private var showQRCode = false

    var body: some View {
        #if os(tvOS)
            if link.local {
                localOnlyHint
            }
        #else
            WithPerceptionTracking {
                HStack {
                    if link.local, environments.remoteServer != nil {
                        localOnlyHint
                    } else if let url = URL(string: link.url) {
                        FormLink(destination: url) {
                            if link.local {
                                Label("Open Auth URL", systemImage: "arrow.up.forward.app")
                            } else {
                                Text(link.url)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                    Spacer()
                    CopyButton(link.url)
                }
                .buttonStyle(.borderless)
            }
        #endif
        if !link.local {
            if link.code.isEmpty {
                FormButton {
                    showQRCode = true
                } label: {
                    Label("Open Auth URL as QR Code", systemImage: "qrcode")
                }
                .sheet(isPresented: $showQRCode) {
                    URLQRCodeSheet(url: link.url, title: String(localized: "Auth URL"))
                }
            } else {
                ExternalQRCodeView(
                    content: link.url,
                    foregroundColor: .labelColor,
                    backgroundColor: CGColor(gray: 1.0, alpha: 0.0)
                )
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 300)
                .frame(maxWidth: .infinity)
            }
        }
        if !link.code.isEmpty {
            HStack {
                FormTextItem("Code", link.code)
                #if !os(tvOS)
                    CopyButton(link.code)
                #endif
            }
        }
        if link.deadline > 0 {
            let deadline = Date(timeIntervalSince1970: TimeInterval(link.deadline))
            Text("Expires \(deadline.formatted(date: .omitted, time: .standard))")
                .foregroundStyle(.secondary)
        }
    }

    private var localOnlyHint: some View {
        Text("Open the login page on the device running sing-box.")
            .foregroundStyle(.secondary)
    }
}
