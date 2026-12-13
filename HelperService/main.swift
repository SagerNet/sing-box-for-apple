import Foundation
import Libbox
import Library

prepareCrashSignalHandlers()
NativeCrashReporter.installForCurrentProcess(
    basePath: URL(fileURLWithPath: WorkingDirectoryManager.helperNativeCrashBasePath, isDirectory: true)
)
reinstallCrashSignalHandlers()

let pendingCrashLogs = RootHelperService.readCrashLogFiles()

let setupOptions = newSetupOptions()
setupOptions.basePath = WorkingDirectoryManager.helperBasePath
setupOptions.workingPath = WorkingDirectoryManager.helperWorkingDirectoryPath
setupOptions.tempPath = WorkingDirectoryManager.helperTempDirectoryPath
setupOptions.crashReportSource = "RootHelper"
setupOptions.appVersion = Bundle.application.versionNumber
setupOptions.appMarketingVersion = Bundle.application.version
setupOptions.platformMetadata = PlatformMetadata.json()
do {
    try setup(setupOptions)
} catch {
    NSLog("setup service error: \(error.localizedDescription)")
}

let service = RootHelperService()
service.pendingCrashLogs = pendingCrashLogs
service.start()
dispatchMain()
