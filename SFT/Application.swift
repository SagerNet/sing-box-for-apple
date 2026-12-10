import ApplicationLibrary
import Foundation
import Library
import Perception
import SwiftUI

@main
struct Application: App {
    @UIApplicationDelegateAdaptor private var appDelegate: ApplicationDelegate
    @StateModel private var environments = ExtensionEnvironments()
    @StateModel private var peerStore = TailscaleSSHPeerStore()
    @StateModel private var tailscaleViewModel = TailscaleStatusViewModel()
    @State private var isReady = false

    init() {
        // tvOS 17 observes natively and nothing is wrapped in WithPerceptionTracking here,
        // so the debug check would report every access.
        Perception.isPerceptionCheckingEnabled = false
        ScreenshotLocalization.applyIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            if isReady {
                MainView()
                    .tailscaleStatusSubscription(tailscaleViewModel, environments: environments, peerStore: peerStore)
                    .environmentModel(environments)
                    .environmentModel(peerStore)
                    .environmentModel(tailscaleViewModel)
            } else {
                ProgressView()
                    .task {
                        await appDelegate.setupTask?.value
                        isReady = true
                    }
            }
        }
    }
}
