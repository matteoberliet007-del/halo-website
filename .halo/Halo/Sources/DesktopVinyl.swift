import AppKit
import SwiftUI

enum DesktopVinylLayout {
    static let snapDistance: CGFloat = 14

    static func placed(diameter: CGFloat, center: CGPoint, in bounds: CGRect, snapping: Bool = false) -> CGRect {
        let side = min(diameter, bounds.width, bounds.height)
        let threshold = snapping ? snapDistance : 0
        return CGRect(
            x: origin(center.x - side / 2, lower: bounds.minX, upper: bounds.maxX - side, threshold: threshold),
            y: origin(center.y - side / 2, lower: bounds.minY, upper: bounds.maxY - side, threshold: threshold),
            width: side, height: side
        )
    }

    static func resized(_ frame: CGRect, to diameter: CGFloat, in bounds: CGRect) -> CGRect {
        let side = min(diameter, bounds.width, bounds.height)
        let center = CGPoint(
            x: resizedCenter(frame.midX, minimum: frame.minX, maximum: frame.maxX, lower: bounds.minX, upper: bounds.maxX, side: side),
            y: resizedCenter(frame.midY, minimum: frame.minY, maximum: frame.maxY, lower: bounds.minY, upper: bounds.maxY, side: side)
        )
        return placed(diameter: side, center: center, in: bounds)
    }

    private static func origin(_ value: CGFloat, lower: CGFloat, upper: CGFloat, threshold: CGFloat) -> CGFloat {
        let clamped = min(upper, max(lower, value))
        let lowDistance = clamped - lower
        let highDistance = upper - clamped
        if min(lowDistance, highDistance) > threshold { return clamped }
        return lowDistance <= highDistance ? lower : upper
    }

    private static func resizedCenter(_ center: CGFloat, minimum: CGFloat, maximum: CGFloat, lower: CGFloat, upper: CGFloat, side: CGFloat) -> CGFloat {
        if abs(maximum - upper) < 0.5 { return upper - side / 2 }
        if abs(minimum - lower) < 0.5 { return lower + side / 2 }
        return center
    }
}

final class DesktopVinylView: NSView {
    private let artwork: NSHostingView<VinylArtwork>
    private var dragOffset: CGPoint?
    private var dragged = false
    var reposition: ((CGPoint, CGPoint, Bool) -> Void)?

    init(model: MusicModel, rpm: Double) {
        artwork = NSHostingView(rootView: VinylArtwork(model: model, rpm: rpm))
        super.init(frame: .zero)
        artwork.sizingOptions = []
        artwork.autoresizingMask = [.width, .height]
        artwork.frame = bounds
        addSubview(artwork)
        setAccessibilityElement(true)
        setAccessibilityLabel("Vinyle du bureau")
    }

    required init?(coder: NSCoder) { nil }

    func update(model: MusicModel, rpm: Double) {
        artwork.rootView = VinylArtwork(model: model, rpm: rpm)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return hypot(local.x - bounds.midX, local.y - bounds.midY) <= min(bounds.width, bounds.height) / 2 ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let frame = window?.frame else { return }
        let pointer = NSEvent.mouseLocation
        dragOffset = CGPoint(x: frame.midX - pointer.x, y: frame.midY - pointer.y)
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragOffset else { return }
        dragged = true
        reposition?(NSEvent.mouseLocation, dragOffset, false)
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragOffset = nil; dragged = false }
        guard dragged, let dragOffset else { return }
        reposition?(NSEvent.mouseLocation, dragOffset, true)
    }
}
