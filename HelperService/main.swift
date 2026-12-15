import Foundation
import Libbox
import Library

prepareCrashSignalHandlers()
NativeCrashReporter.installForCurrentProcess(
    basePath: URL(fileURLWithPath: WorkingDirectoryManager.helperNativeCrashBasePath, isDirectory: true)
)
reinstallCrashSignalHandlers()

let pendingCrashLogs = RootHelperService.readCrashLogFiles()

do {
    try setup(SetupOptions(
        basePath: WorkingDirectoryManager.helperBasePath,
        workingPath: WorkingDirectoryManager.helperWorkingDirectoryPath,
        tempPath: WorkingDirectoryManager.helperTempDirectoryPath,
        crashReportSource: "RootHelper"
    ))
} catch {
    NSLog("setup service error: \(error.localizedDescription)")
}

let service = RootHelperService()
service.pendingCrashLogs = pendingCrashLogs
service.start()
dispatchMain()
