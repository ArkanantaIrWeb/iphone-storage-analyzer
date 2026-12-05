import SwiftUI

/// Modal review basket listing all selected items sorted largest-first before native PhotoKit deletion.
struct ReviewBasketSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: GalleryViewModel

    @State private var basketItems: [MediaItem]

    private let thumbnailSize = CGSize(width: 52, height: 52)

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    init(viewModel: GalleryViewModel) {
        self.viewModel = viewModel
        _basketItems = State(initialValue: viewModel.selectedItemsSortedBySize)
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                if basketItems.isEmpty {
                    emptyBasketView
                } else {
                    basketList
                }

                bottomDeleteFooter
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Review & Delete")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    if viewModel.selectedCount > 0 {
                        Button("Clear All") {
                            viewModel.clearSelection()
                        }
                        .foregroundColor(Color(UIColor.systemBlue))
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var basketList: some View {
        List {
            Section {
                ForEach(basketItems) { item in
                    let isChecked = viewModel.isSelected(item)
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                            viewModel.toggleSelection(for: item)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 22))
                                .foregroundColor(
                                    isChecked ? Color(UIColor.systemBlue) : Color(UIColor.tertiaryLabel)
                                )

                            MediaThumbnailView(
                                item: item,
                                targetSize: thumbnailSize,
                                cornerRadius: 8,
                                loadThumbnail: viewModel.loadThumbnail,
                                cancelRequest: viewModel.cancelThumbnailRequest
                            )
                            .frame(width: thumbnailSize.width, height: thumbnailSize.height)
                            .opacity(isChecked ? 1.0 : 0.45)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Label(item.kind.displayName, systemImage: item.kind.systemImageName)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(isChecked ? .primary : .secondary)
                                        .lineLimit(1)

                                    Spacer()

                                    Text(item.formattedFileSize)
                                        .font(.system(size: 15, weight: .bold).monospacedDigit())
                                        .foregroundColor(isChecked ? .primary : .secondary)
                                }

                                HStack(spacing: 6) {
                                    if let date = item.creationDate {
                                        Text(Self.dateFormatter.string(from: date))
                                            .font(.system(size: 12))
                                            .foregroundColor(.secondary)
                                    }

                                    if let duration = item.formattedDuration {
                                        Text("· \(duration)")
                                            .font(.system(size: 12).monospacedDigit())
                                            .foregroundColor(.secondary)
                                    } else if !item.formattedDimensions.isEmpty {
                                        Text("· \(item.formattedDimensions)")
                                            .font(.system(size: 12).monospacedDigit())
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Sorted by Size · Uncheck items to keep")
            } footer: {
                Text("Deleted photos and videos are moved to Recently Deleted in the Photos app for 30 days.")
            }
        }
        .listStyle(.insetGrouped)
    }

    private var emptyBasketView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "checkmark.circle")
                .font(.system(size: 36, weight: .light))
                .foregroundColor(.secondary)
            Text("No Items Selected")
                .font(.system(size: 17, weight: .semibold))
            Text("Select items from your library to review them for deletion.")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
        }
    }

    private var bottomDeleteFooter: some View {
        VStack(spacing: 8) {
            Button {
                Task {
                    let success = await viewModel.deleteSelectedItems()
                    if success {
                        dismiss()
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    if viewModel.isDeletingSelection {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 15, weight: .semibold))
                    }

                    Text(deleteButtonTitle)
                        .font(.system(size: 16, weight: .semibold).monospacedDigit())
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            viewModel.selectedCount > 0
                                ? Color(UIColor.systemRed)
                                : Color(UIColor.systemGray3)
                        )
                )
            }
            .buttonStyle(.plain)
            .disabled(viewModel.selectedCount == 0 || viewModel.isDeletingSelection)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(Color(UIColor.secondarySystemGroupedBackground))
        .overlay(Divider(), alignment: .top)
    }

    private var deleteButtonTitle: String {
        guard viewModel.selectedCount > 0 else {
            return "Select Items to Delete"
        }
        let noun = viewModel.selectedCount == 1 ? "Item" : "Items"
        return "Delete \(viewModel.selectedCount) \(noun) (Free \(viewModel.formattedSelectedSize))"
    }
}
