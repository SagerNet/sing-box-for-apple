import Foundation
import Libbox

public enum ServiceSetup {
    public static func apply(crashReportSource: String) throws {
        let options = newSetupOptions()
        options.basePath = FilePath.sharedDirectory.relativePath
        options.workingPath = FilePath.workingDirectory.relativePath
        options.tempPath = FilePath.cacheDirectory.relativePath
        options.crashReportSource = crashReportSource
        options.appVersion = Bundle.application.versionNumber
        options.appMarketingVersion = Bundle.application.version
        options.platformMetadata = PlatformMetadata.json()
        try setup(options)
    }
}
