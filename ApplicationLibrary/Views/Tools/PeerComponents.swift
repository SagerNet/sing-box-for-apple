import SwiftUI

@MainActor
struct PeerAddressRow: View {
    let address: String
    let label: String

    init(_ address: String, label: String) {
        self.address = address
        self.label = label
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(address)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            #if !os(tvOS)
                CopyButton(address)
            #endif
        }
    }
}

struct PeerBadge: Identifiable {
    let id: String
    let text: LocalizedStringKey
    let color: Color
}

@MainActor
struct PeerBadgesView: View {
    let badges: [PeerBadge]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(badges) { badge in
                Text(badge.text)
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(badge.color, in: Capsule())
            }
        }
    }
}

@MainActor
struct PingChartView: View {
    let latencyHistory: [CGFloat]
    let isDirect: Bool

    #if os(tvOS)
        private let chartHeight: CGFloat = 160
        private let labelWidth: CGFloat = 80
    #else
        private let chartHeight: CGFloat = 80
        private let labelWidth: CGFloat = 50
    #endif

    var body: some View {
        HStack(alignment: .center) {
            TrafficLineChart(
                data: latencyHistory,
                lineColor: isDirect ? .green : .blue,
                chartHeight: chartHeight
            )
            VStack(alignment: .trailing, spacing: 0) {
                let maxMs = max(Int((latencyHistory.max() ?? 1) * 1.2), 1)
                Text(verbatim: "\(maxMs)ms")
                Spacer()
                Text(verbatim: "\(maxMs * 2 / 3)ms")
                Spacer()
                Text(verbatim: "\(maxMs / 3)ms")
                Spacer()
                Text(verbatim: "0ms")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(width: labelWidth)
        }
        .frame(height: chartHeight)
        #if os(tvOS)
            .padding(.vertical, 8)
        #endif
    }
}
