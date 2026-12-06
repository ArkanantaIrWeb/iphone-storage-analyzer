import SwiftUI

/// Native `.insetGrouped` multi-dimensional filter sheet (size range, date range, media type, and Local vs iCloud).
struct ExplorerFilterSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var selectedSizePreset: SizePresetChoice
    @State private var minMBText: String
    @State private var maxMBText: String
    @State private var useDateRange: Bool
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var selectedMediaType: MediaTypeFilter
    @State private var localOnly: Bool

    private let onApply: (FilterCriteria) -> Void
    private let baseCriteria: FilterCriteria

    private enum SizePresetChoice: Hashable {
        case all
        case over10MB
        case over50MB
        case over100MB
        case over500MB
        case over1GB
        case custom
    }

    init(
        criteria: FilterCriteria,
        defaultDateBounds: DateRangeFilter,
        onApply: @escaping (FilterCriteria) -> Void
    ) {
        self.baseCriteria = criteria
        self.onApply = onApply

        switch criteria.sizeFilter {
        case .all:
            _selectedSizePreset = State(initialValue: .all)
            _minMBText = State(initialValue: "")
            _maxMBText = State(initialValue: "")
        case .over10MB:
            _selectedSizePreset = State(initialValue: .over10MB)
            _minMBText = State(initialValue: "")
            _maxMBText = State(initialValue: "")
        case .over50MB:
            _selectedSizePreset = State(initialValue: .over50MB)
            _minMBText = State(initialValue: "")
            _maxMBText = State(initialValue: "")
        case .over100MB:
            _selectedSizePreset = State(initialValue: .over100MB)
            _minMBText = State(initialValue: "")
            _maxMBText = State(initialValue: "")
        case .over500MB:
            _selectedSizePreset = State(initialValue: .over500MB)
            _minMBText = State(initialValue: "")
            _maxMBText = State(initialValue: "")
        case .over1GB:
            _selectedSizePreset = State(initialValue: .over1GB)
            _minMBText = State(initialValue: "")
            _maxMBText = State(initialValue: "")
        case .custom(let minMB, let maxMB):
            _selectedSizePreset = State(initialValue: .custom)
            _minMBText = State(initialValue: minMB.map { Self.formatMB($0) } ?? "")
            _maxMBText = State(initialValue: maxMB.map { Self.formatMB($0) } ?? "")
        }

        let initialBounds = criteria.dateRange ?? defaultDateBounds
        _useDateRange = State(initialValue: criteria.dateRange != nil)
        _startDate = State(initialValue: min(initialBounds.startDate, initialBounds.endDate))
        _endDate = State(initialValue: max(initialBounds.startDate, initialBounds.endDate))
        _selectedMediaType = State(initialValue: criteria.mediaType)
        _localOnly = State(initialValue: criteria.storageLocation == .localOnly)
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Picker("Tipe Media", selection: $selectedMediaType) {
                        ForEach(MediaTypeFilter.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }

                    Toggle("Hanya File di iPhone (Tanpa iCloud)", isOn: $localOnly)
                } header: {
                    Text("Media & Lokasi")
                }

                Section {
                    Picker("Batas Ukuran", selection: $selectedSizePreset) {
                        Text("Semua Ukuran").tag(SizePresetChoice.all)
                        Text("> 10 MB").tag(SizePresetChoice.over10MB)
                        Text("> 50 MB").tag(SizePresetChoice.over50MB)
                        Text("> 100 MB").tag(SizePresetChoice.over100MB)
                        Text("> 500 MB").tag(SizePresetChoice.over500MB)
                        Text("> 1 GB").tag(SizePresetChoice.over1GB)
                        Text("Rentang Khusus (MB)").tag(SizePresetChoice.custom)
                    }

                    if selectedSizePreset == .custom {
                        HStack {
                            Text("Minimal")
                            Spacer()
                            TextField("0", text: $minMBText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.body.monospacedDigit())
                            Text("MB")
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            Text("Maksimal")
                            Spacer()
                            TextField("Tanpa batas", text: $maxMBText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.body.monospacedDigit())
                            Text("MB")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Ukuran File")
                }

                Section {
                    Toggle("Filter Rentang Tanggal", isOn: $useDateRange)

                    if useDateRange {
                        DatePicker(
                            "Dari",
                            selection: $startDate,
                            in: ...endDate,
                            displayedComponents: [.date]
                        )
                        .datePickerStyle(.compact)

                        DatePicker(
                            "Sampai",
                            selection: $endDate,
                            in: startDate...,
                            displayedComponents: [.date]
                        )
                        .datePickerStyle(.compact)
                    }
                } header: {
                    Text("Tanggal Dibuat")
                }

                Section {
                    Button(role: .destructive) {
                        var reset = baseCriteria
                        reset.dateRange = nil
                        reset.sizeFilter = .all
                        reset.mediaType = .all
                        reset.storageLocation = .includeICloud
                        onApply(reset)
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Reset Semua Filter")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Batal") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Terapkan") {
                        applyFilters()
                        dismiss()
                    }
                    .font(.body.bold())
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func applyFilters() {
        var next = baseCriteria
        next.mediaType = selectedMediaType
        next.storageLocation = localOnly ? .localOnly : .includeICloud
        next.dateRange = useDateRange ? DateRangeFilter(startDate: startDate, endDate: endDate) : nil
        next.sizeFilter = resolvedSizeFilter()
        onApply(next)
    }

    private func resolvedSizeFilter() -> SizeFilter {
        switch selectedSizePreset {
        case .all: return .all
        case .over10MB: return .over10MB
        case .over50MB: return .over50MB
        case .over100MB: return .over100MB
        case .over500MB: return .over500MB
        case .over1GB: return .over1GB
        case .custom:
            let minVal = parsePositiveDouble(minMBText)
            let maxVal = parsePositiveDouble(maxMBText)
            switch (minVal, maxVal) {
            case (nil, nil):
                return .all
            case let (minV?, maxV?) where minV > maxV:
                return .custom(minMB: maxV, maxMB: minV)
            default:
                return .custom(minMB: minVal, maxMB: maxVal)
            }
        }
    }

    private func parsePositiveDouble(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !trimmed.isEmpty, let value = Double(trimmed), value >= 0 else {
            return nil
        }
        return value
    }

    private static func formatMB(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}
