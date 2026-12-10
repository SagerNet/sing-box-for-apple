#if os(tvOS)

    import DeviceDiscoveryUI
    import Libbox
    import Library
    import Perception
    import SwiftUI

    @MainActor
    public struct ImportProfileView: View {
        @EnvironmentModel private var environments: ExtensionEnvironments
        @Environment(\.dismiss) private var dismiss
        @StateModel private var viewModel = ImportProfileViewModel()

        var onComplete: (() -> Void)?

        public init(onComplete: (() -> Void)? = nil) {
            self.onComplete = onComplete
        }

        public var body: some View {
            VStack(alignment: .center) {
                if !viewModel.selected {
                    Form {
                        Section {
                            EmptyView()
                        } footer: {
                            Text("To import configurations from your iPhone or iPad, make sure sing-box is the **same version** on both devices and **VPN is disabled**.")
                        }

                        DevicePicker(
                            .applicationService(name: "sing-box:profile")
                        ) { endpoint in
                            viewModel.selected = true
                            Task {
                                await viewModel.handleEndpoint(endpoint, environments: environments)
                            }
                        } label: {
                            Text("Select Device")
                        } fallback: {
                            EmptyView()
                        } parameters: {
                            .applicationService
                        }
                    }
                } else if let profiles = viewModel.profiles {
                    Form {
                        Section {
                            EmptyView()
                        } footer: {
                            Text("\(profiles.count) Profiles")
                        }
                        ForEach(profiles, id: \.profileID) { profile in
                            Button(profile.name) {
                                viewModel.isLoading = true
                                Task {
                                    viewModel.selectProfile(profileID: profile.profileID)
                                    viewModel.isLoading = false
                                }
                            }.disabled(viewModel.isLoading || viewModel.isImporting)
                        }
                    }
                } else {
                    Text("Connecting...")
                }
            }
            .focusSection()
            .alert($viewModel.alert)
            .navigationTitle("Import Profile")
            .onChange(of: viewModel.importSucceeded) { newValue in
                guard newValue else {
                    return
                }
                if let onComplete {
                    onComplete()
                } else {
                    dismiss()
                }
            }
        }
    }

#endif
