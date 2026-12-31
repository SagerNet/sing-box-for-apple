import SwiftUI

struct ProfileUpdateIntervalField: View {
    @Binding var interval: Int32

    private static let minuteUnit = MeasurementFormatter().string(from: UnitDuration.minutes)

    var body: some View {
        FormItem(String(localized: "Auto Update Interval")) {
            HStack(spacing: 4) {
                TextField("Auto Update Interval", text: $interval.stringBinding(), prompt: Text(verbatim: "60"))
                    .multilineTextAlignment(.trailing)
                #if !os(macOS)
                    .keyboardType(.numberPad)
                #endif
                Text(Self.minuteUnit)
                    .foregroundStyle(.secondary)
                    .fixedSize()
            }
        }
    }
}
