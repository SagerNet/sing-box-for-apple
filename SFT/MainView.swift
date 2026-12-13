import ApplicationLibrary
import Foundation
import Libbox
import Library
import SwiftUI

struct MainView: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentModel private var environments: ExtensionEnvironments
    @State private var selection: NavigationPage = {
        if Variant.screenshotMode,
           let pageValue = Foundation.ProcessInfo.processInfo.environment["SCREENSHOT_PAGE"],
           let page = NavigationPage(snapshotValue: pageValue)
        {
            return page
        }
        return .dashboard
    }()

    @State private var importProfile: ProfileContent?
    @State private var importRemoteProfile: ImportRemoteProfile?

    var body: some View {
        NavigationStackCompat {
            TabView(selection: $selection) {
                ForEach(NavigationPage.allCases, id: \.self) { page in
                    page.contentView
                        .focusSection()
                        .tag(page)
                        .tabItem {
                            if page == .tools, environments.totalUnreadReportCount > 0 {
                                Label {
                                    Text(verbatim: "\(page.title) (\(environments.totalUnreadReportCount))")
                                } icon: {
                                    Image(systemName: "terminal.fill")
                                }
                            } else {
                                page.label
                            }
                        }
                }
            }
        }
        .onAppear {
            if Variant.screenshotMode,
               let pageValue = Foundation.ProcessInfo.processInfo.environment["SCREENSHOT_PAGE"],
               let page = NavigationPage(snapshotValue: pageValue)
            {
                selection = page
            }
            environments.postReload()
        }
        .onChangeCompat(of: scenePhase) { newValue in
            if newValue == .active {
                environments.postReload()
            }
        }
        .onChangeCompat(of: selection) { newValue in
            if newValue == .logs {
                environments.connect()
            }
        }
        .globalChecks()
        .environment(\.selection, $selection)
        .environment(\.importProfile, $importProfile)
        .environment(\.importRemoteProfile, $importRemoteProfile)
    }
}
