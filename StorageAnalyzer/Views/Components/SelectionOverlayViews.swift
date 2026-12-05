import SwiftUI

/// Floating iOS 15 frosted-glass capsule bar displayed at the bottom when 1 or more items are selected.
struct FloatingSelectionBarView: View {
    let selectedCount: Int
    let formattedTotalSize: String
    let onReviewAndDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Text("\(selectedCount) Selected")
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundColor(.primary)

                Text("•")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.secondary)

                Text(formattedTotalSize)
                    .font(.system(size: 14, weight: .bold).monospacedDigit())
                    .foregroundColor(.primary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)

            Spacer(minLength: 8)

            Button(action: onReviewAndDelete) {
                HStack(spacing: 5) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Review & Delete")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    Capsule()
                        .fill(Color(UIColor.systemRed))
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
                .stroke(Color(UIColor.separator).opacity(0.45), lineWidth: 0.5)
        )
        .shadow(color: Color.black.opacity(0.14), radius: 14, x: 0, y: 6)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }
}

/// Subtle top confirmation banner shown immediately after items are deleted.
struct DeletionToastView: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        Button(action: onDismiss) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Color(UIColor.systemGreen))

                Text(message)
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundColor(.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(Color(UIColor.separator).opacity(0.4), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }
}
