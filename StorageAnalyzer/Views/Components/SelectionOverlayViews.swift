import SwiftUI

/// Floating iOS 15 frosted-glass capsule bar displayed above the tab bar when 1 or more items are selected.
struct FloatingSelectionBarView: View {
    let selectedCount: Int
    let formattedTotalSize: String
    let onReview: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Text(L10n.format("selection.selected_count", selectedCount))
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(.primary)

                Text("•")
                    .font(.subheadline.bold())
                    .foregroundStyle(.secondary)

                Text(formattedTotalSize)
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(.primary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)

            Spacer(minLength: 8)

            Button(action: onReview) {
                Text(L10n.tr("selection.review"))
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(Color.red)
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.10), radius: 10, x: 0, y: 4)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }
}

/// Subtle top confirmation banner shown immediately after items are deleted, with optional share CTA > 50 MB.
struct DeletionToastView: View {
    let message: String
    let canShare: Bool
    let onShare: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onDismiss) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(.green)

                    Text(message)
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)

            if canShare {
                Button(action: onShare) {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.caption.bold())
                        Text(L10n.tr("action.share"))
                            .font(.caption.bold())
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.blue))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.tr("action.share_achievement"))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(Color(UIColor.separator).opacity(0.35), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.10), radius: 8, x: 0, y: 3)
        .padding(.top, 8)
    }
}

/// Shared floating selection bar, deletion toast, review sheet, and deletion error alert
/// so persistent multi-selection works seamlessly inside every tab.
struct SelectionChromeModifier: ViewModifier {
    @ObservedObject var viewModel: GalleryViewModel
    let showsFloatingBar: Bool
    @State private var isShowingReviewSheet = false
    @State private var sharePayload: ShareAchievementPayload?

    func body(content: Content) -> some View {
        ZStack {
            content

            if let toastMessage = viewModel.freedToastMessage {
                VStack {
                    DeletionToastView(
                        message: toastMessage,
                        canShare: viewModel.canShareLastAchievement,
                        onShare: {
                            sharePayload = ShareAchievementPayload(
                                formattedSize: viewModel.formattedLastFreedSize
                            )
                        },
                        onDismiss: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                viewModel.dismissFreedToast()
                            }
                        }
                    )
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(2)
            }

            if showsFloatingBar && viewModel.selectedCount > 0 {
                VStack {
                    Spacer()
                    FloatingSelectionBarView(
                        selectedCount: viewModel.selectedCount,
                        formattedTotalSize: viewModel.formattedSelectedSize,
                        onReview: {
                            isShowingReviewSheet = true
                        }
                    )
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(1)
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: viewModel.selectedCount > 0)
        .animation(.spring(response: 0.32, dampingFraction: 0.86), value: viewModel.freedToastMessage)
        .sheet(isPresented: $isShowingReviewSheet) {
            ReviewBasketSheetView(viewModel: viewModel)
        }
        .sheet(item: $sharePayload) { payload in
            ActivityShareSheet(items: payload.activityItems)
        }
        .alert(
            L10n.tr("alert.delete_failed"),
            isPresented: Binding(
                get: { viewModel.deletionErrorMessage != nil },
                set: { if !$0 { viewModel.deletionErrorMessage = nil } }
            )
        ) {
            Button(L10n.tr("action.ok"), role: .cancel) {
                viewModel.deletionErrorMessage = nil
            }
        } message: {
            Text(viewModel.deletionErrorMessage ?? "")
        }
    }
}

extension View {
    func selectionFloatingChrome(
        viewModel: GalleryViewModel,
        showsFloatingBar: Bool = true
    ) -> some View {
        modifier(SelectionChromeModifier(viewModel: viewModel, showsFloatingBar: showsFloatingBar))
    }
}
