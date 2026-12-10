import Libbox
import Library
import Perception
import SwiftUI

@MainActor
public protocol OutboundSelectable: AnyObject {
    var selectedOutbound: String { get set }
    var isRunning: Bool { get }
    func cancel()
}

public struct ToolOutboundSection<VM: OutboundSelectable>: View {
    let profile: ExtensionProfile
    let viewModel: VM

    public var body: some View {
        WithPerceptionTracking {
            Group {
                if profile.status.isConnectedStrict {
                    OutboundPickerLink(viewModel: viewModel)
                }
            }
            .onChangeCompat(of: profile.status) { status in
                if !status.isConnectedStrict {
                    if viewModel.isRunning {
                        viewModel.cancel()
                    }
                    viewModel.selectedOutbound = ""
                }
            }
        }
    }
}

public struct RemoteToolOutboundSection<VM: OutboundSelectable>: View {
    let commandClient: CommandClient
    let viewModel: VM

    public init(commandClient: CommandClient, viewModel: VM) {
        self.commandClient = commandClient
        self.viewModel = viewModel
    }

    public var body: some View {
        WithPerceptionTracking {
            Group {
                if commandClient.isConnected {
                    OutboundPickerLink(viewModel: viewModel)
                }
            }
            .onChangeCompat(of: commandClient.isConnected) { isConnected in
                if !isConnected {
                    if viewModel.isRunning {
                        viewModel.cancel()
                    }
                    viewModel.selectedOutbound = ""
                }
            }
        }
    }
}

private struct OutboundPickerLink<VM: OutboundSelectable>: View {
    let viewModel: VM

    var body: some View {
        WithPerceptionTracking {
            FormNavigationLink {
                OutboundPickerView(selectedOutbound: viewModel.selectedOutbound, onSelect: { outbound in
                    viewModel.selectedOutbound = outbound
                })
            } label: {
                HStack {
                    Text("Outbound")
                    Spacer()
                    Text(viewModel.selectedOutbound.isEmpty ? String(localized: "Default") : viewModel.selectedOutbound)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }
}

@MainActor
public struct OutboundPickerView: View {
    let selectedOutbound: String
    let onSelect: (String) -> Void
    @StateModel private var commandClient = CommandClient(.outbounds)
    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss

    private var outbounds: [OutboundGroupItem] {
        (commandClient.outbounds ?? []).map { OutboundGroupItem($0) }
    }

    private var filteredOutbounds: [OutboundGroupItem] {
        if searchText.isEmpty {
            return outbounds
        }
        return outbounds.filter { $0.tag.localizedCaseInsensitiveContains(searchText) }
    }

    public var body: some View {
        WithPerceptionTracking {
            List {
                Button {
                    onSelect("")
                    dismiss()
                } label: {
                    HStack {
                        Text("Default")
                            .foregroundStyle(.foreground)
                        Spacer()
                        if selectedOutbound.isEmpty {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                #if os(macOS)
                .buttonStyle(.plain)
                #endif
                ForEach(filteredOutbounds, id: \.tag) { item in
                    Button {
                        onSelect(item.tag)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.tag)
                                    .foregroundStyle(.foreground)
                                    .lineLimit(1)
                                HStack {
                                    Text(item.displayType)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Spacer(minLength: 0)
                                    if item.urlTestDelay > 0 {
                                        Text(item.delayString)
                                            .font(.caption)
                                            .foregroundColor(item.delayColor)
                                    }
                                }
                            }
                            if selectedOutbound == item.tag {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    #if os(macOS)
                    .buttonStyle(.plain)
                    #endif
                }
            }
            #if os(iOS)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
            #else
            .searchable(text: $searchText)
            #endif
            .navigationTitle("Outbound")
            .onAppear {
                commandClient.connect()
            }
            .onDisappear {
                commandClient.disconnect()
            }
        }
    }
}
