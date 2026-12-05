import SwiftUI

/// Compact start-to-end date range picker sheet compatible with iOS 15.0+.
struct DateRangeSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var startDate: Date
    @State private var endDate: Date
    private let hasExistingRange: Bool
    private let onApply: (DateRangeFilter?) -> Void

    init(
        initialRange: DateRangeFilter,
        hasExistingRange: Bool,
        onApply: @escaping (DateRangeFilter?) -> Void
    ) {
        _startDate = State(initialValue: min(initialRange.startDate, initialRange.endDate))
        _endDate = State(initialValue: max(initialRange.startDate, initialRange.endDate))
        self.hasExistingRange = hasExistingRange
        self.onApply = onApply
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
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
                } header: {
                    Text("Rentang Tanggal Dibuat")
                } footer: {
                    Text("Menampilkan semua foto dan video dari awal tanggal pertama hingga akhir tanggal terakhir.")
                }

                if hasExistingRange {
                    Section {
                        Button(role: .destructive) {
                            onApply(nil)
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Hapus Filter Tanggal")
                                    .foregroundColor(Color(UIColor.systemRed))
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle("Pilih Tanggal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Batal") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Terapkan") {
                        onApply(DateRangeFilter(startDate: startDate, endDate: endDate))
                        dismiss()
                    }
                    .font(.system(size: 16, weight: .semibold))
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

/// Compact custom megabyte min/max size filter sheet compatible with iOS 15.0+.
struct CustomSizeRangeSheetView: View {
    @Environment(\.dismiss) private var dismiss

    @State private var minText: String
    @State private var maxText: String
    private let hasExistingCustom: Bool
    private let onApply: (SizeFilter) -> Void

    init(
        currentFilter: SizeFilter,
        onApply: @escaping (SizeFilter) -> Void
    ) {
        if case .custom(let minMB, let maxMB) = currentFilter {
            _minText = State(initialValue: minMB.map { Self.formatInput($0) } ?? "")
            _maxText = State(initialValue: maxMB.map { Self.formatInput($0) } ?? "")
            self.hasExistingCustom = true
        } else {
            _minText = State(initialValue: "")
            _maxText = State(initialValue: "")
            self.hasExistingCustom = false
        }
        self.onApply = onApply
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack {
                        Text("Minimal")
                            .foregroundColor(.primary)
                        Spacer()
                        TextField("0", text: $minText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 16).monospacedDigit())
                        Text("MB")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("Maksimal")
                            .foregroundColor(.primary)
                        Spacer()
                        TextField("Tanpa batas", text: $maxText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 16).monospacedDigit())
                        Text("MB")
                            .foregroundColor(.secondary)
                    }
                } header: {
                    Text("Rentang Ukuran File (MB)")
                } footer: {
                    Text("Kosongkan salah satu kolom jika tanpa batas (1 GB = 1000 MB).")
                }

                if hasExistingCustom {
                    Section {
                        Button(role: .destructive) {
                            onApply(.all)
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Text("Reset Filter Ukuran")
                                    .foregroundColor(Color(UIColor.systemRed))
                                Spacer()
                            }
                        }
                    }
                }
            }
            .navigationTitle("Ukuran Khusus")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Batal") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Terapkan") {
                        applyParsedRange()
                        dismiss()
                    }
                    .font(.system(size: 16, weight: .semibold))
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func applyParsedRange() {
        let parsedMin = parsePositiveDouble(minText)
        let parsedMax = parsePositiveDouble(maxText)

        switch (parsedMin, parsedMax) {
        case (nil, nil):
            onApply(.all)
        case let (minVal?, maxVal?) where minVal > maxVal:
            onApply(.custom(minMB: maxVal, maxMB: minVal))
        default:
            onApply(.custom(minMB: parsedMin, maxMB: parsedMax))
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

    private static func formatInput(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(value))
        }
        return String(format: "%.1f", value)
    }
}
