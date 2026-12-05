import Library
import Perception
import SwiftUI

@MainActor
@Perceptible
final class SettingViewModel: BaseViewModel {
    var taiwanFlagAvailable = false

    override init() {
        super.init()
        isLoading = true
    }

    nonisolated func checkTaiwanFlagAvailability() async {
        let available: Bool
        if Variant.screenshotMode {
            available = true
        } else {
            available = !DeviceCensorship.isChinaDevice()
        }
        await MainActor.run {
            taiwanFlagAvailable = available
            isLoading = false
        }
    }
}
