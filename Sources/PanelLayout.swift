import Foundation
import CoreGraphics

/// All rectangles are in AppKit screen coordinates, where y increases upward.
enum PanelLayout {
    static let width: CGFloat = 350
    static let gap: CGFloat = 4

    static func frame(anchor: CGRect, visible: CGRect, contentHeight: CGFloat) -> CGRect? {
        let top = min(anchor.minY, visible.maxY) - gap
        let height = min(ceil(contentHeight), top - visible.minY - gap)
        let width = min(width, visible.width - 2 * gap)
        guard height > 0, width > 0 else { return nil }

        let centered = (anchor.midX - width / 2).rounded()
        let x = min(max(centered, visible.minX + gap), visible.maxX - gap - width)
        return CGRect(x: x, y: top - height, width: width, height: height)
    }
}
