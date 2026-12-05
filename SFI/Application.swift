import ApplicationLibrary
import Foundation
import Library
import Perception
import SwiftUI

@main
struct Application: App {
    @UIApplicationDelegateAdaptor private var appDelegate: ApplicationDelegate
    @State private var environments = ExtensionEnvironments()
    @State private var peerStore = TailscaleSSHPeerStore()
    @State private var tailscaleViewModel = TailscaleStatusViewModel()
    @State private var taildropSendManager = TaildropSendManager()
    @State private var taildropInbox = TaildropInboxViewModel()

    init() {
        Task { @MainActor in
            await ImportedFontStore.shared.bootstrap()
        }
    }

    var body: some Scene {
        WindowGroup {
            MainView()
                .tailscaleStatusSubscription(tailscaleViewModel, environments: environments, peerStore: peerStore)
                .environmentModel(environments)
                .environmentModel(peerStore)
                .environmentModel(tailscaleViewModel)
                .environmentModel(taildropSendManager)
                .environmentModel(taildropInbox)
        }
    }
}
