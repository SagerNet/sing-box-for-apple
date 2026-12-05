import Library
import Perception
import SwiftUI

public struct GroupListView: View {
    @EnvironmentModel private var environments: ExtensionEnvironments
    @State private var viewModel = GroupListViewModel()

    public init() {}
    public var body: some View {
        WithPerceptionTracking {
            @Bindable var viewModel = viewModel
            VStack {
                if viewModel.isLoading {
                    Text("Loading...")
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                            ForEach(viewModel.groups, id: \.tag) { group in
                                if group.isExpand {
                                    Section {
                                        GroupContentView(group: group)
                                            .padding(.bottom, 14)
                                    } header: {
                                        GroupHeaderView(group: group)
                                    }
                                } else {
                                    GroupHeaderView(group: group)
                                    GroupContentView(group: group)
                                        .padding(.bottom, 14)
                                }
                            }
                        }.padding(16)
                    }
                }
            }
            #if os(iOS)
            .background(Color(uiColor: .systemGroupedBackground))
            #endif
            .environmentModel(viewModel)
            .alert($viewModel.alert)
            .onAppear {
                viewModel.connect()
            }
            .task {
                for await groups in Perceptions({ environments.commandClient.groups }) {
                    viewModel.setGroups(groups)
                }
            }
        }
    }
}
