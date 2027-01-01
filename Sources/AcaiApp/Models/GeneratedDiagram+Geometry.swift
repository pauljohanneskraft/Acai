import AcaiAppModel
import CoreGraphics

// Here rather than in AcaiAppModel: optimizing them across modules crashes the compiler of Xcode 27.3.
extension GeneratedDiagram.NodePosition {
    init(point: CGPoint) {
        self.init(x: point.x, y: point.y)
    }

    var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
}

extension GeneratedDiagram.NodeSize {
    init(size: CGSize) {
        self.init(width: size.width, height: size.height)
    }

    var cgSize: CGSize {
        CGSize(width: width, height: height)
    }
}
