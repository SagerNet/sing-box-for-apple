import Library
import Perception
import SwiftUI

enum GroupsLayout {
    #if os(tvOS)
        static let dotSize: CGFloat = 33
        static let dotSpacing: CGFloat = 12
        static let dotCornerRadius: CGFloat = 12
        static let selectedDotSize: CGFloat = 12
        static let itemMinWidth: CGFloat = 320
    #else
        static let dotSize: CGFloat = 11
        static let dotSpacing: CGFloat = 4
        static let dotCornerRadius: CGFloat = 4
        static let selectedDotSize: CGFloat = 4
        static let itemMinWidth: CGFloat = 170
    #endif
}

@MainActor
public struct GroupHeaderView: View {
    @EnvironmentModel private var listViewModel: GroupListViewModel

    private let group: OutboundGroup

    public init(group: OutboundGroup) {
        self.group = group
    }

    private var isTesting: Bool {
        listViewModel.testingGroups.contains(group.tag)
    }

    public var body: some View {
        WithPerceptionTracking {
            HStack(spacing: 8) {
                Text(group.tag)
                    .font(.headline)
                Text(group.displayType)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text(verbatim: "\(group.items.count)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(EdgeInsets(top: 2, leading: 8, bottom: 2, trailing: 8))
                    .background(Color.urlTestNeutral)
                    .clipShape(Capsule())
                HStack(spacing: 12) {
                    Button {
                        listViewModel.performGroupURLTest(group.tag)
                    } label: {
                        Group {
                            if isTesting {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "bolt.fill")
                            }
                        }
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                    }
                    .disabled(isTesting)
                    #if os(macOS) || os(tvOS)
                        .buttonStyle(.plain)
                    #else
                        .buttonStyle(.borderless)
                    #endif
                    Button {
                        listViewModel.toggleExpand(groupTag: group.tag)
                    } label: {
                        Image(systemName: group.isExpand ? "chevron.up" : "chevron.down")
                            .frame(minWidth: 28, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    #if os(macOS) || os(tvOS)
                    .buttonStyle(.plain)
                    #else
                    .buttonStyle(.borderless)
                    #endif
                }
                .padding(.leading, 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            #if !os(tvOS)
                .contentShape(Rectangle())
                .onTapGesture {
                    listViewModel.toggleExpand(groupTag: group.tag)
                }
            #endif
        }
    }
}

@MainActor
public struct GroupContentView: View {
    @EnvironmentModel private var listViewModel: GroupListViewModel

    private let group: OutboundGroup

    @State private var contentWidth: CGFloat = 0

    public init(group: OutboundGroup) {
        self.group = group
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if group.isExpand {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: GroupsLayout.itemMinWidth), spacing: 10)], spacing: 10) {
                    ForEach(group.items, id: \.tag) { item in
                        GroupItemView(
                            groupTag: group.tag,
                            selectable: group.selectable,
                            isSelected: group.selected == item.tag,
                            item: item
                        )
                    }
                }
                .mask {
                    GeometryReader { geometry in
                        let headerHeight = geometry.frame(in: .named(GroupListView.Space.group)).minY
                        let top = geometry.frame(in: .named(GroupListView.Space.list)).minY
                        Rectangle().offset(y: max(0, headerHeight - top))
                    }
                }
            } else {
                dotGrid
                #if !os(tvOS)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        listViewModel.toggleExpand(groupTag: group.tag)
                    }
                #endif
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dotGrid: some View {
        let columns = max(1, Int((contentWidth + GroupsLayout.dotSpacing) / (GroupsLayout.dotSize + GroupsLayout.dotSpacing)))
        let horizontalSpacing: CGFloat
        if columns > 1 {
            horizontalSpacing = ((contentWidth - CGFloat(columns) * GroupsLayout.dotSize) / CGFloat(columns - 1)).rounded(.down)
        } else {
            horizontalSpacing = 0
        }
        let rows = (group.items.count + columns - 1) / columns
        let height = CGFloat(rows) * GroupsLayout.dotSize + CGFloat(max(0, rows - 1)) * GroupsLayout.dotSpacing
        return Canvas { context, _ in
            for (index, item) in group.items.enumerated() {
                let x = CGFloat(index % columns) * (GroupsLayout.dotSize + horizontalSpacing)
                let y = CGFloat(index / columns) * (GroupsLayout.dotSize + GroupsLayout.dotSpacing)
                let rect = CGRect(x: x, y: y, width: GroupsLayout.dotSize, height: GroupsLayout.dotSize)
                context.fill(
                    Path(roundedRect: rect, cornerRadius: GroupsLayout.dotCornerRadius),
                    with: .color(item.delayColor)
                )
                if item.tag == group.selected {
                    let inset = (GroupsLayout.dotSize - GroupsLayout.selectedDotSize) / 2
                    context.fill(
                        Path(ellipseIn: rect.insetBy(dx: inset, dy: inset)),
                        with: .color(.white)
                    )
                }
            }
        }
        .frame(height: contentWidth > 0 ? height : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onAppear {
                        contentWidth = geometry.size.width
                    }
                    .onChangeCompat(of: geometry.size.width) { newValue in
                        contentWidth = newValue
                    }
            }
        }
    }
}
