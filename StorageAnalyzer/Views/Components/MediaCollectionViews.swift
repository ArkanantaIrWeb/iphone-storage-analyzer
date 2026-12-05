import Photos
import SwiftUI

/// Sticky section header used in `By Month` and `By Day` modes with item count, size total, and Select/Deselect All.
struct MediaSectionHeaderView: View {
    let section: MediaSection
    let showSelectAll: Bool
    let isAllSelected: Bool
    let onToggleSelectAll: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(section.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.primary)

                HStack(spacing: 4) {
                    Text("\(section.items.count) \(section.items.count == 1 ? "item" : "items")")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                    Text("·")
                    Text(section.formattedTotalSize)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
                .foregroundColor(.secondary)
            }

            Spacer()

            if showSelectAll {
                Button(action: onToggleSelectAll) {
                    Text(isAllSelected ? "Deselect All" : "Select All")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(Color(UIColor.systemBlue))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(UIColor.systemGroupedBackground).opacity(0.96))
    }
}

/// Square 3-column grid cell with a bottom-right dark translucent size pill badge,
/// bottom-left quick expand icon, and long-press preview support.
struct MediaGridCellView: View {
    let item: MediaItem
    let isSelected: Bool
    let isSelectionMode: Bool
    let targetSize: CGSize
    let loadThumbnail: (MediaItem, CGSize, @escaping (UIImage?, Bool) -> Void) -> PHImageRequestID
    let cancelRequest: (PHImageRequestID) -> Void
    let onTap: () -> Void
    let onPreview: () -> Void

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(
                MediaThumbnailView(
                    item: item,
                    targetSize: targetSize,
                    cornerRadius: isSelected ? 8 : 0,
                    loadThumbnail: loadThumbnail,
                    cancelRequest: cancelRequest
                )
            )
            .clipped()
            .overlay(
                Color(UIColor.systemBlue).opacity(isSelected ? 0.14 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: isSelected ? 8 : 0, style: .continuous))
            )
            .overlay(topOverlay, alignment: .top)
            .overlay(bottomOverlay, alignment: .bottom)
            .overlay(
                RoundedRectangle(cornerRadius: isSelected ? 8 : 0, style: .continuous)
                    .stroke(
                        isSelected ? Color(UIColor.systemBlue) : Color.clear,
                        lineWidth: 2.5
                    )
            )
            .scaleEffect(isSelected ? 0.92 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isSelected)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .onLongPressGesture(minimumDuration: 0.35) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onPreview()
            }
    }

    private var topOverlay: some View {
        HStack {
            if item.kind == .video || item.kind == .screenRecording, let duration = item.formattedDuration {
                HStack(spacing: 3) {
                    Image(systemName: item.kind == .screenRecording ? "record.circle" : "play.fill")
                        .font(.system(size: 8, weight: .bold))
                    Text(duration)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                }
                .foregroundColor(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.55))
                .clipShape(Capsule())
            } else if item.kind == .livePhoto {
                Image(systemName: "livephoto")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(4)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Circle())
            } else if !item.isLocallyAvailable {
                Image(systemName: "icloud")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(4)
                    .background(Color.black.opacity(0.5))
                    .clipShape(Circle())
            }

            Spacer()

            if isSelectionMode || isSelected {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(isSelected ? Color(UIColor.systemBlue) : .white)
                    .background(
                        Circle()
                            .fill(isSelected ? Color.white : Color.black.opacity(0.35))
                            .padding(2)
                    )
                    .scaleEffect(isSelected ? 1.05 : 1.0)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(5)
    }

    private var bottomOverlay: some View {
        HStack(alignment: .bottom) {
            Button(action: onPreview) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(6)
                    .background(Color.black.opacity(0.58))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .contentShape(Circle())
            .accessibilityLabel("Preview \(item.kind.displayName)")

            Spacer(minLength: 4)

            Text(item.formattedFileSize)
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundColor(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.68))
                .clipShape(Capsule())
        }
        .padding(5)
    }
}

/// Detailed list row displaying resolution, duration, date, storage location, file size,
/// and quick preview via long-press or thumbnail expand icon.
struct MediaDetailedRowView: View {
    let item: MediaItem
    let isSelected: Bool
    let isSelectionMode: Bool
    let thumbnailSize: CGSize
    let loadThumbnail: (MediaItem, CGSize, @escaping (UIImage?, Bool) -> Void) -> PHImageRequestID
    let cancelRequest: (PHImageRequestID) -> Void
    let onTap: () -> Void
    let onPreview: () -> Void

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        HStack(spacing: 12) {
            if isSelectionMode || isSelected {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundColor(isSelected ? Color(UIColor.systemBlue) : Color(UIColor.tertiaryLabel))
            }

            MediaThumbnailView(
                item: item,
                targetSize: thumbnailSize,
                cornerRadius: 8,
                loadThumbnail: loadThumbnail,
                cancelRequest: cancelRequest
            )
            .frame(width: thumbnailSize.width, height: thumbnailSize.height)
            .overlay(
                Button(action: onPreview) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white)
                        .padding(4)
                        .background(Color.black.opacity(0.62))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(3),
                alignment: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Label(item.kind.displayName, systemImage: item.kind.systemImageName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text(item.formattedFileSize)
                        .font(.system(size: 15, weight: .bold).monospacedDigit())
                        .foregroundColor(.primary)
                }

                HStack(spacing: 6) {
                    if !item.formattedDimensions.isEmpty {
                        Text(item.formattedDimensions)
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundColor(.secondary)
                    }

                    if let duration = item.formattedDuration {
                        Text("· \(duration)")
                            .font(.system(size: 12).monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    if let date = item.creationDate {
                        Text(Self.dateFormatter.string(from: date))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    HStack(spacing: 3) {
                        Image(systemName: item.isLocallyAvailable ? "internaldrive" : "icloud")
                            .font(.system(size: 10, weight: .semibold))
                        Text(item.isLocallyAvailable ? "Local" : "iCloud")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(item.isLocallyAvailable ? Color(UIColor.systemGreen) : Color(UIColor.systemBlue))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    isSelected
                        ? Color(UIColor.systemBlue).opacity(0.10)
                        : Color(UIColor.secondarySystemGroupedBackground)
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isSelected ? Color(UIColor.systemBlue).opacity(0.55) : Color.clear, lineWidth: 1.25)
        )
        .scaleEffect(isSelected ? 0.985 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.75), value: isSelected)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onLongPressGesture(minimumDuration: 0.35) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onPreview()
        }
    }
}
