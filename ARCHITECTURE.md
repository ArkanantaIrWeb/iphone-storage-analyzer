# Storage Analyzer — Dokumentasi Arsitektur, Engine, & UI/UX

Dokumentasi teknis lengkap aplikasi iOS **Storage Analyzer** (`com.storageanalyzer.app`), mencakup seluruh arsitektur sistem, engine PhotoKit, caching, concurrency, model data, alur UI/UX, aset, konfigurasi build, dan panduan pengembangan lanjutan.

---

## 1. Gambaran Umum & Batasan Teknis Wajib

- **Repository:** `https://github.com/ArkanantaIrWeb/iphone-storage-analyzer` (`main`)
- **Platform & Minimum Deployment Target:** **iOS 15.0+**, Swift **5.5**, Universal (`TARGETED_DEVICE_FAMILY: "1,2"` — iPhone & iPad).
- **Aturan Kompatibilitas iOS 15.0+ (Strict):**
  - **Dilarang** memakai API eksklusif iOS 16+/17+: tidak menggunakan `NavigationStack`, `@Observable`, `ContentUnavailableView`, `Text.fontWeight(_:)`, `.presentationDetents`, `.scrollContentBackground`, `.scrollIndicators`, `LabeledContent`, maupun `#Preview` macro.
  - Menggunakan `NavigationView` + `.navigationViewStyle(.stack)`, `ObservableObject` + `@Published` + `@StateObject`/`@ObservedObject`, dan `PreviewProvider`.
- **Privasi:** **100% on-device**. Tidak ada networking SDK, analytics, atau server eksternal. Seluruh pembacaan media, kalkulasi byte, caching, pratinjau, dan penghapusan berjalan lokal melalui framework Apple (`Photos`, `PhotosUI`, `AVKit`, `AVFoundation`, `UIKit`, `SwiftUI`).

---

## 2. Struktur File Repository

- **Konfigurasi & CI/CD**
  - [`project.yml`](project.yml) — Spesifikasi XcodeGen (`StorageAnalyzer` app target + `StorageAnalyzerTests` unit-test target, iOS `15.0`, `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`).
  - [`StorageAnalyzer/Resources/Info.plist`](StorageAnalyzer/Resources/Info.plist) — `NSPhotoLibraryUsageDescription` dan `PHPhotoLibraryPreventAutomaticLimitedAccessAlert = true` (supaya alert akses terbatas dikontrol manual lewat banner UI).
  - [`.github/workflows/build-ipa.yml`](.github/workflows/build-ipa.yml) — GitHub Actions workflow (`macos-15`, Xcode terbaru, `brew install xcodegen`, `xcodegen generate`, `xcodebuild` release unsigned `iphoneos`, packaging `Payload/StorageAnalyzer.app` → `StorageAnalyzer.ipa`, upload artifact `StorageAnalyzer-ipa`).
  - [`.gitignore`](.gitignore) — Ignore `*.xcodeproj/`, `DerivedData/`, `build/`, `*.ipa`, `.DS_Store`.
- **App Entry & Assets**
  - [`StorageAnalyzer/App/StorageAnalyzerApp.swift`](StorageAnalyzer/App/StorageAnalyzerApp.swift)
  - [`StorageAnalyzer/Resources/Assets.xcassets/Contents.json`](StorageAnalyzer/Resources/Assets.xcassets/Contents.json)
  - [`StorageAnalyzer/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`](StorageAnalyzer/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json) — 13 PNG opaque (`20px` hingga `1024px`) full-bleed biru tanpa sudut hitam.
- **Models**
  - [`StorageAnalyzer/Models/PhotoAuthorizationState.swift`](StorageAnalyzer/Models/PhotoAuthorizationState.swift)
  - [`StorageAnalyzer/Models/MediaItem.swift`](StorageAnalyzer/Models/MediaItem.swift)
  - [`StorageAnalyzer/Models/FilterModels.swift`](StorageAnalyzer/Models/FilterModels.swift)
- **Services**
  - [`StorageAnalyzer/Services/PhotoLibraryService.swift`](StorageAnalyzer/Services/PhotoLibraryService.swift)
  - [`StorageAnalyzer/Services/ScanMetadataCache.swift`](StorageAnalyzer/Services/ScanMetadataCache.swift)
  - [`StorageAnalyzer/Services/PhotoThumbnailCache.swift`](StorageAnalyzer/Services/PhotoThumbnailCache.swift)
- **ViewModel**
  - [`StorageAnalyzer/ViewModels/GalleryViewModel.swift`](StorageAnalyzer/ViewModels/GalleryViewModel.swift)
- **Views & Components**
  - [`StorageAnalyzer/Views/ContentView.swift`](StorageAnalyzer/Views/ContentView.swift)
  - [`StorageAnalyzer/Views/PermissionView.swift`](StorageAnalyzer/Views/PermissionView.swift)
  - [`StorageAnalyzer/Views/GalleryView.swift`](StorageAnalyzer/Views/GalleryView.swift)
  - [`StorageAnalyzer/Views/MediaThumbnailView.swift`](StorageAnalyzer/Views/MediaThumbnailView.swift)
  - [`StorageAnalyzer/Views/Components/StorageHeaderView.swift`](StorageAnalyzer/Views/Components/StorageHeaderView.swift)
  - [`StorageAnalyzer/Views/Components/StickyFilterBarView.swift`](StorageAnalyzer/Views/Components/StickyFilterBarView.swift)
  - [`StorageAnalyzer/Views/Components/MediaCollectionViews.swift`](StorageAnalyzer/Views/Components/MediaCollectionViews.swift)
  - [`StorageAnalyzer/Views/Components/GridDragSelectionSupport.swift`](StorageAnalyzer/Views/Components/GridDragSelectionSupport.swift)
  - [`StorageAnalyzer/Views/Components/SelectionOverlayViews.swift`](StorageAnalyzer/Views/Components/SelectionOverlayViews.swift)
  - [`StorageAnalyzer/Views/Components/ReviewBasketSheetView.swift`](StorageAnalyzer/Views/Components/ReviewBasketSheetView.swift)
  - [`StorageAnalyzer/Views/Components/MediaPreviewSheetView.swift`](StorageAnalyzer/Views/Components/MediaPreviewSheetView.swift)
  - [`StorageAnalyzer/Views/Components/FilterSheets.swift`](StorageAnalyzer/Views/Components/FilterSheets.swift)
- **Tests**
  - [`StorageAnalyzerTests/GalleryViewModelTests.swift`](StorageAnalyzerTests/GalleryViewModelTests.swift)

---

## 3. Arsitektur MVVM & Alur Data

Aplikasi menggunakan pola **Clean MVVM berbasis protocol injection**:

- **Dependency Protocols:**
  - `PhotoLibraryServicing` (implementasi produksi: `PhotoLibraryService`, mock test: `MockPhotoLibraryService`).
  - `ThumbnailLoading` (implementasi produksi: `PhotoThumbnailCache`, mock test: `MockThumbnailCache`).
- **Root Ownership:**
  - `StorageAnalyzerApp` menginstansiasi `@StateObject private var galleryViewModel = GalleryViewModel()`, meneruskannya ke `ContentView`, dan memanggil `refreshAuthorization(autoScanIfAuthorized: true)` saat `UIApplication.willEnterForegroundNotification`.
- **Pemisahan Observable untuk Performa:**
  - `GalleryViewModel` memegang state koleksi (`items`, `filteredItems`, `sections`, `storageSegments`, `selectedItemIDs`, `criteria`, `displayMode`).
  - `ScanProgressState` (`ObservableObject` terpisah di dalam `GalleryViewModel`) memegang state yang berubah tiap `0.2s` saat scan (`phase`, `progress`, `scannedCount`, `totalCount`, `scannedBytes`, `localBytes`, `statusMessage`). Hanya subview ringan (`StorageHeaderView`, `ScanControlToolbarButton`, `ScanErrorBannerView`, `GalleryEmptyStateView`) yang mengobservasi `ScanProgressState`, sehingga `LazyVGrid` belasan ribu item **tidak** re-render setiap tick progress.

---

## 4. Data Models & Multi-Dimensional Filtering Engine

### 4.1 Model Inti (`MediaItem.swift`, `PhotoAuthorizationState.swift`)

- `PhotoAuthorizationState`: `.notDetermined`, `.restricted`, `.denied`, `.authorized`, `.limited` (`canAccessLibrary == (.authorized || .limited)`).
- `MediaKind`: `.photo`, `.livePhoto`, `.screenshot`, `.video`, `.screenRecording`.
  - Klasifikasi `MediaKind.classify(asset:screenRecordingIdentifiers:)`:
    - Jika `mediaType == .video`: cek keanggotaan `localIdentifier` di `Set<String>` hasil fetch `PHAssetCollectionSubtype.smartAlbumScreenRecordings` → `.screenRecording`, selain itu `.video`.
    - Jika `mediaType == .image`: cek `.photoScreenshot` → `.screenshot`, `.photoLive` → `.livePhoto`, selain itu `.photo`.
- `MediaItem`: `id` (`localIdentifier`), `asset: PHAsset?` (opsional agar unit test dapat berjalan tanpa PhotoKit live), `kind`, `fileSize: Int64`, `isLocallyAvailable: Bool`, `creationDate`, `modificationDate`, `pixelWidth`, `pixelHeight`, `duration`, `isFavorite`, `resourceCount`.
  - `Equatable` & `Hashable` diimplementasikan manual pada value fields (bukan referensi `PHAsset`).
- `MediaSizeFormatter`: `ByteCountFormatter` dengan `countStyle = .file` (decimal SI `1 MB = 1_000_000`, `1 GB = 1_000_000_000` agar konsisten dengan iOS Storage) + `exactBytesString(fromByteCount:)` berformat ribuan (`"428,412,928 bytes"`).
- `MediaInspectionMetadata`: `fileName: String`, `frameRate: Float?`, dan `formattedFrameRate`.
- `LibraryScanSnapshot`: membawa `items`, `scannedCount`, `totalCount`, `totalBytes`, `localBytes`, `isCompleted`, `includesItemList`, dan `statusMessage`.

### 4.2 Engine Filter & Grouping (`FilterModels.swift`)

`FilterCriteria` adalah pure value struct yang menggabungkan 6 dimensi sekaligus:

1. `timeGroupingMode: TimeGroupingMode`: `.allDates`, `.byMonth` (`"MMMM yyyy"`), `.byDay` (`DateFormatter.Style.long`).
2. `dateRange: DateRangeFilter?`: rentang inklusif `startOfDay(earlier)...endOfDay(later)`.
3. `sizeFilter: SizeFilter`: `.all`, `.over10MB`, `.over50MB`, `.over100MB`, `.over500MB`, `.over1GB`, `.custom(minMB: Double?, maxMB: Double?)` (basis desimal `1_000_000` bytes/MB).
4. `mediaType: MediaTypeFilter`: `.all`, `.videos`, `.photos`, `.screenshots`, `.screenRecordings`, `.livePhotos`.
5. `storageLocation: StorageLocationFilter`: `.includeICloud` vs `.localOnly`.
6. `sortOrder: MediaSortOrder`: `.largestFirst` (default), `.smallestFirst`, `.newestFirst`, `.oldestFirst`.

- `MediaSection`: menyimpan `id`, `title`, `items`, `totalBytes`, dan `indexByID: [String: Int]` yang dibangun sekali saat inisialisasi sehingga lookup `section.index(of: item)` berjalan **O(1)** saat preheating thumbnail.
- `FilterCriteria.storageSegments(from:)`: menghitung proporsi byte dan jumlah item per `MediaKind` dari item yang **sedang terfilter** untuk bar segmen header.
- Pada `GalleryViewModel.recomputeFilteredState()`: jika `items.count <= 1200` dieksekusi sinkron; jika `> 1200` dieksekusi di `Task.detached(priority: .userInitiated)` dengan guard `filterGeneration` agar UI tetap responsif pada library besar.

---

## 5. PhotoKit Scanning Engine, Cache, & Performa Memori

### 5.1 Pemindaian Prioritas Video-First & Cache Persisten (`PhotoLibraryService.swift`, `ScanMetadataCache.swift`)

- **Autorisasi:** Menggunakan `PHPhotoLibrary.authorizationStatus(for: .readWrite)` dan `PHPhotoLibrary.requestAuthorization(for: .readWrite)` melalui `withCheckedContinuation`. Limited library picker dipanggil via `PHPhotoLibrary.shared().presentLimitedLibraryPicker(from:)` (`import PhotosUI`).
- **Kalkulasi Ukuran Byte & Status iCloud (`inspectResources(for:)`):**
  - Mengambil `PHAssetResource.assetResources(for: asset)` dan menjumlahkan properti KVC `"fileSize"` di **semua** resource (sehingga Live Photo otomatis menjumlahkan foto + `pairedVideo`, aset editan menjumlahkan resource terkait).
  - Mengamankan akses KVC `"fileSize"` dan `"locallyAvailable"`/`"isLocallyAvailable"` dengan `responds(to: NSSelectorFromString(...))` agar tidak memicu `NSUndefinedKeyException`.
  - Status `isLocallyAvailable`: mengevaluasi resource media utama (mengabaikan `.audio` dan `.adjustmentData`); jika salah satu resource media utama bernilai `false`, aset ditandai offloaded ke iCloud.
- **Two-Pass Priority Ordering:**
  1. Mengambil ID Screen Recordings dari `.smartAlbumScreenRecordings`.
  2. Fetch seluruh `.image` dan `.video` terurut `creationDate DESC`.
  3. Mempartisi indeks menjadi `videoIndices + imageIndices` dalam satu pass cepat (`autoreleasepool`), sehingga **Video & Screen Recording dipindai lebih dulu** (~1–2 detik pertama langsung menampilkan penyita memori terbesar).
- **Cache Persisten & Instant Cold Start (`ScanMetadataCache`):**
  - Menyimpan `[CachedMediaRecord]` lengkap (`id`, `kindRawValue`, `fileSize`, `isLocallyAvailable`, `creationTimestamp`, `modificationTimestamp`, `pixelWidth`, `pixelHeight`, `duration`, `isFavorite`, `resourceCount`, `lastAvailabilityCheckTimestamp`) dalam format **binary plist** di `Caches/scan_metadata_cache_v2.plist`.
  - Saat aplikasi dibuka, `hydrateFromCacheAndSync()` memuat dan menyortir cache di background queue dalam < 0.2s lalu langsung merender galeri tanpa layar kosong, diikuti delta sync senyap dengan pil non-blocking `"Menyinkronkan..."` serta refresh status `isLocallyAvailable` berkala hingga 300 aset terlama (> 12 jam) per sinkronisasi.
  - Aset yang belum terpasang referensi `PHAsset` saat cold start di-resolve on-demand via `PhotoLibraryService.resolveAsset(for:)`. Tersedia opsi *"Scan Ulang Total (Hapus Cache)"* (`ignoreCache: true`).
- **Konkurensi & Proteksi Siklus Hidup:**
  - Cache misses di setiap batch (`batchSize = 240`) diinspeksi paralel memakai `DispatchQueue.concurrentPerform` hingga **6 worker** (`ConcurrentSlotBuffer` thread-safe) di dalam `autoreleasepool`.
  - Flush UI list bertahap: awal `30` item, tepat setelah pass video selesai, setiap `2.500` item, dan saat selesai; progress angka dikirim tiap `0.2s` dengan `includesItemList = false`.
  - `GalleryViewModel` menyalakan `UIApplication.shared.isIdleTimerDisabled = true` dan `beginBackgroundTask(withName: "PhotoLibraryScan")` selama scan aktif untuk mencegah Auto-Lock (mis. Low Power Mode 30 detik) memutus scan.
- **Anti Mid-Scan Restart (`PHPhotoLibraryChangeObserver`):**
  - `PhotoLibraryService` menyimpan `lastFetchResult` dan mengecek `changeInstance.changeDetails(for: fetchResult)`. Event iCloud metadata/thumbnail sync tanpa `insertedObjects`/`removedObjects` diabaikan total.
  - `GalleryViewModel` tidak pernah memutus scan yang sedang berjalan (`startScan(forceRestart: false)`). Jika ada perubahan eksternal asli saat scan aktif, `hasPendingExternalChange` diantrekan lalu di-debounce `1.5` detik setelah scan selesai. `suppressNextObserverRescan` mencegah rescan penuh sesaat setelah app sendiri menghapus aset.

### 5.2 Caching Thumbnail & Pratinjau (`PhotoThumbnailCache.swift`, `MediaThumbnailView.swift`)

- Menggunakan `PHCachingImageManager` (`allowsCachingHighQualityImages = false`, `deliveryMode = .opportunistic`, `resizeMode = .fast`, `isNetworkAccessAllowed = true`).
- **Sliding-Window Preheating:** `updatePreheatWindow(assets:targetSize:)` menghitung diff antara aset sebelumnya (`preheatedAssetsByID`) dan jendela aktif (`index - 6` s/d `index + 15`), memanggil `stopCachingImages` untuk item yang keluar layar dan `startCachingImages` hanya untuk item baru. Otomatis dibersihkan saat ganti `displayMode` atau `didReceiveMemoryWarningNotification`.
- **Pencegahan Leak di Cell:** `MediaThumbnailView` tidak mengobservasi `GalleryViewModel`; ia membatalkan `PHImageRequestID`, mengosongkan `loadedItemID = nil`, dan melepaskan `UIImage` di `onDisappear` sehingga callback async terlambat tidak memicu retain cycle atau ghost image.
- **On-Demand Full Media & Video:** Menyediakan `requestFullResolutionImage` (`PHImageManagerMaximumSize`, progress handler iCloud), `requestPlayerItem` (`PHVideoRequestOptions`), dan `inspectMetadata` (`PHAssetResource.originalFilename` + `AVAsset.loadTracks(withMediaType: .video)` untuk `nominalFrameRate`).

---

## 6. Sistem Desain & Seluruh Fitur UI/UX

- **Estetika & Warna (Light & Dark Mode Native):**
  - Latar utama: `Color(UIColor.systemGroupedBackground)`, kartu: `Color(UIColor.secondarySystemGroupedBackground)`.
  - Aksen aktif & seleksi: System Blue (`Color(UIColor.systemBlue)`).
  - Aksi hapus: System Red (`Color(UIColor.systemRed)`).
  - Segmen Storage Bar: Video (`systemBlue`), Foto (`systemTeal`), Live Photo (`systemIndigo`), Screenshot (`systemOrange`), Rekam Layar (`systemPink`).
  - Tipografi: SF Pro dengan `.monospacedDigit()` pada semua ukuran file, durasi, tanggal pendek, dan penghitung item.
  - Haptic Feedback: `UISelectionFeedbackGenerator` pada seleksi/filter/toggle, `UIImpactFeedbackGenerator(.medium)` pada long-press preview, `UINotificationFeedbackGenerator(.success)` saat scan selesai & hapus berhasil.
- **Alur Layar:**
  1. **`PermissionView`:** Layar onboarding/izin berbahasa Indonesia ramah awam untuk state `.notDetermined`, `.denied` (deep link ke iOS Settings), dan `.restricted`.
  2. **`GalleryView` + `StorageHeaderView`:**
     - Banner akses terbatas (`.limited`) dengan tombol `"Atur"` (`presentLimitedLibraryPicker`).
     - Kartu ringkasan yang dapat dilipat (`chevron.up`/`chevron.down`) menampilkan ukuran terfilter, bar segmen warna-warni, legend kategori, dan progress scan.
     - Banner tips 1-baris yang dapat ditutup permanen (`@AppStorage("hasDismissedUsageTip")`).
     - Toolbar atas: `"Pilih"` / `"Batal Pilih"` (atau `"Selesai"`), toggle Grid 3-Kolom (`square.grid.3x3`) ↔ Daftar Detail (`list.bullet`), dan menu Rescan (`Segarkan Cepat` / `Scan Ulang Total`).
  3. **`StickyFilterBarView` (Ramah Awam + Power User):**
     - **Baris 1 (Pintasan Cepat 1-Tap):** `Semua`, `Video Besar` (`videos` + `> 50 MB` + `Terbesar`), `> 100 MB`, `Screenshot`, `Rekam Layar`, `Live Photo`, `Foto`.
     - **Baris 2 (Kontrol Ringkas):** Mode waktu (`Semua`, `Per Bulan`, `Per Hari`), menu `Urutkan` (`Terbesar`, `Terkecil`, `Terbaru`, `Terlama`), tombol `Filter` (membuka baris ke-3 lanjutan: `Ukuran` preset & custom MB, `Pilih Tanggal` via `DateRangeSheetView`, toggle `Semua + iCloud` vs `Di iPhone Saja`, dan dropdown tipe media lengkap), serta tombol `Reset`.
  4. **Grid Adaptif (3/4/5 Kolom) & Daftar Detail (`MediaCollectionViews`, `GridDragSelectionSupport`):**
     - **Interaksi Alami ala Apple Photos:** Pada mode normal, ketuk langsung membuka Full-Screen Quick Preview; tahan (long-press `0.32s`) atau ketuk `"Pilih"` masuk ke mode multi-seleksi.
     - **Drag-to-Select & Pinch-to-Zoom:** Di mode seleksi, geser horizontal/diagonal melintasi thumbnail memilih/membatalkan banyak item sekaligus dengan auto-scroll tepi atas/bawah dan haptic ringan. Cubit (pinch) atau gunakan menu toolbar untuk berpindah kepadatan grid **3, 4, atau 5 kolom** (`GridDensity`).
     - **List:** Kartu detail menampilkan resolusi (`px`), durasi, tanggal+jam, status `Di iPhone` vs `iCloud`, dan ukuran tebal.
     - **Header Seksi (`Per Bulan` / `Per Hari`):** Sticky header (`pinnedViews: [.sectionHeaders]`) berisi judul tanggal, jumlah item, total ukuran, dan tombol `Pilih Semua` / `Batal Semua` per seksi.
  5. **Seleksi Persisten & Floating Bar (`SelectionOverlayViews`):**
     - Seleksi tersimpan di `selectedItemIDs` dan **tetap bertahan saat berpindah antar-filter**.
     - Floating capsule `.ultraThinMaterial` di bawah layar menampilkan `"[X] Dipilih • [Total]"` dan tombol merah `"Cek & Hapus"`.
  6. **Review Basket (`ReviewBasketSheetView`):**
     - Modal `.sheet` menampilkan seluruh item terpilih (di semua filter) terurut terbesar. Uncheck hanya menandai non-aktif tanpa menghilangkan baris agar mudah dicentang kembali jika salah tap. Menampilkan catatan keamanan 30 hari *Recently Deleted* dan tombol merah `"Hapus [X] Item (Kosongkan [Y])"`.
     - Eksekusi via `PHPhotoLibrary.performChanges { PHAssetChangeRequest.deleteAssets(...) }`, langsung memperbarui state lokal & menghapus entri cache tanpa rescan ulang, serta memunculkan toast atas `.ultraThinMaterial` `"Berhasil mengosongkan [Y]!"`.
  7. **Full-Screen Quick Preview (`MediaPreviewSheetView`):**
     - `.fullScreenCover` berlatar hitam dengan `ZoomableImageView` (`UIScrollView` pinch 1×–5× + double-tap 2.5×), native `AVKit.VideoPlayer` untuk video/screen recording (beserta progress unduhan iCloud), tombol navigasi Previous/Next (`<` / `>`) + indikator `index/total`, toggle `"Pilih untuk Dihapus"` / `"Dipilih untuk Dihapus"`, serta panel metadata (`originalFilename`, ukuran + exact bytes, resolusi, `fps`, tanggal, status lokal/iCloud).

---

## 7. Unit Tests & Status Verifikasi

[`StorageAnalyzerTests/GalleryViewModelTests.swift`](StorageAnalyzerTests/GalleryViewModelTests.swift) mencakup 10 skenario test dengan mock services (`MockPhotoLibraryService`, `MockThumbnailCache`):
1. `testAuthorizationStateMapping`
2. `testMultiDimensionalFilteringAndSorting`
3. `testTimeGroupingAndSectionSelectAll`
4. `testPersistentSelectionAcrossFiltersAndDeletionFeedback`
5. `testMetadataFormattingAndDisplayModeCacheEviction`
6. `testScanDoesNotRestartMidScanWhenNotForced`
7. `testSmartCleanupShortcuts`
8. `testInstantCacheHydrationAndDeltaSync`
9. `testScanMetadataCacheRoundTrip`
10. `testGridDensityAndDragSelectionHelpers`

**Status Verifikasi Teraktual:**
- Build release unsigned `.ipa` via GitHub Actions (`macos-15`, Xcode 26.3) pada commit `8ec6273` terverifikasi sukses (`StorageAnalyzer-ipa`).
- `StorageAnalyzerTests` belum dijalankan di CI maupun di Windows lokal.

---

## 8. Peluang Pengembangan Selanjutnya

1. **Tambahkan `xcodebuild test` di GitHub Actions** (`.github/workflows/build-ipa.yml`): Jalankan `StorageAnalyzerTests` otomatis pada iOS Simulator setiap push/PR.
2. **Deteksi Foto Duplikat / Mirip & Blur:** Integrasikan framework `Vision` (`VNGenerateImageFeaturePrintRequest`) on-device untuk mengelompokkan foto burst/kembar dengan sekali pilih.
3. **Playback Live Photo Asli di Preview:** Tambahkan opsi `PHLivePhotoView` (`PhotosUI`) pada `MediaPreviewSheetView` selain zoom gambar diam.
4. **Lokalisasi Terpusat (`Localizable.strings`):** Satukan string Bahasa Indonesia di Views dan fallback bahasa Inggris di `FilterModels.swift` / `MediaItem.swift` ke `Localizable.strings` (ID + EN).
5. **Kompresi Video Besar (`AVAssetExportSession`):** Berikan opsi kompres video besar (simpan salinan hemat + hapus video asli) sebagai alternatif selain hapus permanen.
6. **Sinkronisasi `isLocallyAvailable` pada Cache:** Tambahkan TTL parsial atau refresh status lokal vs iCloud di background agar perubahan *Optimize iPhone Storage* tanpa perubahan `modificationDate` ikut ter-update tanpa perlu *Scan Ulang Total*.
