import CoreGraphics
import PencilKit
import UIKit

/// Recognized geometric shapes produced by Draw & Hold (Hold-to-Snap).
enum RecognizedShape: Sendable {
    case line(start: CGPoint, end: CGPoint)
    case ellipse(center: CGPoint, radiusX: CGFloat, radiusY: CGFloat, isCircle: Bool)
    case polygon(vertices: [CGPoint]) // Triangle (3) or Rectangle/Square (4)

    /// Generates an evenly spaced polyline in canonical canvas coordinates suitable for both
    /// live preview (`CGPath`) and crisp `PKStroke` construction.
    func sampleStrokePoints(step: CGFloat = 4.0) -> [CGPoint] {
        switch self {
        case .line(let start, let end):
            return Self.interpolateSegment(from: start, to: end, step: step, includeEnd: true)

        case .ellipse(let center, let rx, let ry, _):
            let approxPerimeter = CGFloat.pi * (3 * (rx + ry) - sqrt(max((3 * rx + ry) * (rx + 3 * ry), 0)))
            let count = max(Int((approxPerimeter / max(step, 2.0)).rounded()), 48)
            let clampedCount = min(count, 240)
            var result: [CGPoint] = []
            result.reserveCapacity(clampedCount + 2)
            for i in 0...clampedCount {
                let angle = (CGFloat(i) / CGFloat(clampedCount)) * (.pi * 2.0)
                let pt = CGPoint(
                    x: center.x + cos(angle) * rx,
                    y: center.y + sin(angle) * ry
                )
                result.append(pt)
            }
            return result

        case .polygon(let vertices):
            guard vertices.count >= 3 else { return vertices }
            var result: [CGPoint] = []
            for i in 0..<vertices.count {
                let a = vertices[i]
                let b = vertices[(i + 1) % vertices.count]
                let seg = Self.interpolateSegment(from: a, to: b, step: step, includeEnd: false)
                // Add crisp corner anchor at vertex to avoid PencilKit spline rounding corners
                if !result.isEmpty {
                    result.append(a)
                }
                result.append(contentsOf: seg)
                result.append(b)
            }
            if let first = vertices.first {
                result.append(first)
            }
            return result
        }
    }

    func makePreviewCGPath(zoomScale: CGFloat) -> CGPath {
        let path = CGMutablePath()
        switch self {
        case .line(let start, let end):
            path.move(to: CGPoint(x: start.x * zoomScale, y: start.y * zoomScale))
            path.addLine(to: CGPoint(x: end.x * zoomScale, y: end.y * zoomScale))

        case .ellipse(let center, let rx, let ry, _):
            let rect = CGRect(
                x: (center.x - rx) * zoomScale,
                y: (center.y - ry) * zoomScale,
                width: rx * 2 * zoomScale,
                height: ry * 2 * zoomScale
            )
            path.addEllipse(in: rect)

        case .polygon(let vertices):
            guard let first = vertices.first else { break }
            path.move(to: CGPoint(x: first.x * zoomScale, y: first.y * zoomScale))
            for v in vertices.dropFirst() {
                path.addLine(to: CGPoint(x: v.x * zoomScale, y: v.y * zoomScale))
            }
            path.closeSubpath()
        }
        return path
    }

    private static func interpolateSegment(
        from a: CGPoint,
        to b: CGPoint,
        step: CGFloat,
        includeEnd: Bool
    ) -> [CGPoint] {
        let dist = hypot(b.x - a.x, b.y - a.y)
        let steps = max(Int((dist / max(step, 2.0)).rounded()), 4)
        let clampedSteps = min(steps, 180)
        var pts: [CGPoint] = []
        pts.reserveCapacity(clampedSteps + 1)
        let endIndex = includeEnd ? clampedSteps : (clampedSteps - 1)
        for i in 0...max(endIndex, 0) {
            let t = CGFloat(i) / CGFloat(clampedSteps)
            pts.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return pts
    }
}

/// Fast, lightweight O(N) geometric shape recognizer and `PKStroke` generator for Draw & Hold.
/// Recognizes straight lines, circles/ellipses, rectangles/squares, and triangles without blocking the Main Thread.
enum ShapeSnapEngine {
    /// Analyzes raw freehand points (in canonical canvas coordinates) and returns a snapped shape if recognized.
    static func recognize(points rawPoints: [CGPoint]) -> RecognizedShape? {
        guard rawPoints.count >= 6 else { return nil }

        // Downsample to at most 160 points so geometry math always finishes in <0.5ms
        let points = downsample(rawPoints, maxCount: 160)
        let totalLength = pathLength(points)
        guard totalLength >= 36 else { return nil }

        let bbox = boundingBox(of: points)
        let diagonal = hypot(bbox.width, bbox.height)
        guard diagonal >= 20 else { return nil }

        guard let first = points.first, let last = points.last else { return nil }

        // 1. Straight Line Check
        let chord = hypot(last.x - first.x, last.y - first.y)
        if chord >= 30 {
            let lengthRatio = totalLength / chord
            if lengthRatio <= 1.13 {
                let maxDev = maxDistanceToSegment(points: points, a: first, b: last)
                if maxDev <= max(10.0, chord * 0.068) {
                    let (snappedStart, snappedEnd) = snapAxisIfClose(start: first, end: last)
                    return .line(start: snappedStart, end: snappedEnd)
                }
            }
        }

        // 2. Closed Shape Check (Circle/Ellipse, Triangle, Rectangle/Square)
        let closeDistance = hypot(last.x - first.x, last.y - first.y)
        let isClosed = closeDistance <= max(40.0, diagonal * 0.30) && totalLength >= diagonal * 1.85
        guard isClosed, bbox.width >= 18, bbox.height >= 18 else {
            return nil
        }

        // Compute ellipse fit metrics early so we can disambiguate rounded rectangles vs circles cleanly
        let ellipseFit = evaluateEllipseFit(points: points, bbox: bbox)

        // 3. Polygon Corner Detection (Ramer–Douglas–Peucker + corner consolidation)
        if let polygon = detectPolygon(points: points, diagonal: diagonal) {
            // If ellipse fit is dramatically tighter than polygon (e.g., hand-drawn circle simplified to 4 corners), prefer ellipse
            if ellipseFit.isValid && ellipseFit.meanError < 0.085 && polygon.meanError > max(8.0, diagonal * 0.045) {
                return ellipseFit.shape
            }
            return polygon.shape
        }

        // 4. Circle / Ellipse fallback
        if ellipseFit.isValid {
            return ellipseFit.shape
        }

        return nil
    }

    /// Creates a clean `PKStroke` matching the exact ink, color, thickness, opacity, and transform of `template`.
    static func makeSnappedStroke(
        for shape: RecognizedShape,
        matching template: PKStroke
    ) -> PKStroke {
        let sampled = shape.sampleStrokePoints(step: 4.5)
        let stats = extractStyleStats(from: template)

        var controlPoints: [PKStrokePoint] = []
        controlPoints.reserveCapacity(sampled.count)

        let timeStep: TimeInterval = 0.004
        for (index, location) in sampled.enumerated() {
            let pt = PKStrokePoint(
                location: location,
                timeOffset: TimeInterval(index) * timeStep,
                size: stats.size,
                opacity: stats.opacity,
                force: stats.force,
                azimuth: stats.azimuth,
                altitude: stats.altitude
            )
            controlPoints.append(pt)
        }

        let path = PKStrokePath(controlPoints: controlPoints, creationDate: Date())
        return PKStroke(
            ink: template.ink,
            path: path,
            transform: template.transform,
            mask: nil
        )
    }

    /// Extracts canonical point coordinates from a finalized `PKStroke` (transformed into drawing space).
    static func extractPoints(from stroke: PKStroke) -> [CGPoint] {
        let transform = stroke.transform
        var pts: [CGPoint] = []
        pts.reserveCapacity(stroke.path.count)
        for pt in stroke.path {
            pts.append(pt.location.applying(transform))
        }
        return pts
    }

    // MARK: - Line Snapping

    private static func snapAxisIfClose(start: CGPoint, end: CGPoint) -> (CGPoint, CGPoint) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let angle = abs(atan2(dy, dx))
        let snapThreshold: CGFloat = 4.5 * .pi / 180.0

        // Near horizontal
        if angle <= snapThreshold || abs(angle - .pi) <= snapThreshold {
            let midY = (start.y + end.y) * 0.5
            return (CGPoint(x: start.x, y: midY), CGPoint(x: end.x, y: midY))
        }
        // Near vertical
        if abs(angle - .pi * 0.5) <= snapThreshold {
            let midX = (start.x + end.x) * 0.5
            return (CGPoint(x: midX, y: start.y), CGPoint(x: midX, y: end.y))
        }
        return (start, end)
    }

    // MARK: - Ellipse / Circle Evaluation

    private struct EllipseFitResult {
        let isValid: Bool
        let meanError: CGFloat
        let shape: RecognizedShape
    }

    private static func evaluateEllipseFit(points: [CGPoint], bbox: CGRect) -> EllipseFitResult {
        let center = CGPoint(x: bbox.midX, y: bbox.midY)
        let rx = max(bbox.width * 0.5, 1)
        let ry = max(bbox.height * 0.5, 1)

        var sumErr: CGFloat = 0
        var maxErr: CGFloat = 0
        for p in points {
            let nx = (p.x - center.x) / rx
            let ny = (p.y - center.y) / ry
            let err = abs(hypot(nx, ny) - 1.0)
            sumErr += err
            if err > maxErr { maxErr = err }
        }

        let meanErr = sumErr / CGFloat(max(points.count, 1))
        let isValid = meanErr <= 0.165 && maxErr <= 0.36

        let aspectRatio = min(rx, ry) / max(rx, ry)
        if aspectRatio >= 0.84 {
            let radius = (rx + ry) * 0.5
            return EllipseFitResult(
                isValid: isValid,
                meanError: meanErr,
                shape: .ellipse(center: center, radiusX: radius, radiusY: radius, isCircle: true)
            )
        } else {
            return EllipseFitResult(
                isValid: isValid,
                meanError: meanErr,
                shape: .ellipse(center: center, radiusX: rx, radiusY: ry, isCircle: false)
            )
        }
    }

    // MARK: - Polygon Detection (Triangle & Rectangle / Square)

    private struct PolygonFitResult {
        let shape: RecognizedShape
        let meanError: CGFloat
    }

    private static func detectPolygon(points: [CGPoint], diagonal: CGFloat) -> PolygonFitResult? {
        // Close the loop explicitly for simplification
        var closed = points
        if let first = points.first, let last = points.last, hypot(first.x - last.x, first.y - last.y) > 2 {
            closed.append(first)
        }

        let epsilon = max(11.0, diagonal * 0.055)
        var simplified = ramerDouglasPeucker(closed, epsilon: epsilon)
        // Drop duplicate closing endpoint
        if simplified.count > 1,
           let first = simplified.first,
           let last = simplified.last,
           hypot(first.x - last.x, first.y - last.y) < max(16.0, diagonal * 0.12) {
            simplified.removeLast()
        }

        // Merge vertices that are too close together and strip nearly-collinear vertices (> 150 deg)
        simplified = consolidatePolygonVertices(simplified, minEdgeLength: max(18.0, diagonal * 0.12))

        guard simplified.count == 3 || simplified.count == 4 else {
            return nil
        }

        // Verify raw stroke hugs the candidate polygon edges closely
        let meanEdgeDist = meanDistanceToPolygon(points: points, vertices: simplified)
        guard meanEdgeDist <= max(10.0, diagonal * 0.072) else {
            return nil
        }

        if simplified.count == 3 {
            // Ensure triangle is non-degenerate
            let area = abs(
                (simplified[1].x - simplified[0].x) * (simplified[2].y - simplified[0].y)
                - (simplified[2].x - simplified[0].x) * (simplified[1].y - simplified[0].y)
            ) * 0.5
            guard area >= diagonal * diagonal * 0.04 else { return nil }
            return PolygonFitResult(shape: .polygon(vertices: simplified), meanError: meanEdgeDist)
        }

        // 4 vertices -> verify rectangle-like interior angles (55°...125°)
        for i in 0..<4 {
            let prev = simplified[(i + 3) % 4]
            let curr = simplified[i]
            let next = simplified[(i + 1) % 4]
            let angleDeg = interiorAngleDegrees(prev: prev, curr: curr, next: next)
            if angleDeg < 55 || angleDeg > 125 {
                return nil
            }
        }

        let cleanRectVertices = buildCleanRectangle(from: simplified, rawPoints: points)
        return PolygonFitResult(shape: .polygon(vertices: cleanRectVertices), meanError: meanEdgeDist)
    }

    private static func buildCleanRectangle(from quad: [CGPoint], rawPoints: [CGPoint]) -> [CGPoint] {
        // Compute dominant edge orientation from the longest edge
        var bestAngle: CGFloat = 0
        var longestEdge: CGFloat = -1
        for i in 0..<quad.count {
            let a = quad[i]
            let b = quad[(i + 1) % quad.count]
            let len = hypot(b.x - a.x, b.y - a.y)
            if len > longestEdge {
                longestEdge = len
                bestAngle = atan2(b.y - a.y, b.x - a.x)
            }
        }

        // Normalize angle to [-pi/4, pi/4]
        while bestAngle > .pi / 4 { bestAngle -= .pi / 2 }
        while bestAngle < -.pi / 4 { bestAngle += .pi / 2 }

        // Snap near-axis-aligned rectangles (< 11 deg) cleanly to 0 deg
        if abs(bestAngle) < (11.0 * .pi / 180.0) {
            bestAngle = 0
        }

        // Project raw points into the rectangle's local coordinate frame
        let cosA = cos(-bestAngle)
        let sinA = sin(-bestAngle)

        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        for p in rawPoints {
            let rx = p.x * cosA - p.y * sinA
            let ry = p.x * sinA + p.y * cosA
            if rx < minX { minX = rx }
            if rx > maxX { maxX = rx }
            if ry < minY { minY = ry }
            if ry > maxY { maxY = ry }
        }

        var w = maxX - minX
        var h = maxY - minY
        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5

        // Snap nearly-square rectangles to a perfect square
        let ratio = min(w, h) / max(w, h, 1)
        if ratio >= 0.85 {
            let side = (w + h) * 0.5
            w = side
            h = side
        }

        let localCorners = [
            CGPoint(x: cx - w * 0.5, y: cy - h * 0.5),
            CGPoint(x: cx + w * 0.5, y: cy - h * 0.5),
            CGPoint(x: cx + w * 0.5, y: cy + h * 0.5),
            CGPoint(x: cx - w * 0.5, y: cy + h * 0.5)
        ]

        // Rotate back into canvas coordinates
        let invCos = cos(bestAngle)
        let invSin = sin(bestAngle)
        return localCorners.map { c in
            CGPoint(
                x: c.x * invCos - c.y * invSin,
                y: c.x * invSin + c.y * invCos
            )
        }
    }

    private static func consolidatePolygonVertices(
        _ input: [CGPoint],
        minEdgeLength: CGFloat
    ) -> [CGPoint] {
        var verts = input
        var changed = true
        var guardIterations = 0

        while changed && verts.count > 3 && guardIterations < 16 {
            changed = false
            guardIterations += 1

            // Remove tiny duplicate edges
            var i = 0
            while i < verts.count && verts.count > 3 {
                let nextIdx = (i + 1) % verts.count
                let d = hypot(verts[nextIdx].x - verts[i].x, verts[nextIdx].y - verts[i].y)
                if d < minEdgeLength {
                    verts[i] = CGPoint(
                        x: (verts[i].x + verts[nextIdx].x) * 0.5,
                        y: (verts[i].y + verts[nextIdx].y) * 0.5
                    )
                    verts.remove(at: nextIdx)
                    changed = true
                    break
                }
                i += 1
            }

            if changed { continue }

            // Remove nearly-collinear vertices (> 150 degrees)
            for idx in 0..<verts.count where verts.count > 3 {
                let prev = verts[(idx + verts.count - 1) % verts.count]
                let curr = verts[idx]
                let next = verts[(idx + 1) % verts.count]
                if interiorAngleDegrees(prev: prev, curr: curr, next: next) > 150 {
                    verts.remove(at: idx)
                    changed = true
                    break
                }
            }
        }
        return verts
    }

    private static func ramerDouglasPeucker(_ points: [CGPoint], epsilon: CGFloat) -> [CGPoint] {
        guard points.count > 2, let first = points.first, let last = points.last else {
            return points
        }

        var maxDist: CGFloat = 0
        var splitIndex = 0
        for i in 1..<(points.count - 1) {
            let d = perpendicularDistance(point: points[i], segmentStart: first, segmentEnd: last)
            if d > maxDist {
                maxDist = d
                splitIndex = i
            }
        }

        if maxDist > epsilon {
            let left = ramerDouglasPeucker(Array(points[0...splitIndex]), epsilon: epsilon)
            let right = ramerDouglasPeucker(Array(points[splitIndex..<points.count]), epsilon: epsilon)
            return Array(left.dropLast()) + right
        } else {
            return [first, last]
        }
    }

    // MARK: - Style & Geometry Helpers

    private struct StrokeStyleStats {
        let size: CGSize
        let opacity: CGFloat
        let force: CGFloat
        let azimuth: CGFloat
        let altitude: CGFloat
    }

    private static func extractStyleStats(from stroke: PKStroke) -> StrokeStyleStats {
        guard stroke.path.count > 0 else {
            return StrokeStyleStats(
                size: CGSize(width: 3.0, height: 3.0),
                opacity: 1.0,
                force: 1.0,
                azimuth: 0,
                altitude: .pi / 2
            )
        }
        var widths: [CGFloat] = []
        var heights: [CGFloat] = []
        var opacities: [CGFloat] = []
        var forces: [CGFloat] = []
        widths.reserveCapacity(stroke.path.count)
        heights.reserveCapacity(stroke.path.count)
        opacities.reserveCapacity(stroke.path.count)
        forces.reserveCapacity(stroke.path.count)

        for pt in stroke.path {
            widths.append(pt.size.width)
            heights.append(pt.size.height)
            opacities.append(pt.opacity)
            forces.append(pt.force)
        }

        widths.sort()
        heights.sort()
        opacities.sort()
        forces.sort()

        let mid = widths.count / 2
        let midPoint = stroke.path[mid]

        return StrokeStyleStats(
            size: CGSize(width: max(widths[mid], 0.5), height: max(heights[mid], 0.5)),
            opacity: opacities[mid],
            force: max(forces[mid], 0.5),
            azimuth: midPoint.azimuth,
            altitude: midPoint.altitude
        )
    }

    private static func downsample(_ points: [CGPoint], maxCount: Int) -> [CGPoint] {
        guard points.count > maxCount, maxCount > 2 else { return points }
        var out: [CGPoint] = []
        out.reserveCapacity(maxCount)
        let step = Double(points.count - 1) / Double(maxCount - 1)
        for i in 0..<maxCount {
            let idx = min(Int((Double(i) * step).rounded()), points.count - 1)
            out.append(points[idx])
        }
        return out
    }

    private static func pathLength(_ points: [CGPoint]) -> CGFloat {
        guard points.count > 1 else { return 0 }
        var total: CGFloat = 0
        for i in 1..<points.count {
            total += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        return total
    }

    private static func boundingBox(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x, maxX = first.x
        var minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func perpendicularDistance(
        point p: CGPoint,
        segmentStart a: CGPoint,
        segmentEnd b: CGPoint
    ) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 0.0001 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }

    private static func maxDistanceToSegment(points: [CGPoint], a: CGPoint, b: CGPoint) -> CGFloat {
        var maxD: CGFloat = 0
        for p in points {
            let d = perpendicularDistance(point: p, segmentStart: a, segmentEnd: b)
            if d > maxD { maxD = d }
        }
        return maxD
    }

    private static func meanDistanceToPolygon(points: [CGPoint], vertices: [CGPoint]) -> CGFloat {
        guard !points.isEmpty, vertices.count >= 3 else { return .greatestFiniteMagnitude }
        var total: CGFloat = 0
        for p in points {
            var best = CGFloat.greatestFiniteMagnitude
            for i in 0..<vertices.count {
                let a = vertices[i]
                let b = vertices[(i + 1) % vertices.count]
                let d = perpendicularDistance(point: p, segmentStart: a, segmentEnd: b)
                if d < best { best = d }
            }
            total += best
        }
        return total / CGFloat(points.count)
    }

    private static func interiorAngleDegrees(prev: CGPoint, curr: CGPoint, next: CGPoint) -> CGFloat {
        let v1 = CGVector(dx: prev.x - curr.x, dy: prev.y - curr.y)
        let v2 = CGVector(dx: next.x - curr.x, dy: next.y - curr.y)
        let mag1 = hypot(v1.dx, v1.dy)
        let mag2 = hypot(v2.dx, v2.dy)
        guard mag1 > 0.001, mag2 > 0.001 else { return 180 }
        let dot = (v1.dx * v2.dx + v1.dy * v2.dy) / (mag1 * mag2)
        let clamped = max(-1.0, min(1.0, dot))
        return acos(clamped) * 180.0 / .pi
    }
}

// MARK: - Passive Draw & Hold Touch Monitor + Live Preview Layer

/// Completely passive gesture monitor attached to `PKCanvasView` that detects when a user draws a stroke
/// and holds the tip stationary for ~0.45s without interfering with PencilKit drawing, scrolling, or zooming.
final class DrawHoldGestureMonitor: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var canvasView: PKCanvasView?
    private let shouldTrackTool: () -> Bool
    private let onHoldShapeRecognized: (RecognizedShape) -> Void
    private let onHoldCancelled: () -> Void
    private let onStrokeTouchEnded: () -> Void

    private weak var trackedTouch: UITouch?
    private var sampledPoints: [CGPoint] = []
    private var totalPathLength: CGFloat = 0
    private var stationaryAnchor: CGPoint = .zero
    private var holdWorkItem: DispatchWorkItem?
    private var holdTriggered: Bool = false

    private let holdDuration: TimeInterval = 0.45
    private let stationaryRadiusPoints: CGFloat = 9.0
    private let cancelPreviewRadiusPoints: CGFloat = 20.0

    init(
        canvasView: PKCanvasView,
        shouldTrackTool: @escaping () -> Bool,
        onHoldShapeRecognized: @escaping (RecognizedShape) -> Void,
        onHoldCancelled: @escaping () -> Void,
        onStrokeTouchEnded: @escaping () -> Void
    ) {
        self.canvasView = canvasView
        self.shouldTrackTool = shouldTrackTool
        self.onHoldShapeRecognized = onHoldShapeRecognized
        self.onHoldCancelled = onHoldCancelled
        self.onStrokeTouchEnded = onStrokeTouchEnded
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard let canvasView, shouldTrackTool() else {
            resetTracking(notifyCancel: false)
            state = .failed
            return
        }

        // Multi-touch (pinch/zoom/scroll) cancels Draw & Hold immediately
        if (event.allTouches?.count ?? touches.count) > 1 {
            resetTracking(notifyCancel: true)
            state = .failed
            return
        }

        guard let touch = touches.first else { return }
        if canvasView.drawingPolicy == .pencilOnly && touch.type != .pencil {
            resetTracking(notifyCancel: false)
            state = .failed
            return
        }

        resetTracking(notifyCancel: true)
        trackedTouch = touch

        let screenPt = touch.location(in: canvasView)
        let canvasPt = toCanonicalCanvasPoint(screenPt, in: canvasView)
        sampledPoints = [canvasPt]
        totalPathLength = 0
        stationaryAnchor = screenPt
        holdTriggered = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let canvasView, let touch = trackedTouch, touches.contains(touch) else { return }

        if (event.allTouches?.count ?? 1) > 1 {
            resetTracking(notifyCancel: true)
            state = .failed
            return
        }

        let screenPt = touch.location(in: canvasView)
        let canvasPt = toCanonicalCanvasPoint(screenPt, in: canvasView)

        if let last = sampledPoints.last {
            let delta = hypot(canvasPt.x - last.x, canvasPt.y - last.y)
            if delta >= 1.5 {
                totalPathLength += delta
                sampledPoints.append(canvasPt)
            }
        }

        let driftFromAnchor = hypot(screenPt.x - stationaryAnchor.x, screenPt.y - stationaryAnchor.y)

        if holdTriggered {
            // If user resumes drawing far from hold point, cancel snap preview and allow normal freehand
            if driftFromAnchor > cancelPreviewRadiusPoints {
                holdTriggered = false
                stationaryAnchor = screenPt
                onHoldCancelled()
                scheduleHoldTimer()
            }
            return
        }

        if driftFromAnchor > stationaryRadiusPoints {
            stationaryAnchor = screenPt
            scheduleHoldTimer()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        holdWorkItem?.cancel()
        holdWorkItem = nil
        trackedTouch = nil
        onStrokeTouchEnded()
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        resetTracking(notifyCancel: true)
        state = .failed
    }

    private func scheduleHoldTimer() {
        holdWorkItem?.cancel()
        guard totalPathLength >= 36 else { return }

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.trackedTouch != nil, !self.holdTriggered else { return }
            let snapshot = self.sampledPoints
            guard let recognized = ShapeSnapEngine.recognize(points: snapshot) else { return }
            self.holdTriggered = true
            self.onHoldShapeRecognized(recognized)
        }
        holdWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + holdDuration, execute: item)
    }

    private func resetTracking(notifyCancel: Bool) {
        holdWorkItem?.cancel()
        holdWorkItem = nil
        trackedTouch = nil
        sampledPoints.removeAll(keepingCapacity: true)
        totalPathLength = 0
        if holdTriggered && notifyCancel {
            onHoldCancelled()
        }
        holdTriggered = false
    }

    private func toCanonicalCanvasPoint(_ pt: CGPoint, in canvasView: PKCanvasView) -> CGPoint {
        let zoom = max(canvasView.zoomScale, 0.01)
        return CGPoint(x: pt.x / zoom, y: pt.y / zoom)
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

/// Manages Draw & Hold recognition, live shape preview, haptic feedback, and replacing the finalized `PKStroke`.
@MainActor
final class DrawHoldShapeCoordinator {
    private weak var canvasView: PKCanvasView?
    private weak var toolPickerManager: WorkspaceToolPickerManager?
    private let previewLayer = CAShapeLayer()
    private let hapticGenerator = UIImpactFeedbackGenerator(style: .light)

    private var pendingShape: RecognizedShape?
    private var hasPendingCommit: Bool = false
    private var monitor: DrawHoldGestureMonitor?

    func attach(to canvasView: PKCanvasView, toolPickerManager: WorkspaceToolPickerManager?) {
        self.canvasView = canvasView
        self.toolPickerManager = toolPickerManager

        previewLayer.fillColor = UIColor.clear.cgColor
        previewLayer.lineCap = .round
        previewLayer.lineJoin = .round
        previewLayer.isHidden = true
        canvasView.layer.addSublayer(previewLayer)

        let gestureMonitor = DrawHoldGestureMonitor(
            canvasView: canvasView,
            shouldTrackTool: { [weak self] in
                guard let manager = self?.toolPickerManager else { return true }
                return manager.selectedTool.isInkingTool
            },
            onHoldShapeRecognized: { [weak self] shape in
                self?.handleHoldRecognized(shape)
            },
            onHoldCancelled: { [weak self] in
                self?.clearPendingSnap()
            },
            onStrokeTouchEnded: { [weak self] in
                self?.handleTouchEnded()
            }
        )
        self.monitor = gestureMonitor
        canvasView.addGestureRecognizer(gestureMonitor)
    }

    func updateToolPickerManager(_ manager: WorkspaceToolPickerManager?) {
        self.toolPickerManager = manager
    }

    func clearPendingSnap() {
        pendingShape = nil
        hasPendingCommit = false
        hidePreview()
    }

    private func handleHoldRecognized(_ shape: RecognizedShape) {
        guard let canvasView else { return }
        pendingShape = shape
        hasPendingCommit = true

        hapticGenerator.prepare()
        hapticGenerator.impactOccurred()

        // Show crisp live preview overlay while tip is still held down
        let zoom = max(canvasView.zoomScale, 0.01)
        let strokeColor: UIColor
        let lineWidth: CGFloat

        if let inkingTool = canvasView.tool as? PKInkingTool {
            strokeColor = inkingTool.color.withAlphaComponent(max(inkingTool.color.cgColor.alpha, 0.65))
            lineWidth = max(inkingTool.width * zoom, 1.8)
        } else {
            strokeColor = UIColor.systemBlue.withAlphaComponent(0.85)
            lineWidth = 2.5
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.strokeColor = strokeColor.cgColor
        previewLayer.lineWidth = lineWidth
        previewLayer.path = shape.makePreviewCGPath(zoomScale: zoom)
        previewLayer.isHidden = false
        CATransaction.commit()
    }

    private func handleTouchEnded() {
        hidePreview()
    }

    private func hidePreview() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.isHidden = true
        previewLayer.path = nil
        CATransaction.commit()
    }

    /// Called from `canvasViewDrawingDidChange`. If a Draw & Hold shape was locked before lift,
    /// replaces the newly committed last `PKStroke` with a clean geometric `PKStroke` matching its style.
    /// Returns `true` if a stroke replacement was applied.
    func applyPendingSnapIfNeeded(on canvasView: PKCanvasView) -> Bool {
        guard hasPendingCommit, let fallbackShape = pendingShape else {
            return false
        }

        hasPendingCommit = false
        pendingShape = nil
        hidePreview()

        var strokes = canvasView.drawing.strokes
        guard let lastStroke = strokes.last else { return false }

        // Re-recognize directly on the finalized PKStroke points (exact PencilKit coordinate space),
        // falling back to the live-recognized shape if needed.
        let finalizedPoints = ShapeSnapEngine.extractPoints(from: lastStroke)
        let finalShape = ShapeSnapEngine.recognize(points: finalizedPoints) ?? fallbackShape

        let snappedStroke = ShapeSnapEngine.makeSnappedStroke(for: finalShape, matching: lastStroke)
        strokes[strokes.count - 1] = snappedStroke
        canvasView.drawing = PKDrawing(strokes: strokes)
        return true
    }
}
