import CoreGraphics
import Foundation

public enum ScreenEdge: String, Sendable { case left, right }

/// Pure geometry for the timer and its edge tag, in AppKit's bottom-left coordinates.
public enum EdgeTuck {
    public static func clamp(_ frame: CGRect, to screen: CGRect, margin: CGFloat = 4) -> CGRect {
        var result = frame
        result.origin.x = max(screen.minX + margin, min(screen.maxX - frame.width - margin, frame.minX))
        result.origin.y = max(screen.minY + margin, min(screen.maxY - frame.height - margin, frame.minY))
        return result
    }

    /// The edge a dropped timer should tuck into, if it was dropped within `tolerance` of one.
    public static func edge(for frame: CGRect, on screen: CGRect, tolerance: CGFloat) -> ScreenEdge? {
        if frame.minX <= screen.minX + tolerance { return .left }
        if frame.maxX >= screen.maxX - tolerance { return .right }
        return nil
    }

    public static func nearestEdge(for frame: CGRect, on screen: CGRect) -> ScreenEdge {
        frame.midX < screen.midX ? .left : .right
    }

    /// A frame of `size` flush with `edge`, vertically centred on `midY` where the screen allows.
    public static func flushFrame(size: CGSize, edge: ScreenEdge, midY: CGFloat, on screen: CGRect) -> CGRect {
        let x = edge == .left ? screen.minX : screen.maxX - size.width
        let y = max(screen.minY + 4, min(screen.maxY - size.height - 4, midY - size.height / 2))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

public func shortClockString(_ seconds: Double) -> String {
    let s = max(0, Int(seconds))
    return String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
}
