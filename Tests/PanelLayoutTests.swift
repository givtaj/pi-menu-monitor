import Foundation
import CoreGraphics

@main struct PanelLayoutTests {
    static func main() {
        var count = 0
        func check(_ condition: Bool, _ label: String) {
            guard condition else { fatalError(label) }
            count += 1
        }
        let visible = CGRect(x: 0, y: 65, width: 1920, height: 985)
        let button = CGRect(x: 429, y: 1053.5, width: 232, height: 23)
        func frame(_ anchor: CGRect, _ screen: CGRect, _ height: CGFloat) -> CGRect {
            guard let result = PanelLayout.frame(anchor: anchor, visible: screen, contentHeight: height)
                else { fatalError("Missing panel") }
            check(screen.contains(result), "Inside visible display")
            check(result.maxY <= anchor.minY - 4, "Below status item")
            return result
        }
        let initial = frame(button, visible, 499)
        check(initial == CGRect(x: 370, y: 547, width: 350, height: 499), "Centered, below menu bar")
        check(frame(button, visible, 850).maxY == initial.maxY, "Grow down")
        check(frame(button, visible, 190.4).height == 191, "Round up fractional content")
        check(frame(button, visible, 1800).minY == 69, "Leave room for the Dock")

        let left = CGRect(x: -1600, y: 320, width: 1550, height: 880)
        check(frame(CGRect(x: -1600, y: 1200, width: 60, height: 24), left, 350).minX == -1596, "Left display")
        check(frame(CGRect(x: -140, y: 1200, width: 90, height: 24), left, 350).maxX == -54, "Right edge")
        let lower = CGRect(x: 450, y: -1080, width: 1300, height: 1080)
        check(frame(CGRect(x: 500, y: -30, width: 220, height: 30), lower, 610).maxY == -34, "Auto-hidden menu")
        let small = CGRect(x: 20, y: 0, width: 320, height: 300)
        check(frame(CGRect(x: 40, y: 300, width: 40, height: 24), small, 700).width == 312, "Narrow display")
        check(PanelLayout.frame(anchor: .zero, visible: visible, contentHeight: 450) == nil, "No usable area")
        print("\(count) panel layout assertions passed")
    }
}
