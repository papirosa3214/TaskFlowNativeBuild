import CoreGraphics

enum WorkflowPortGeometry {
    enum Side: CaseIterable {
        case top, right, bottom, left
    }

    static func sides(from source: CGRect, to target: CGRect) -> (Side, Side) {
        let dx = target.midX - source.midX
        let dy = target.midY - source.midY
        if abs(dx) > abs(dy) {
            return dx >= 0 ? (.right, .left) : (.left, .right)
        }
        return dy >= 0 ? (.bottom, .top) : (.top, .bottom)
    }

    static func point(on rect: CGRect, side: Side) -> CGPoint {
        switch side {
        case .top: CGPoint(x: rect.midX, y: rect.minY)
        case .right: CGPoint(x: rect.maxX, y: rect.midY)
        case .bottom: CGPoint(x: rect.midX, y: rect.maxY)
        case .left: CGPoint(x: rect.minX, y: rect.midY)
        }
    }
}
