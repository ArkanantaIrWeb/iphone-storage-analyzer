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
                    .font(.headline)
                    .foregroundStyle(.primary)

                HStack(spacing: 4) {
                    Text(L10n.format("format.item_count", section.items.count))
                        .font(.caption.monospacedDigit())
                    Text("·")
                    Text(section.formattedTotalSize)
                        .font(.caption.bold().monospacedDigit())
                }
                .foregroundStyle(.secondary)
            }

            Spacer()

            if showSelectAll {
                Button(action: onToggleSelectAll) {
                    Text(isAllSelected ? L10n.tr("action.deselect_all") : L10n.tr("action.select_all"))
                        .font(.subheadline.bold())
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }
}

/// Edge-to-edge square grid cell (0pt corner radius, max 2 micro-indicators:
/// bottom-right size/duration pill + top-right selection checkmark only when selected).
struct MediaGridCellView: View {
    let item: MediaItem
    let isSelected: Bool
    let isSelectionMode: Bool
    let gridDensity: GridDensity
    let targetSize: CGSize
    let loadThumbnail: (MediaItem, CGSize, @escaping (UIImage?, Bool) -> Void) -> PHImageRequestID
    let cancelRequest: (PHImageRequestID) -> Void
    let onTap: () -> Void
    let onLongPress: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isCompactDensity: Bool {
        gridDensity == .five
    }

    private var bottomRightBadgeText: String {
        if let duration = item.formattedDuration, !isCompactDensity {
            return "\(duration) · \(item.formattedFileSize)"
        }
        return item.formattedFileSize
    }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(
                MediaThumbnailView(
                    item: item,
                    targetSize: targetSize,
                    cornerRadius: 0,
                    loadThumbnail: loadThumbnail,
                    cancelRequest: cancelRequest
                )
            )
            .clipped()
            .overlay(
                Color.blue.opacity(isSelected ? 0.22 : 0)
            )
            .overlay(selectionCheckmarkOverlay, alignment: .topTrailing)
            .overlay(bottomRightSizePill, alignment: .bottomTrailing)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: VisibleCellFramesKey.self,
                        value: isSelectionMode ? [item.id: proxy.frame(in: .named("GalleryScroll"))] : [:]
                    )
                }
            )
            .scaleEffect(isSelected && !reduceMotion ? 0.94 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.2, dampingFraction: 0.78), value: isSelected)
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(item.kind.displayName), \(item.formattedFileSize)")
            .accessibilityValue(
                isSelected
                    ? L10n.tr("a11y.selected")
                    : (item.isLocallyAvailable ? L10n.tr("location.on_iphone") : L10n.tr("location.icloud"))
            )
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            .onTapGesture(perform: onTap)
            .onLongPressGesture(minimumDuration: 0.32, perform: onLongPress)
    }

    @ViewBuilder
    private var selectionCheckmarkOverlay: some View {
        if isSelected {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: isCompactDensity ? 17 : 21, weight: .semibold))
                .foregroundStyle(.white, Color.blue)
                .padding(isCompactDensity ? 4 : 6)
                .transition(.scale.combined(with: .opacity))
        }
    }

    private var bottomRightSizePill: some View {
        Text(bottomRightBadgeText)
            .font(.system(size: isCompactDensity ? 9 : 10, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, isCompactDensity ? 4.5 : 6)
            .padding(.vertical, 2.5)
            .background(Color.black.opacity(0.65))
            .clipShape(Capsule())
            .padding(isCompactDensity ? 3 : 5)
    }
}

/// Clean native list row for Detailed List display mode.
struct MediaDetailedRowView: View {
    let item: MediaItem
    let isSelected: Bool
    let isSelectionMode: Bool
    let thumbnailSize: CGSize
    let loadThumbnail: (MediaItem, CGSize, @escaping (UIImage?, Bool) -> Void) -> PHImageRequestID
    let cancelRequest: (PHImageRequestID) -> Void
    let onTap: () -> Void
    let onLongPress: () -> Void

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        HStack(spacing: 12) {
            if isSelectionMode || isSelected {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.blue : Color(UIColor.tertiaryLabel))
            }

            MediaThumbnailView(
                item: item,
                targetSize: thumbnailSize,
                cornerRadius: 6,
                loadThumbnail: loadThumbnail,
                cancelRequest: cancelRequest
            )
            .frame(width: thumbnailSize.width, height: thumbnailSize.height)

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Label(item.kind.displayName, systemImage: item.kind.systemImageName)
                        .font(.subheadline.bold())
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text(item.formattedFileSize)
                        .font(.subheadline.bold().monospacedDigit())
                        .foregroundStyle(.primary)
                }

                HStack(spacing: 6) {
                    if !item.formattedDimensions.isEmpty {
                        Text(item.formattedDimensions)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    if let duration = item.formattedDuration {
                        Text("· \(duration)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    if let date = item.creationDate {
                        Text(Self.dateFormatter.string(from: date))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Label(
                        item.isLocallyAvailable ? L10n.tr("location.on_iphone") : L10n.tr("location.icloud"),
                        systemImage: item.isLocallyAvailable ? "iphone" : "icloud"
                    )
                    .font(.caption)
                    .foregroundStyle(item.isLocallyAvailable ? .green : .blue)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            isSelected
                ? Color.blue.opacity(0.08)
                : Color(UIColor.secondarySystemGroupedBackground)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .onTapGesture(perform: onTap)
        .onLongPressGesture(minimumDuration: 0.32, perform: onLongPress)
    }
}
