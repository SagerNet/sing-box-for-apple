import Foundation
import Library
import Perception
import SwiftUI

@MainActor
public struct EditProfileContentView: View {
    public struct Context: Codable, Hashable {
        public let profileID: Int64
        public let readOnly: Bool
    }

    private let readOnly: Bool
    @StateModel private var viewModel: EditProfileContentViewModel

    public init(_ context: Context?) {
        readOnly = context?.readOnly == true
        _viewModel = StateModel(wrappedValue: EditProfileContentViewModel(profileID: context?.profileID))
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.profileEditor) private var profileEditor

    public var body: some View {
        WithPerceptionTracking {
            Group {
                if viewModel.isLoading {
                    ProgressView().onAppear {
                        Task {
                            await viewModel.loadContent()
                        }
                    }
                } else if viewModel.profile != nil {
                    loadedContent
                        .onChangeCompat(of: viewModel.profileContent) {
                            viewModel.markAsChanged()
                        }
                } else {
                    Color.clear
                }
            }
            .alert($viewModel.alert)
            .navigationTitle(navigationTitle)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }

    private var navigationTitle: String {
        if readOnly {
            return String(localized: "View Content")
        } else {
            return String(localized: "Edit Content")
        }
    }

    private var loadedContent: some View {
        editorView
            .toolbar {
                #if os(macOS)
                    ToolbarItemGroup(placement: .navigation) {
                        if !readOnly {
                            Button {
                                Task {
                                    await viewModel.saveContent()
                                }
                            } label: {
                                Label("Save", image: "save")
                            }
                            .disabled(!viewModel.isChanged)
                        } else {
                            Button {
                                NSPasteboard.general.setString(viewModel.profileContent, forType: .fileContents)
                            } label: {
                                Label("Copy", systemImage: "clipboard.fill")
                            }
                        }
                    }
                #elseif os(iOS)
                    ToolbarItem(placement: .navigationBarTrailing) {
                        if !readOnly {
                            Button("Save") {
                                Task {
                                    await viewModel.saveContent()
                                }
                            }.disabled(!viewModel.isChanged)
                        } else {
                            Button("Copy") {
                                UIPasteboard.general.string = viewModel.profileContent
                            }
                        }
                    }
                #elseif os(tvOS)
                    ToolbarItem(placement: .navigationBarTrailing) {
                        if !readOnly {
                            TVToolbarButton(title: String(localized: "Save"), isEnabled: viewModel.isChanged) {
                                Task {
                                    await viewModel.saveContent()
                                }
                            }
                        }
                    }
                #endif
            }
    }

    @ViewBuilder
    private var editorView: some View {
        if let profileEditor {
            profileEditor(
                readOnly ? .constant(viewModel.profileContent) : $viewModel.profileContent,
                !readOnly
            )
            #if os(macOS)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #endif
        } else {
            defaultEditorView
        }
    }

    @ViewBuilder
    private var defaultEditorView: some View {
        #if os(tvOS)
            ScrollView {
                TextField(text: readOnly ? .constant(viewModel.profileContent) : $viewModel.profileContent, axis: .vertical) {}
                    .lineLimit(1000)
                    .font(Font.system(.caption2, design: .monospaced))
                    .autocorrectionDisabled(true)
                    .disabled(readOnly)
            }
        #else
            Group {
                if readOnly {
                    TextEditor(text: .constant(viewModel.profileContent))
                } else {
                    TextEditor(text: $viewModel.profileContent)
                }
            }
            .font(Font.system(.caption2, design: .monospaced))
            .autocorrectionDisabled(true)
            #if os(macOS)
                .textContentType(.init(rawValue: ""))
                .padding()
            #endif
        #endif
    }
}
