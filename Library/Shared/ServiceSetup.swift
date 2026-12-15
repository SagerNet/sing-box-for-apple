import Foundation
import Libbox

public extension SetupOptions {
    init(
        basePath: String = FilePath.sharedDirectory.relativePath,
        workingPath: String = FilePath.workingDirectory.relativePath,
        tempPath: String = FilePath.cacheDirectory.relativePath,
        crashReportSource: String,
        platformMetadata: String = PlatformMetadata.json(),
        commandServerListenPort: Int32 = 0,
        commandServerSecret: String = "",
        logMaxLines: Int = 0,
        debug: Bool = false,
        oomKillerEnabled: Bool = false,
        oomKillerDisabled: Bool = false,
        oomMemoryLimit: Int64 = 0,
        powerReportEnabled: Bool = false
    ) {
        self.init(
            basePath: basePath,
            workingPath: workingPath,
            tempPath: tempPath,
            fixAndroidStack: false,
            commandServerListenPort: commandServerListenPort,
            commandServerSecret: commandServerSecret,
            logMaxLines: logMaxLines,
            debug: debug,
            crashReportSource: crashReportSource,
            appVersion: Bundle.application.versionNumber,
            appMarketingVersion: Bundle.application.version,
            oomKillerEnabled: oomKillerEnabled,
            oomKillerDisabled: oomKillerDisabled,
            oomMemoryLimit: oomMemoryLimit,
            powerReportEnabled: powerReportEnabled,
            platformMetadata: platformMetadata
        )
    }
}

public enum ServiceSetup {
    public static func apply(crashReportSource: String) throws {
        try setup(SetupOptions(crashReportSource: crashReportSource))
    }
}
