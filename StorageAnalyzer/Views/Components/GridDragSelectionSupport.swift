import SwiftUI

/// PreferenceKey tracking visible grid cell frames in `"GalleryScroll"` coordinate space for drag-to-select.
struct VisibleCellFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Non-observable hit-test, preheat throttle, and drag-session store so geometry updates
/// during scrolling trigger zero SwiftUI redraws and hit-testing stays O(1).
final class GridHitTestStore {
    var visibleFrames: [String: CGRect] = [:]
    var isDraggingSelection: Bool = false
    var targetSelectionValue: Bool = true
    var lastHitIndex: Int?
    var lastDragPoint: CGPoint = .zero

    private(set) var dragOrderedItems: [MediaItem] = []
    private var dragIndexByID: [String: Int] = [:]

    private var lastPreheatSectionID: String?
    private var lastPreheatIndex: Int = -1000
    private var lastPreheatTargetSize: CGSize = .zero

    func prepareDragSession(orderedItems: [MediaItem]) {
        dragOrderedItems = orderedItems
        var map: [String: Int] = [:]
        map.reserveCapacity(orderedItems.count)
        for (idx, item) in orderedItems.enumerated() {
            map[item.id] = idx
        }
        dragIndexByID = map
    }

    func dragIndex(of id: String) -> Int? {
        dragIndexByID[id]
    }

    func itemID(at point: CGPoint) -> String? {
        for (id, frame) in visibleFrames where frame.contains(point) {
            return id
        }
        return nil
    }

    func shouldPreheat(sectionID: String, index: Int, targetSize: CGSize, minStep: Int) -> Bool {
        if lastPreheatSectionID != sectionID ||
            lastPreheatTargetSize != targetSize ||
            abs(index - lastPreheatIndex) >= max(1, minStep) {
            lastPreheatSectionID = sectionID
            lastPreheatIndex = index
            lastPreheatTargetSize = targetSize
            return true
        }
        return false
    }

    func resetDrag() {
        isDraggingSelection = false
        lastHitIndex = nil
        lastDragPoint = .zero
        dragOrderedItems = []
        dragIndexByID.removeAll()
    }
}
