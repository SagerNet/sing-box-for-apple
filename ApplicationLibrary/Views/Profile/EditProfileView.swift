import Libbox
import Library
import Perception
import SwiftUI

@MainActor
public struct EditProfileView: View {
    @EnvironmentModel private var environments: ExtensionEnvironments
    @Environment(\.dismiss) private var dismiss
    @EnvironmentModel private var profile: Profile
    @StateModel private var viewModel = EditProfileViewModel()

    public init() {}

    public var body: some View {
        WithPerceptionTracking {
            #if os(macOS)
                macOSBody
            #else
                iOSBody
            #endif
        }
    }

    private var formContent: some View {
        @Bindable var profile = profile
        return FormView {
            Section {
                FormItem(String(localized: "Name")) {
                    TextField("Name", text: $profile.name, prompt: Text("Required"))
                        .multilineTextAlignment(.trailing)
                }
                Picker(selection: $profile.type) {
                    Text("Local").tag(ProfileType.local)
                    Text("iCloud").tag(ProfileType.icloud)
                    Text("Remote").tag(ProfileType.remote)
                } label: {
                    Text("Type")
                }
                .disabled(true)
                if profile.type == .icloud {
                    FormItem(String(localized: "Path")) {
                        TextField("Path", text: $profile.path, prompt: Text("Required"))
                            .multilineTextAlignment(.trailing)
                    }
                } else if profile.type == .remote {
                    FormItem(String(localized: "URL")) {
                        TextField("URL", text: $profile.remoteURL.unwrapped(""), prompt: Text("Required"))
                            .multilineTextAlignment(.trailing)
                        #if !os(macOS)
                            .keyboardType(.URL)
                        #endif
                    }
                    Toggle("Auto Update", isOn: $profile.autoUpdate)
                    ProfileUpdateIntervalField(interval: $profile.autoUpdateInterval)
                }
            } footer: {
                if profile.type == .icloud {
                    let fileName = profile.path.isEmpty ? String(localized: "FileName") : profile.path
                    Text("File will be located at iCloud Drive/sing-box/\(fileName)")
                }
            }
            if profile.type == .remote {
                Section("Status") {
                    FormTextItem("Last Updated", profile.lastUpdated!.relativeFormat)
                }
            }

            #if os(iOS) || os(tvOS)
                ProfileActionToolbar(profile: profile, viewModel: viewModel)
            #endif
        }
        .onChangeCompat(of: profile.name) {
            viewModel.markAsChanged()
        }
        .onChangeCompat(of: profile.remoteURL) {
            viewModel.markAsChanged()
        }
        .onChangeCompat(of: profile.autoUpdate) {
            viewModel.markAsChanged()
        }
        .onChangeCompat(of: profile.autoUpdateInterval) {
            viewModel.markAsChanged()
        }
    }

    #if os(macOS)
        private var macOSBody: some View {
            VStack(alignment: .leading, spacing: 0) {
                Text("Edit Profile")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 12)

                formContent
            }
            .safeAreaInset(edge: .bottom) {
                ProfileActionToolbar(profile: profile, viewModel: viewModel)
            }
            .disabled(viewModel.isLoading)
            .alert($viewModel.alert)
        }
    #else
        private var iOSBody: some View {
            formContent
                .disabled(viewModel.isLoading)
            #if os(iOS)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("Save") {
                            viewModel.isLoading = true
                            Task {
                                await viewModel.saveProfile(profile, environments: environments)
                            }
                        }.disabled(!viewModel.isChanged)
                    }
                }
            #elseif os(tvOS)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        TVToolbarButton(title: String(localized: "Save"), isEnabled: viewModel.isChanged) {
                            viewModel.isLoading = true
                            Task {
                                await viewModel.saveProfile(profile, environments: environments)
                            }
                        }
                    }
                }
            #endif
                .alert($viewModel.alert)
                .navigationTitle("Edit Profile")
        }
    #endif
}
