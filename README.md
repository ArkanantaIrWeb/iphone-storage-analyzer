# Storage Analyzer

**100% on-device iOS photo & video storage cleaner — zero subscriptions, zero ads, zero external servers.**

[![Build Unsigned IPA](https://github.com/ArkanantaIrWeb/iphone-storage-analyzer/actions/workflows/build-ipa.yml/badge.svg)](https://github.com/ArkanantaIrWeb/iphone-storage-analyzer/actions/workflows/build-ipa.yml)
![Platform iOS 15.0+](https://img.shields.io/badge/iOS-15.0%2B-007AFF)
![Swift 5.5](https://img.shields.io/badge/Swift-5.5-F05138)
![Privacy 100% On-Device](https://img.shields.io/badge/Privacy-100%25%20On--Device-34C759)
![License MIT](https://img.shields.io/badge/License-MIT-blue)

Built natively in **SwiftUI + UIKit** for **iPhone and iPad** (`iOS 15.0+`), Storage Analyzer inspects exact PhotoKit resource byte sizes locally on your device so you can find storage hogs, swipe through clutter, remove duplicate or blurry shots, and compress oversized videos to HEVC safely.

---

## Privacy & Safety Promise

- **100% On-Device Processing:** Powered exclusively by Apple's native frameworks (`Photos`, `PhotosUI`, `AVFoundation`, `AVKit`, `Vision`, `SwiftUI`, `UIKit`). Zero third-party SDKs, zero analytics, and zero network uploads.
- **Forever Free:** No paywalls, no weekly subscriptions, and no ads.
- **Reversible Deletions:** Deleted items go to the standard iOS **Recently Deleted** album (`PHAssetChangeRequest.deleteAssets`) for 30 days—never bypassed or permanently wiped behind your back.
- **Metadata-Safe Video Compression:** Compressed HEVC videos are verified saved in your Photo Library with original `creationDate`, `location`, and `isFavorite` preserved before offering to remove the original file.

---

## Key Features

### 1. Summary Cockpit (`Summary` / `Ringkasan`)
- **iOS Storage–Style Breakdown:** Visual segmented storage bar with full multi-row legend covering **Videos**, **Photos**, **Live Photos**, **Screenshots**, and **Screen Recordings**.
- **Quick Cleanup & Heaviest Months:** Instant counters for oversized videos (`> 50 MB`), similar & blurry photos, screenshots & screen recordings, compressible videos (`> 30 MB`), and the top storage-heavy months.
- **Lifetime Space Freed & Share Card:** Tracks cumulative storage reclaimed across sessions and generates a clean summary image share card.

### 2. Instant Cache-First Cold Start & Video-First Scan
- **Binary Plist Snapshot Cache (`ScanMetadataCache`):** Hydrates your library on launch from disk cache, then runs an incremental background delta sync against `PHAsset` (`PhotoLibraryService`).
- **Two-Pass Video-First Scanning:** Inspects videos and screen recordings first so the largest storage consumers surface immediately.

### 3. Explorer (`Explorer` / `Jelajah`)
- **Apple Photos–Style Edge-to-Edge Grid:** Compact 2pt spacing grid with adaptive column density for iPhone (3/4/5 columns) and iPad (5/6/8 columns) plus pinch-to-zoom density switching.
- **Drag-to-Select:** Select or deselect dozens of items smoothly in one horizontal/diagonal gesture.
- **6-Dimensional Filtering:** Filter by media type, decimal MB/GB size thresholds (custom range supported), date range, month/day grouping, iCloud vs local-only availability, and sort order (`Largest First`, `Smallest First`, `Newest First`, `Oldest First`).

### 4. Swipe-to-Clean (`Swipe`)
- **Tactile Card Deck:** Spring-physics swipe deck (`Swipe Left` → Review Basket, `Swipe Right` → Keep, `Undo` support).
- **Focused Cleanup Sessions:** Triage by **Biggest Videos**, **Heaviest Month** (with quick month picker), **Screenshots**, **On This Day**, or **All Media**, with automatic resume progress saved per session.
- **Silent Video Auto-Preview:** Videos auto-preview muted on the active card and open full-screen inspection on tap.

### 5. On-Device Similar & Blurry Photo Detector (`Vision`)
- **Windowed FeaturePrint Clustering (`SimilarMediaService`):** Compares photos chronologically within temporal/dimension windows using `VNGenerateImageFeaturePrintRequest` (with `Identical` and `Similar` sensitivity modes) instead of brute-force $O(N^2)$ scanning.
- **Laplacian Sharpness Heuristic (`ImageSharpnessEvaluator`):** Flags out-of-focus photos while preserving genuine bokeh portraits and auto-selects the **Best Shot** per group.

### 6. Smart HEVC Video Compression (`VideoCompressionService`)
- **3 Clear Presets + Live Size Estimate:**
  - **Maximum Savings** (`720p` HEVC)
  - **Balanced (Recommended)** (`1080p` HEVC)
  - **High Quality** (HEVC high bitrate)
- **Resilient Export Pipeline:** Prefers QuickTime `.mov` compatibility with sequential preset fallbacks, keeps idle-timer/background lifecycle guards active during export, and cleans temporary files cleanly.

### 7. Genuine Live Photo Playback & Bilingual UI
- **Live Photo Player:** Plays paired Live Photo motion (`PHLivePhotoView`) inside `MediaPreviewSheetView`.
- **Live In-App Language Switcher:** Switch between **Bahasa Indonesia**, **English**, or **Follow iPhone** anytime in Settings without restarting the app.

---

## Install / Sideload (`.ipa`)

Every push to `main` builds an unsigned `.ipa` via GitHub Actions:

1. Open [**Actions → Build Unsigned IPA**](https://github.com/ArkanantaIrWeb/iphone-storage-analyzer/actions/workflows/build-ipa.yml).
2. Select the latest passing run on `main` and download the **`StorageAnalyzer-ipa`** artifact (contains `StorageAnalyzer.ipa`).
3. Sideload onto your iPhone or iPad using **AltStore**, **SideStore**, **TrollStore**, or **Xcode**.

---

## Build & Run Tests from Source

### Requirements
- macOS with Xcode (Swift 5.5+, iOS 15.0+ SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

### Setup & Build
```bash
git clone https://github.com/ArkanantaIrWeb/iphone-storage-analyzer.git
cd iphone-storage-analyzer
brew install xcodegen
xcodegen generate
open StorageAnalyzer.xcodeproj
```

### Run Unit Tests (`StorageAnalyzerTests`)
The test suite uses Clean MVVM protocol mocks (`MockPhotoLibraryService`, `MockThumbnailCache`, `MockSimilarMediaService`, `MockVideoCompressionService`) and runs without live Photo Library permissions:

```bash
xcodebuild \
  -project StorageAnalyzer.xcodeproj \
  -scheme StorageAnalyzer \
  -destination "platform=iOS Simulator,name=iPhone 16" \
  test
```

For full technical internals, MVVM architecture, PhotoKit caching details, and iOS 15.0+ design guardrails, see [`ARCHITECTURE.md`](ARCHITECTURE.md).

---

## Developer

Made by **Arkananta Irsyadillah**  
- GitHub: [@ArkanantaIrWeb](https://github.com/ArkanantaIrWeb)
- Instagram: [@flyto.sugar](https://instagram.com/flyto.sugar)
