import AVFoundation
import Foundation

/// User-facing HEVC compression presets compatible with iOS 15.0+.
enum VideoCompressionPreset: String, CaseIterable, Identifiable, Equatable {
    case maxSavings720p
    case balanced1080p
    case highQualityHEVC

    var id: String { rawValue }

    var title: String {
        switch self {
        case .maxSavings720p:
            return L10n.tr("compress.preset.compact.title")
        case .balanced1080p:
            return L10n.tr("compress.preset.balanced.title")
        case .highQualityHEVC:
            return L10n.tr("compress.preset.high.title")
        }
    }

    var badgeText: String {
        switch self {
        case .maxSavings720p:
            return L10n.tr("compress.preset.compact.badge")
        case .balanced1080p:
            return L10n.tr("compress.preset.balanced.badge")
        case .highQualityHEVC:
            return L10n.tr("compress.preset.high.badge")
        }
    }

    var description: String {
        switch self {
        case .maxSavings720p:
            return L10n.tr("compress.preset.compact.desc")
        case .balanced1080p:
            return L10n.tr("compress.preset.balanced.desc")
        case .highQualityHEVC:
            return L10n.tr("compress.preset.high.desc")
        }
    }

    /// Typical output ratio relative to average iPhone camera H.264/HEVC bitrates, adjusted by source resolution.
    func estimate(for item: MediaItem) -> VideoCompressionEstimate {
        let shortEdge = min(item.pixelWidth, item.pixelHeight)
        let originalBytes = max(1, item.fileSize)

        let ratio: Double
        switch self {
        case .maxSavings720p:
            if shortEdge >= 2160 {
                ratio = 0.16
            } else if shortEdge >= 1080 {
                ratio = 0.28
            } else {
                ratio = 0.45
            }
        case .balanced1080p:
            if shortEdge >= 2160 {
                ratio = 0.28
            } else if shortEdge >= 1080 {
                ratio = 0.42
            } else {
                ratio = 0.58
            }
        case .highQualityHEVC:
            if shortEdge >= 2160 {
                ratio = 0.52
            } else {
                ratio = 0.65
            }
        }

        let estimatedOutput = min(
            originalBytes,
            max(1_000_000, Int64((Double(originalBytes) * ratio).rounded()))
        )
        let saved = max(0, originalBytes - estimatedOutput)
        let percentSaved = originalBytes > 0 ? Int(((Double(saved) / Double(originalBytes)) * 100.0).rounded()) : 0

        return VideoCompressionEstimate(
            preset: self,
            originalBytes: originalBytes,
            estimatedOutputBytes: estimatedOutput,
            estimatedSavedBytes: saved,
            savingsPercent: max(0, min(95, percentSaved))
        )
    }
}

/// Live pre-compression size projection shown before export begins.
struct VideoCompressionEstimate: Equatable {
    let preset: VideoCompressionPreset
    let originalBytes: Int64
    let estimatedOutputBytes: Int64
    let estimatedSavedBytes: Int64
    let savingsPercent: Int

    var formattedEstimatedOutput: String {
        MediaSizeFormatter.string(fromByteCount: estimatedOutputBytes)
    }

    var formattedEstimatedSaved: String {
        MediaSizeFormatter.string(fromByteCount: estimatedSavedBytes)
    }
}

/// Real-time export update emitted during `AVAssetExportSession` progress polling and final Photos save.
struct VideoCompressionUpdate: Equatable {
    let progress: Double
    let statusMessage: String
    let result: VideoCompressionResult?
    let isCompleted: Bool
}

/// Verified result returned after the compressed video has been persisted and confirmed in `PHPhotoLibrary`.
struct VideoCompressionResult: Equatable {
    let originalItem: MediaItem
    let compressedItem: MediaItem
    let preset: VideoCompressionPreset
    let originalBytes: Int64
    let compressedBytes: Int64

    var savedBytes: Int64 {
        max(0, originalBytes - compressedBytes)
    }

    var savingsPercent: Int {
        guard originalBytes > 0 else { return 0 }
        return Int(((Double(savedBytes) / Double(originalBytes)) * 100.0).rounded())
    }

    var formattedOriginalSize: String {
        MediaSizeFormatter.string(fromByteCount: originalBytes)
    }

    var formattedCompressedSize: String {
        MediaSizeFormatter.string(fromByteCount: compressedBytes)
    }

    var formattedSavedSize: String {
        MediaSizeFormatter.string(fromByteCount: savedBytes)
    }

    var comparisonSummary: String {
        L10n.format("compress.comparison", formattedOriginalSize, formattedCompressedSize, formattedSavedSize)
    }
}
