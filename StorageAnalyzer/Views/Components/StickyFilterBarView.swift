import SwiftUI

/// Sticky 2-row filter bar: Row 1 controls Time Grouping & Date Range;
/// Row 2 provides horizontal chips for Sort Order, Size Filter, Storage Location, and Media Type.
struct StickyFilterBarView: View {
    let criteria: FilterCriteria
    let onSelectTimeGrouping: (TimeGroupingMode) -> Void
    let onTapDateRange: () -> Void
    let onSelectSortOrder: (MediaSortOrder) -> Void
    let onSelectSizeFilter: (SizeFilter) -> Void
    let onTapCustomSizeRange: () -> Void
    let onToggleStorageLocation: () -> Void
    let onSelectMediaType: (MediaTypeFilter) -> Void
    let onResetFilters: () -> Void

    private let activeBlue = Color(UIColor.systemBlue)

    var body: some View {
        VStack(spacing: 8) {
            timeGroupingRow
            attributeFiltersRow
        }
        .padding(.vertical, 8)
        .background(Color(UIColor.systemGroupedBackground))
        .overlay(
            Divider(),
            alignment: .bottom
        )
    }

    // MARK: - Row 1: Time Grouping Mode

    private var timeGroupingRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(TimeGroupingMode.allCases) { mode in
                    let isSelected = criteria.timeGroupingMode == mode
                    Button {
                        onSelectTimeGrouping(mode)
                    } label: {
                        Text(mode.title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(isSelected ? .white : .primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(isSelected ? activeBlue : Color(UIColor.secondarySystemGroupedBackground))
                            )
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onTapDateRange) {
                    HStack(spacing: 5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 12, weight: .semibold))
                        Text(criteria.dateRange?.compactTitle ?? "Date Range")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    }
                    .foregroundColor(criteria.dateRange != nil ? .white : .primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        Capsule()
                            .fill(criteria.dateRange != nil ? activeBlue : Color(UIColor.secondarySystemGroupedBackground))
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Row 2: Size, Media Type, Storage Location & Sort Filters

    private var attributeFiltersRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                sortMenuChip
                sizeMenuChip
                storageLocationChip

                Rectangle()
                    .fill(Color(UIColor.separator))
                    .frame(width: 1, height: 18)
                    .padding(.horizontal, 2)

                ForEach(MediaTypeFilter.allCases) { type in
                    let isSelected = criteria.mediaType == type
                    Button {
                        onSelectMediaType(type)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: type.systemImageName)
                                .font(.system(size: 11, weight: .semibold))
                            Text(type.title)
                                .font(.system(size: 12, weight: .semibold))
                        }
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

                if criteria.hasActiveFilters {
                    Button(action: onResetFilters) {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Clear")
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

    private var sortMenuChip: some View {
        Menu {
            ForEach(MediaSortOrder.allCases) { order in
                Button {
                    onSelectSortOrder(order)
                } label: {
                    if criteria.sortOrder == order {
                        Label(order.title, systemImage: "checkmark")
                    } else {
                        Text(order.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 11, weight: .semibold))
                Text(criteria.sortOrder.title)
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
                        Label(preset.chipTitle, systemImage: "checkmark")
                    } else {
                        Text(preset.chipTitle)
                    }
                }
            }

            Divider()

            Button {
                onTapCustomSizeRange()
            } label: {
                if case .custom = criteria.sizeFilter {
                    Label("Custom Range…", systemImage: "checkmark")
                } else {
                    Label("Custom Range…", systemImage: "slider.horizontal.3")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11, weight: .semibold))
                Text(criteria.sizeFilter.chipTitle)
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
                Image(systemName: criteria.storageLocation.systemImageName)
                    .font(.system(size: 11, weight: .semibold))
                Text(criteria.storageLocation.title)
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
}
