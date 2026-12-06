import SwiftUI

/// PreferenceKey tracking visible grid cell frames in `"GalleryScroll"` coordinate space for drag-to-select.
struct VisibleCellFramesKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Non-observable hit-test and drag-session store so geometry updates during scrolling trigger zero SwiftUI redraws.
final class GridHitTestStore {
    var visibleFrames: [String: CGRect] = [:]
    var isDraggingSelection: Bool = false
    var targetSelectionValue: Bool = true
    var lastHitIndex: Int?
    var lastDragPoint: CGPoint = .zero

    func itemID(at point: CGPoint) -> String? {
        for (id, frame) in visibleFrames where frame.contains(point) {
            return id
        }
        return nil
    }

    func resetDrag() {
        isDraggingSelection = false
        lastHitIndex = nil
        lastDragPoint = .zero
    }
}
