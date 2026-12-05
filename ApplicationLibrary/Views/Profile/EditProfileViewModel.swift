import Libbox
import Library
import Perception
import SwiftUI

@MainActor
@Perceptible
public final class EditProfileViewModel: BaseViewModel {
    public var isChanged = false
    public var shareLinkPresented = false
    public var shareLinkText: String?

    public func markAsChanged() {
        isChanged = true
    }

    public func updateProfile(_ profile: Profile, environments: ExtensionEnvironments) async {
        defer {
            isLoading = false
        }
        do {
            try await Task.sleep(nanoseconds: UInt64(100 * Double(NSEC_PER_MSEC)))
            try await profile.updateRemoteProfile()
            environments.profileUpdate.send()
        } catch {
            alert = AlertState(action: "update remote profile", error: error)
        }
    }

    public func deleteProfile(_ profile: Profile, environments: ExtensionEnvironments, dismiss: DismissAction) async {
        do {
            try await ProfileManager.delete(profile)
        } catch {
            alert = AlertState(action: "delete profile", error: error)
            return
        }
        environments.profileUpdate.send()
        dismiss()
    }

    public func saveProfile(_ profile: Profile, environments: ExtensionEnvironments) async {
        do {
            _ = try await ProfileManager.update(profile)
            try await ProfileUpdateTask.configure()
            try await profile.onProfileUpdated()
        } catch {
            alert = AlertState(action: "save profile", error: error)
            return
        }
        isChanged = false
        isLoading = false
        environments.profileUpdate.send()
    }
}
