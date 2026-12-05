import SwiftUI

/// Beginner-friendly Smart Cleanup preset shortcuts for 1-tap space recovery.
enum SmartCleanupShortcut: String, CaseIterable, Identifiable {
    case all
    case bigVideos
    case hugeFiles
    case screenshots
    case screenRecordings
    case livePhotos
    case photos

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return "Semua"
        case .bigVideos:
            return "Video Besar"
        case .hugeFiles:
            return "> 100 MB"
        case .screenshots:
            return "Screenshot"
        case .screenRecordings:
            return "Rekam Layar"
        case .livePhotos:
            return "Live Photo"
        case .photos:
            return "Foto"
        }
    }

    var systemImageName: String {
        switch self {
        case .all:
            return "square.grid.2x2"
        case .bigVideos:
            return "video.fill"
        case .hugeFiles:
            return "flame.fill"
        case .screenshots:
            return "camera.viewfinder"
        case .screenRecordings:
            return "record.circle"
        case .livePhotos:
            return "livephoto"
        case .photos:
            return "photo"
        }
    }

    func isActive(for criteria: FilterCriteria) -> Bool {
        switch self {
        case .all:
            return criteria.mediaType == .all && criteria.sizeFilter == .all && criteria.dateRange == nil
        case .bigVideos:
            return criteria.mediaType == .videos && criteria.sizeFilter == .over50MB
        case .hugeFiles:
            return criteria.mediaType == .all && criteria.sizeFilter == .over100MB
        case .screenshots:
            return criteria.mediaType == .screenshots && criteria.sizeFilter == .all
        case .screenRecordings:
            return criteria.mediaType == .screenRecordings && criteria.sizeFilter == .all
        case .livePhotos:
            return criteria.mediaType == .livePhotos && criteria.sizeFilter == .all
        case .photos:
            return criteria.mediaType == .photos && criteria.sizeFilter == .all
        }
    }
}

/// User-friendly sticky filter bar:
/// Row 1 shows 1-tap Smart Cleanup categories for beginners.
/// Row 2 shows Time Grouping + Sort + an expandable "Filter" toggle for Size, Date Range, and Storage Location.
struct StickyFilterBarView: View {
    let criteria: FilterCriteria
    let onSelectSmartShortcut: (SmartCleanupShortcut) -> Void
    let onSelectTimeGrouping: (TimeGroupingMode) -> Void
    let onTapDateRange: () -> Void
    let onSelectSortOrder: (MediaSortOrder) -> Void
    let onSelectSizeFilter: (SizeFilter) -> Void
    let onTapCustomSizeRange: () -> Void
    let onToggleStorageLocation: () -> Void
    let onSelectMediaType: (MediaTypeFilter) -> Void
    let onResetFilters: () -> Void

    @State private var showAdvancedFilters = false

    private let activeBlue = Color(UIColor.systemBlue)

    private var hasAdvancedFilterActive: Bool {
        criteria.sizeFilter.isActive ||
        criteria.storageLocation != .includeICloud ||
        criteria.dateRange != nil
    }

    var body: some View {
        VStack(spacing: 8) {
            smartShortcutsRow
            controlsRow

            if showAdvancedFilters {
                advancedRow
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 8)
        .background(Color(UIColor.systemGroupedBackground))
        .overlay(
            Divider(),
            alignment: .bottom
        )
    }

    // MARK: - Row 1: 1-Tap Smart Cleanup Shortcuts

    private var smartShortcutsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(SmartCleanupShortcut.allCases) { shortcut in
                    let isSelected = shortcut.isActive(for: criteria)
                    Button {
                        onSelectSmartShortcut(shortcut)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: shortcut.systemImageName)
                                .font(.system(size: 11, weight: .semibold))
                            Text(shortcut.title)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundColor(isSelected ? .white : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(isSelected ? activeBlue : Color(UIColor.secondarySystemGroupedBackground))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Row 2: Simple Grouping, Sort & Advanced Filter Toggle

    private var controlsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(TimeGroupingMode.allCases) { mode in
                    let isSelected = criteria.timeGroupingMode == mode
                    Button {
                        onSelectTimeGrouping(mode)
                    } label: {
                        Text(localizedGroupingTitle(mode))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(isSelected ? .white : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(isSelected ? activeBlue : Color(UIColor.secondarySystemGroupedBackground))
                            )
                    }
                    .buttonStyle(.plain)
                }

                sortMenuChip

                Button {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                        showAdvancedFilters.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Filter")
                            .font(.system(size: 12, weight: .semibold))
                        if hasAdvancedFilterActive {
                            Circle()
                                .fill(showAdvancedFilters ? Color.white : activeBlue)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .foregroundColor(showAdvancedFilters || hasAdvancedFilterActive ? .white : .primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(
                                (showAdvancedFilters || hasAdvancedFilterActive)
                                    ? activeBlue
                                    : Color(UIColor.secondarySystemGroupedBackground)
                            )
                    )
                }
                .buttonStyle(.plain)

                if criteria.hasActiveFilters {
                    Button(action: onResetFilters) {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Reset")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(activeBlue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(activeBlue.opacity(0.12))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Optional Row 3: Advanced Filters (Size, Date Range, Storage Location, Exact Media Type)

    private var advancedRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                sizeMenuChip

                Button(action: onTapDateRange) {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 11, weight: .semibold))
                        Text(criteria.dateRange?.compactTitle ?? "Pilih Tanggal")
                            .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    }
                    .foregroundColor(criteria.dateRange != nil ? .white : .primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(criteria.dateRange != nil ? activeBlue : Color(UIColor.secondarySystemGroupedBackground))
                    )
                }
                .buttonStyle(.plain)

                storageLocationChip

                mediaTypeMenuChip
            }
            .padding(.horizontal, 16)
        }
    }

    private var sortMenuChip: some View {
        Menu {
            ForEach(MediaSortOrder.allCases) { order in
                Button {
                    onSelectSortOrder(order)
                } label: {
                    if criteria.sortOrder == order {
                        Label(localizedSortTitle(order), systemImage: "checkmark")
                    } else {
                        Text(localizedSortTitle(order))
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                Text(localizedSortTitle(criteria.sortOrder))
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .opacity(0.75)
            }
            .foregroundColor(.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )
        }
    }

    private var sizeMenuChip: some View {
        Menu {
            ForEach(SizeFilter.presets, id: \.self) { preset in
                Button {
                    onSelectSizeFilter(preset)
                } label: {
                    if criteria.sizeFilter == preset {
                        Label(preset == .all ? "Semua Ukuran" : preset.chipTitle, systemImage: "checkmark")
                    } else {
                        Text(preset == .all ? "Semua Ukuran" : preset.chipTitle)
                    }
                }
            }

            Divider()

            Button {
                onTapCustomSizeRange()
            } label: {
                if case .custom = criteria.sizeFilter {
                    Label("Ukuran Khusus…", systemImage: "checkmark")
                } else {
                    Label("Ukuran Khusus…", systemImage: "slider.horizontal.3")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "internaldrive")
                    .font(.system(size: 11, weight: .semibold))
                Text(criteria.sizeFilter == .all ? "Semua Ukuran" : criteria.sizeFilter.chipTitle)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .opacity(0.75)
            }
            .foregroundColor(criteria.sizeFilter.isActive ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(criteria.sizeFilter.isActive ? activeBlue : Color(UIColor.secondarySystemGroupedBackground))
            )
        }
    }

    private var storageLocationChip: some View {
        let isLocalOnly = criteria.storageLocation == .localOnly
        return Button(action: onToggleStorageLocation) {
            HStack(spacing: 4) {
                Image(systemName: isLocalOnly ? "iphone" : "icloud")
                    .font(.system(size: 11, weight: .semibold))
                Text(isLocalOnly ? "Di iPhone Saja" : "Semua + iCloud")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundColor(isLocalOnly ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isLocalOnly ? activeBlue : Color(UIColor.secondarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
    }

    private var mediaTypeMenuChip: some View {
        Menu {
            ForEach(MediaTypeFilter.allCases) { type in
                Button {
                    onSelectMediaType(type)
                } label: {
                    if criteria.mediaType == type {
                        Label(localizedMediaTypeTitle(type), systemImage: "checkmark")
                    } else {
                        Text(localizedMediaTypeTitle(type))
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: criteria.mediaType.systemImageName)
                    .font(.system(size: 11, weight: .semibold))
                Text(localizedMediaTypeTitle(criteria.mediaType))
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .opacity(0.75)
            }
            .foregroundColor(criteria.mediaType != .all ? .white : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(criteria.mediaType != .all ? activeBlue : Color(UIColor.secondarySystemGroupedBackground))
            )
        }
    }

    private func localizedGroupingTitle(_ mode: TimeGroupingMode) -> String {
        switch mode {
        case .allDates:
            return "Semua"
        case .byMonth:
            return "Per Bulan"
        case .byDay:
            return "Per Hari"
        }
    }

    private func localizedSortTitle(_ order: MediaSortOrder) -> String {
        switch order {
        case .largestFirst:
            return "Terbesar"
        case .smallestFirst:
            return "Terkecil"
        case .newestFirst:
            return "Terbaru"
        case .oldestFirst:
            return "Terlama"
        }
    }

    private func localizedMediaTypeTitle(_ type: MediaTypeFilter) -> String {
        switch type {
        case .all:
            return "Semua Tipe"
        case .videos:
            return "Video"
        case .photos:
            return "Foto"
        case .screenshots:
            return "Screenshot"
        case .screenRecordings:
            return "Rekam Layar"
        case .livePhotos:
            return "Live Photo"
        }
    }
}
