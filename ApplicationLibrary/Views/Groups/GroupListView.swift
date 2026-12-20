import Library
import Perception
import SwiftUI

public struct GroupListView: View {
    enum Space {
        case list, group
    }

    #if os(iOS)
        @Environment(\.tabBottomInset) private var bottomInset
    #endif

    @EnvironmentModel private var environments: ExtensionEnvironments
    @StateModel private var viewModel = GroupListViewModel()

    public init() {}

    public var body: some View {
        WithPerceptionTracking {
            VStack {
                if viewModel.isLoading {
                    Text("Loading...")
                } else {
                    #if os(iOS)
                        ScrollViewReader { proxy in
                            ScrollView {
                                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                                    ForEach(viewModel.groups, id: \.tag) { group in
                                        Section {
                                            GroupContentView(group: group)
                                                .padding(.bottom, 14)
                                        } header: {
                                            GroupHeaderView(group: group, scrollProxy: proxy)
                                                .id(group.tag)
                                        }
                                    }
                                }
                                .padding(16)
                            }
                            .coordinateSpace(name: Space.list)
                            .background(Color(uiColor: .systemGroupedBackground))
                            .safeAreaInset(edge: .bottom, spacing: 0) {
                                if bottomInset > 0 {
                                    Color.clear.frame(height: bottomInset)
                                }
                            }
                        }
                    #elseif os(tvOS)
                        ScrollView {
                            LazyVStack(spacing: 14) {
                                ForEach(viewModel.groups, id: \.tag) { group in
                                    VStack(spacing: 12) {
                                        GroupHeaderView(group: group)
                                            .focusSection()
                                        GroupContentView(group: group)
                                            .focusSection()
                                    }
                                    .padding(16)
                                    .background(.background, in: RoundedRectangle(cornerRadius: 16))
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                        .clipped()
                        .padding(.vertical, 16)
                    #else
                        FormView {
                            ForEach(viewModel.groups, id: \.tag) { group in
                                Section {
                                    LazyVStack(spacing: 0, pinnedViews: group.isExpand ? [.sectionHeaders] : []) {
                                        Section {
                                            GroupContentView(group: group)
                                        } header: {
                                            GroupHeaderView(group: group)
                                                .padding(.bottom, 10)
                                        }
                                    }
                                    .coordinateSpace(name: Space.group)
                                }
                            }
                        }
                        .coordinateSpace(name: Space.list)
                    #endif
                }
            }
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
