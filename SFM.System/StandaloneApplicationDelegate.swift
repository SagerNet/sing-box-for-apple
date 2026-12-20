import AppKit
import ApplicationLibrary
import Foundation
import Libbox
import Library
import MacLibrary

class StandaloneApplicationDelegate: ApplicationDelegate {
    func applicationWillFinishLaunching(_: Notification) {
        Variant.useSystemExtension = true
        LibboxSetXPCDialer(CommandXPCDialer.shared)
        SystemExtension.shared.refresh()
        Task {
            await HelperServiceManager.updateRootHelperIfNeeded()
            UserServiceEndpointPublisher.shared.start()
        }
    }

    func applicationDidBecomeActive(_: Foundation.Notification) {
        SystemExtension.shared.refresh()
    }
}
