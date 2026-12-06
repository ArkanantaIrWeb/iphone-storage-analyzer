import SwiftUI

/// Quick single-row presets for the Explorer tab.
enum ExplorerQuickPill: String, CaseIterable, Identifiable {
    case all
    case videos
    case photos
    case screenshots
    case over100MB

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return L10n.tr("media.all")
        case .videos:
            return L10n.tr("media.videos")
        case .photos:
            return L10n.tr("media.photos")
        case .screenshots:
            return L10n.tr("media.screenshots")
        case .over100MB:
            return L10n.tr("size.over_100mb")
        }
    }

    func isActive(for criteria: FilterCriteria) -> Bool {
        switch self {
        case .all:
            return criteria.mediaType == .all && criteria.sizeFilter == .all && criteria.dateRange == nil
        case .videos:
            return criteria.mediaType == .videos && criteria.sizeFilter == .all
        case .photos:
            return criteria.mediaType == .photos && criteria.sizeFilter == .all
        case .screenshots:
            return criteria.mediaType == .screenshots && criteria.sizeFilter == .all
        case .over100MB:
            return criteria.sizeFilter == .over100MB
        }
    }
}

/// Ultra-clean single-row compact bar for Tab 2 (Jelajah), dedicating 80%+ of screen height to media.
struct StickyFilterBarView: View {
    let criteria: FilterCriteria
    let onSelectQuickPill: (ExplorerQuickPill) -> Void
    let onSelectTimeGrouping: (TimeGroupingMode) -> Void
    let onSelectSortOrder: (MediaSortOrder) -> Void
    let onOpenFilterSheet: () -> Void

    private var hasSheetFiltersActive: Bool {
        criteria.dateRange != nil ||
        criteria.storageLocation != .includeICloud ||
        (criteria.sizeFilter.isActive && criteria.sizeFilter != .over100MB) ||
        criteria.mediaType == .screenRecordings ||
        criteria.mediaType == .screenshotsAndRecordings ||
        criteria.mediaType == .livePhotos
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ExplorerQuickPill.allCases) { pill in
                    let isSelected = pill.isActive(for: criteria)
                    Button {
                        onSelectQuickPill(pill)
                    } label: {
                        Text(pill.title)
                            .font(.subheadline.bold())
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.blue : Color(UIColor.secondarySystemGroupedBackground))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(pill.title)
                    .accessibilityValue(isSelected ? L10n.tr("a11y.selected") : L10n.tr("a11y.not_selected"))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }

                Divider()
                    .frame(height: 18)

                sortAndGroupMenu

                Button(action: onOpenFilterSheet) {
                    HStack(spacing: 5) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline)
                        Text(L10n.tr("explorer.filter"))
                            .font(.subheadline.bold())

                        if hasSheetFiltersActive {
                            Circle()
                                .fill(Color.blue)
                                .frame(width: 7, height: 7)
                        }
                    }
                    .foregroundStyle(hasSheetFiltersActive ? Color.blue : Color.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        Capsule()
                            .fill(Color(UIColor.secondarySystemGroupedBackground))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(hasSheetFiltersActive ? L10n.tr("explorer.filter_active") : L10n.tr("explorer.filter"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color(UIColor.systemGroupedBackground))
        .overlay(Divider(), alignment: .bottom)
    }

    private var sortAndGroupMenu: some View {
        Menu {
            Section {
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
            } header: {
                Text(L10n.tr("explorer.section.sort"))
            }

            Section {
                ForEach(TimeGroupingMode.allCases) { mode in
                    Button {
                        onSelectTimeGrouping(mode)
                    } label: {
                        if criteria.timeGroupingMode == mode {
                            Label(localizedGroupingTitle(mode), systemImage: "checkmark")
                        } else {
                            Text(localizedGroupingTitle(mode))
                        }
                    }
                }
            } header: {
                Text(L10n.tr("explorer.section.group"))
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.caption.bold())
                Text(localizedSortTitle(criteria.sortOrder))
                    .font(.subheadline.bold())
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
            )
        }
        .accessibilityLabel(L10n.tr("explorer.sort_group"))
    }

    private func localizedGroupingTitle(_ mode: TimeGroupingMode) -> String {
        mode.title
    }

    private func localizedSortTitle(_ order: MediaSortOrder) -> String {
        order.title
    }
}
