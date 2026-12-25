import SwiftUI

struct DashboardCardGrid<Content: View>: View {
    let cards: [DashboardCard]
    @ViewBuilder let content: (DashboardCard) -> Content

    #if os(iOS)
        @Environment(\.tabBottomInset) private var bottomInset
    #endif

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ForEach(DashboardCard.groupIntoRows(cards), id: \.first) { row in
                    HStack(spacing: 16) {
                        ForEach(row) { card in
                            #if os(macOS)
                                GroupBox {
                                    content(card)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(10)
                                }
                                .frame(maxWidth: .infinity)
                            #else
                                content(card)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                #if os(tvOS)
                                    .padding(EdgeInsets(top: 20, leading: 26, bottom: 20, trailing: 26))
                                #else
                                    .padding(16)
                                #endif
                                    .background(FormCardBackground())
                            #endif
                        }
                    }
                }
            }
            #if os(macOS)
            .padding(20)
            #else
            .padding()
            #endif
            #if os(iOS)
            .environment(\.tabBottomInset, 0)
            #endif
        }
        #if os(iOS)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if bottomInset > 0 {
                Color.clear.frame(height: bottomInset)
            }
        }
        #elseif os(tvOS)
        .focusSection()
        #endif
    }
}
