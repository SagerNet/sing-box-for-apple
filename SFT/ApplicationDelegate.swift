import ApplicationLibrary
import Foundation
import Libbox
import Library
import UIKit

@MainActor
class ApplicationDelegate: NSObject, UIApplicationDelegate {
    /// SwiftUI does not invalidate the App body when a delegate published through
    /// UIApplicationDelegateAdaptor sends objectWillChange, so readiness is awaited
    /// instead of observed.
    private(set) var setupTask: Task<Void, Never>?

    func application(_: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        prepareCrashSignalHandlers()
        NativeCrashReporter.installForCurrentProcess()
        reinstallCrashSignalHandlers()
        HangWatchdog.installForCurrentProcess()
        NSLog("Here I stand")
        setupTask = Task {
            await setupService()
        }
        Task {
            do {
                try await ProfileUpdateTask.configure()
            } catch {
                NSLog("setup profile update task error: \(error.localizedDescription)")
            }
        }
        return true
    }

    private func setupService() async {
        let options = newSetupOptions()
        options.basePath = FilePath.sharedDirectory.relativePath
        options.workingPath = FilePath.workingDirectory.relativePath
        options.tempPath = FilePath.cacheDirectory.relativePath
        var port = await SharedPreferences.commandServerPort.get()
        var secret = await SharedPreferences.commandServerSecret.get()
        if port == 0 || secret.isEmpty {
            (port, secret) = await BlockingIO.run {
                let port: Int32
                do {
                    port = try availablePort(7990)
                } catch {
                    port = 7990
                    NSLog("Failed to get available port for control server: \(error.localizedDescription)")
                }
                return (port, randomHex(16))
            }
            await SharedPreferences.commandServerPort.set(port)
            await SharedPreferences.commandServerSecret.set(secret)
        }
        options.commandServerListenPort = port
        options.commandServerSecret = secret
        options.crashReportSource = "Application"
        options.appVersion = Bundle.application.versionNumber
        options.appMarketingVersion = Bundle.application.version
        options.platformMetadata = PlatformMetadata.json()
        await BlockingIO.run {
            do {
                try Libbox.setup(options)
            } catch {
                NSLog("setup service error: \(error.localizedDescription)")
            }
            do {
                try ApplicationLocale.apply()
            } catch {
                NSLog("failed to set locale: \(error)")
            }
        }
    }
}
