import SwiftUI

/// High-clarity custom SwiftUI `Path` vector silhouettes for every drawing tool.
/// Each tool has an unmistakable shape (conical ballpoint, slotted fountain nib, wide chisel highlighter,
/// wooden pencil, two-tone block eraser, dashed lasso, etc.) with active ink color on the tip.
struct CustomToolIconView: View {
    let tool: DrawingToolKind
    let inkColor: Color
    let isSelected: Bool
    var isHighlighterStraightLocked: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private var bodyTone: Color {
        colorScheme == .dark ? Color(white: 0.78) : Color(white: 0.25)
    }

    private var lightBodyTone: Color {
        colorScheme == .dark ? Color(white: 0.36) : Color(white: 0.90)
    }

    private var metalTone: Color {
        colorScheme == .dark ? Color(white: 0.62) : Color(white: 0.56)
    }

    var body: some View {
        ZStack {
            switch tool {
            case .ballpoint:
                ballpointIcon
            case .fountain:
                fountainIcon
            case .fineliner:
                finelinerIcon
            case .calligraphy:
                calligraphyIcon
            case .pencil:
                pencilIcon
            case .dashedPen:
                patternPenIcon(pattern: .dashed)
            case .dottedPen:
                patternPenIcon(pattern: .dotted)
            case .doubleLinePen:
                patternPenIcon(pattern: .doubleLine)
            case .highlighter:
                highlighterIcon
            case .crayon:
                crayonIcon
            case .watercolor:
                watercolorIcon
            case .laserPointer:
                laserPointerIcon
            case .eraser:
                eraserIcon
            case .lasso:
                lassoIcon
            }
        }
        .frame(width: 28, height: 28)
    }

    // MARK: - 1. Tükenmez Kalem (Classic Conical Ballpoint)

    private var ballpointIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Barrel body
            var barrel = Path()
            barrel.move(to: CGPoint(x: cx - 4.5, y: h * 0.44))
            barrel.addLine(to: CGPoint(x: cx + 4.5, y: h * 0.44))
            barrel.addLine(to: CGPoint(x: cx + 5.2, y: h * 0.96))
            barrel.addLine(to: CGPoint(x: cx - 5.2, y: h * 0.96))
            barrel.closeSubpath()
            ctx.fill(barrel, with: .color(bodyTone))

            // Colored grip band
            let band = Path(roundedRect: CGRect(x: cx - 4.8, y: h * 0.54, width: 9.6, height: 4.0), cornerRadius: 1)
            ctx.fill(band, with: .color(inkColor))

            // Metallic conical nose
            var cone = Path()
            cone.move(to: CGPoint(x: cx - 4.5, y: h * 0.44))
            cone.addLine(to: CGPoint(x: cx + 4.5, y: h * 0.44))
            cone.addLine(to: CGPoint(x: cx + 1.4, y: h * 0.16))
            cone.addLine(to: CGPoint(x: cx - 1.4, y: h * 0.16))
            cone.closeSubpath()
            ctx.fill(cone, with: .color(metalTone))

            // Ballpoint fine tip in active ink color
            var tip = Path()
            tip.move(to: CGPoint(x: cx - 1.4, y: h * 0.16))
            tip.addLine(to: CGPoint(x: cx + 1.4, y: h * 0.16))
            tip.addLine(to: CGPoint(x: cx, y: h * 0.04))
            tip.closeSubpath()
            ctx.fill(tip, with: .color(inkColor))
        }
    }

    // MARK: - 2. Dolma Kalem (Classic Slotted Fountain Nib)

    private var fountainIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Base collar
            let collar = Path(roundedRect: CGRect(x: cx - 5.2, y: h * 0.72, width: 10.4, height: h * 0.24), cornerRadius: 2)
            ctx.fill(collar, with: .color(bodyTone))

            // Gold/accent ring
            let ring = Path(CGRect(x: cx - 5.2, y: h * 0.68, width: 10.4, height: 2.2))
            ctx.fill(ring, with: .color(Color.orange.opacity(0.85)))

            // Iconic flared diamond fountain nib
            var nib = Path()
            nib.move(to: CGPoint(x: cx, y: h * 0.05))
            nib.addLine(to: CGPoint(x: cx + 6.4, y: h * 0.42))
            nib.addLine(to: CGPoint(x: cx + 4.2, y: h * 0.68))
            nib.addLine(to: CGPoint(x: cx - 4.2, y: h * 0.68))
            nib.addLine(to: CGPoint(x: cx - 6.4, y: h * 0.42))
            nib.closeSubpath()
            ctx.fill(nib, with: .color(inkColor))

            // Center nib slit
            var slit = Path()
            slit.move(to: CGPoint(x: cx, y: h * 0.07))
            slit.addLine(to: CGPoint(x: cx, y: h * 0.43))
            ctx.stroke(slit, with: .color(Color.white.opacity(0.92)), lineWidth: 1.3)

            // Breather hole
            let hole = Path(ellipseIn: CGRect(x: cx - 1.9, y: h * 0.41, width: 3.8, height: 3.8))
            ctx.fill(hole, with: .color(Color.white.opacity(0.95)))
        }
    }

    // MARK: - 3. Teknik Kalem (Stepped Fineliner Needle Tip)

    private var finelinerIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Main barrel
            let barrel = Path(roundedRect: CGRect(x: cx - 4.6, y: h * 0.52, width: 9.2, height: h * 0.44), cornerRadius: 1.5)
            ctx.fill(barrel, with: .color(bodyTone))

            // Colored technical collar
            let band = Path(CGRect(x: cx - 4.6, y: h * 0.46, width: 9.2, height: 3.4))
            ctx.fill(band, with: .color(inkColor))

            // Stepped metal drafting sleeve
            let sleeve = Path(CGRect(x: cx - 2.3, y: h * 0.26, width: 4.6, height: h * 0.20))
            ctx.fill(sleeve, with: .color(metalTone))

            // Ultra-fine needle tube
            let needle = Path(CGRect(x: cx - 0.9, y: h * 0.06, width: 1.8, height: h * 0.20))
            ctx.fill(needle, with: .color(inkColor))
        }
    }

    // MARK: - 4. Kaligrafi Kalemi (Broad Italic Chisel Nib)

    private var calligraphyIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Angled chisel nib
            var nib = Path()
            nib.move(to: CGPoint(x: cx - 5.5, y: h * 0.14))
            nib.addLine(to: CGPoint(x: cx + 4.5, y: h * 0.06))
            nib.addLine(to: CGPoint(x: cx + 6.0, y: h * 0.62))
            nib.addLine(to: CGPoint(x: cx - 4.8, y: h * 0.62))
            nib.closeSubpath()
            ctx.fill(nib, with: .color(inkColor))

            // Slit line
            var slit = Path()
            slit.move(to: CGPoint(x: cx - 0.3, y: h * 0.10))
            slit.addLine(to: CGPoint(x: cx + 0.5, y: h * 0.44))
            ctx.stroke(slit, with: .color(Color.white.opacity(0.88)), lineWidth: 1.4)

            // Handle base
            let base = Path(roundedRect: CGRect(x: cx - 5.4, y: h * 0.62, width: 11.4, height: h * 0.34), cornerRadius: 2)
            ctx.fill(base, with: .color(bodyTone))
        }
    }

    // MARK: - 5. Kurşun Kalem (Wooden Hexagonal Pencil)

    private var pencilIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Warm yellow-ochre hexagonal body
            let body = Path(CGRect(x: cx - 5.0, y: h * 0.40, width: 10.0, height: h * 0.40))
            ctx.fill(body, with: .color(Color(red: 0.95, green: 0.76, blue: 0.24)))

            // Side shading stripe
            let stripe = Path(CGRect(x: cx + 1.4, y: h * 0.40, width: 3.6, height: h * 0.40))
            ctx.fill(stripe, with: .color(Color(red: 0.85, green: 0.64, blue: 0.16)))

            // Metallic ferrule
            let ferrule = Path(CGRect(x: cx - 5.0, y: h * 0.80, width: 10.0, height: 3.2))
            ctx.fill(ferrule, with: .color(metalTone))

            // Pink pencil eraser cap
            let cap = Path(roundedRect: CGRect(x: cx - 5.0, y: h * 0.88, width: 10.0, height: h * 0.10), cornerRadius: 2)
            ctx.fill(cap, with: .color(Color(red: 0.94, green: 0.54, blue: 0.62)))

            // Sharpened wood cone
            var wood = Path()
            wood.move(to: CGPoint(x: cx - 5.0, y: h * 0.40))
            wood.addLine(to: CGPoint(x: cx + 5.0, y: h * 0.40))
            wood.addLine(to: CGPoint(x: cx, y: h * 0.05))
            wood.closeSubpath()
            ctx.fill(wood, with: .color(Color(red: 0.95, green: 0.84, blue: 0.66)))

            // Graphite / active colored lead tip
            var lead = Path()
            lead.move(to: CGPoint(x: cx - 2.1, y: h * 0.19))
            lead.addLine(to: CGPoint(x: cx + 2.1, y: h * 0.19))
            lead.addLine(to: CGPoint(x: cx, y: h * 0.05))
            lead.closeSubpath()
            ctx.fill(lead, with: .color(inkColor))
        }
    }

    // MARK: - 6, 7, 8. Pattern Pens (Dashed / Dotted / Double-Line)

    private enum LinePatternKind {
        case dashed
        case dotted
        case doubleLine
    }

    private func patternPenIcon(pattern: LinePatternKind) -> some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Sleek upper pen tip
            var cone = Path()
            cone.move(to: CGPoint(x: cx - 4.4, y: h * 0.56))
            cone.addLine(to: CGPoint(x: cx + 4.4, y: h * 0.56))
            cone.addLine(to: CGPoint(x: cx, y: h * 0.08))
            cone.closeSubpath()
            ctx.fill(cone, with: .color(bodyTone))

            var tip = Path()
            tip.move(to: CGPoint(x: cx - 2.0, y: h * 0.30))
            tip.addLine(to: CGPoint(x: cx + 2.0, y: h * 0.30))
            tip.addLine(to: CGPoint(x: cx, y: h * 0.08))
            tip.closeSubpath()
            ctx.fill(tip, with: .color(inkColor))

            // Unmistakable bottom line pattern sample
            let y = h * 0.78
            switch pattern {
            case .dashed:
                for xStart in [2.5, 11.0, 19.5] {
                    let dash = Path(roundedRect: CGRect(x: xStart, y: y - 1.5, width: 6.0, height: 3.0), cornerRadius: 1.5)
                    ctx.fill(dash, with: .color(inkColor))
                }
            case .dotted:
                for xCenter in [4.0, 10.6, 17.3, 24.0] {
                    let dot = Path(ellipseIn: CGRect(x: xCenter - 2.0, y: y - 2.0, width: 4.0, height: 4.0))
                    ctx.fill(dot, with: .color(inkColor))
                }
            case .doubleLine:
                let topBar = Path(roundedRect: CGRect(x: 2.5, y: y - 4.0, width: w - 5.0, height: 2.5), cornerRadius: 1.2)
                let botBar = Path(roundedRect: CGRect(x: 2.5, y: y + 1.5, width: w - 5.0, height: 2.5), cornerRadius: 1.2)
                ctx.fill(topBar, with: .color(inkColor))
                ctx.fill(botBar, with: .color(inkColor))
            }
        }
    }

    // MARK: - 9. Fosforlu Kalem (Wide Angled Chisel Highlighter)

    private var highlighterIcon: some View {
        ZStack(alignment: .topTrailing) {
            Canvas { ctx, size in
                let w = size.width, h = size.height
                let cx = w * 0.5

                // Soft glowing highlight halo behind chisel tip
                let glow = Path(ellipseIn: CGRect(x: cx - 9, y: 0, width: 18, height: 12))
                ctx.fill(glow, with: .color(inkColor.opacity(0.32)))

                // Wide chunky barrel
                let barrel = Path(roundedRect: CGRect(x: cx - 7.5, y: h * 0.44, width: 15.0, height: h * 0.52), cornerRadius: 2.5)
                ctx.fill(barrel, with: .color(bodyTone))

                // Bright color strip on barrel
                let labelStrip = Path(roundedRect: CGRect(x: cx - 7.5, y: h * 0.58, width: 15.0, height: 5.0), cornerRadius: 1)
                ctx.fill(labelStrip, with: .color(inkColor))

                // Tapered shoulder
                var shoulder = Path()
                shoulder.move(to: CGPoint(x: cx - 7.0, y: h * 0.44))
                shoulder.addLine(to: CGPoint(x: cx + 7.0, y: h * 0.44))
                shoulder.addLine(to: CGPoint(x: cx + 4.8, y: h * 0.28))
                shoulder.addLine(to: CGPoint(x: cx - 4.8, y: h * 0.28))
                shoulder.closeSubpath()
                ctx.fill(shoulder, with: .color(lightBodyTone))

                // Broad angled chisel felt tip in active highlighter color
                var chisel = Path()
                chisel.move(to: CGPoint(x: cx - 4.4, y: h * 0.28))
                chisel.addLine(to: CGPoint(x: cx + 4.4, y: h * 0.28))
                chisel.addLine(to: CGPoint(x: cx + 4.4, y: h * 0.08))
                chisel.addLine(to: CGPoint(x: cx - 4.4, y: h * 0.17))
                chisel.closeSubpath()
                ctx.fill(chisel, with: .color(inkColor))
            }

            if isHighlighterStraightLocked {
                Image(systemName: "ruler.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .padding(2)
                    .background(Circle().fill(Color(uiColor: .systemBackground)))
                    .offset(x: 4, y: -2)
            }
        }
    }

    // MARK: - 10. Pastel / Mum Boya (Wax Crayon)

    private var crayonIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Paper wrapper body
            let wrapper = Path(roundedRect: CGRect(x: cx - 6.0, y: h * 0.38, width: 12.0, height: h * 0.58), cornerRadius: 1.5)
            ctx.fill(wrapper, with: .color(inkColor.opacity(0.75)))

            // Classic black crayon wrapper bands
            ctx.fill(Path(CGRect(x: cx - 6.0, y: h * 0.46, width: 12.0, height: 2.5)), with: .color(Color.black.opacity(0.65)))
            ctx.fill(Path(CGRect(x: cx - 6.0, y: h * 0.78, width: 12.0, height: 2.5)), with: .color(Color.black.opacity(0.65)))

            // Center oval badge
            let oval = Path(ellipseIn: CGRect(x: cx - 3.6, y: h * 0.56, width: 7.2, height: 4.5))
            ctx.fill(oval, with: .color(Color.black.opacity(0.45)))

            // Blunt waxy conical tip
            var tip = Path()
            tip.move(to: CGPoint(x: cx - 5.5, y: h * 0.38))
            tip.addLine(to: CGPoint(x: cx + 5.5, y: h * 0.38))
            tip.addLine(to: CGPoint(x: cx + 2.3, y: h * 0.08))
            tip.addLine(to: CGPoint(x: cx - 2.3, y: h * 0.08))
            tip.closeSubpath()
            ctx.fill(tip, with: .color(inkColor))
        }
    }

    // MARK: - 11. Fırça / Suluboya (Artist Brush)

    private var watercolorIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Wooden handle
            let handle = Path(roundedRect: CGRect(x: cx - 4.0, y: h * 0.60, width: 8.0, height: h * 0.36), cornerRadius: 2)
            ctx.fill(handle, with: .color(bodyTone))

            // Metal ferrule
            let ferrule = Path(CGRect(x: cx - 4.5, y: h * 0.48, width: 9.0, height: h * 0.14))
            ctx.fill(ferrule, with: .color(metalTone))

            // Soft teardrop bristle tip
            var bristles = Path()
            bristles.move(to: CGPoint(x: cx, y: h * 0.04))
            bristles.addQuadCurve(
                to: CGPoint(x: cx + 5.2, y: h * 0.48),
                control: CGPoint(x: cx + 6.8, y: h * 0.28)
            )
            bristles.addLine(to: CGPoint(x: cx - 5.2, y: h * 0.48))
            bristles.addQuadCurve(
                to: CGPoint(x: cx, y: h * 0.04),
                control: CGPoint(x: cx - 6.8, y: h * 0.28)
            )
            bristles.closeSubpath()
            ctx.fill(bristles, with: .color(inkColor))
        }
    }

    // MARK: - 12. Lazer İşaretçi (Glowing Laser Wand)

    private var laserPointerIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w * 0.5

            // Outer radial glow dot
            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - 7.5, y: 1, width: 15, height: 15)),
                with: .color(inkColor.opacity(0.28))
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - 4.2, y: 4.3, width: 8.4, height: 8.4)),
                with: .color(inkColor)
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - 1.8, y: 6.7, width: 3.6, height: 3.6)),
                with: .color(Color.white)
            )

            // Pointer body
            let body = Path(roundedRect: CGRect(x: cx - 3.6, y: h * 0.50, width: 7.2, height: h * 0.46), cornerRadius: 2)
            ctx.fill(body, with: .color(bodyTone))

            // Laser button accent
            ctx.fill(
                Path(ellipseIn: CGRect(x: cx - 1.8, y: h * 0.64, width: 3.6, height: 3.6)),
                with: .color(inkColor)
            )
        }
    }

    // MARK: - 13. Silgi (Tilted Two-Tone Block Eraser)

    private var eraserIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height

            ctx.translateBy(x: w * 0.5, y: h * 0.5)
            ctx.rotate(by: .degrees(-28))

            // Pink rubber half (left/bottom wiping end)
            let pinkHalf = Path(roundedRect: CGRect(x: -11, y: -6.5, width: 11.5, height: 13), cornerRadius: 2.5)
            ctx.fill(pinkHalf, with: .color(Color(red: 0.96, green: 0.50, blue: 0.60)))

            // Crisp blue/white paper sleeve half (right)
            let sleeveHalf = Path(roundedRect: CGRect(x: -0.5, y: -6.5, width: 11.5, height: 13), cornerRadius: 2.5)
            ctx.fill(sleeveHalf, with: .color(Color(red: 0.28, green: 0.56, blue: 0.94)))

            // Subtle crisp border
            let outline = Path(roundedRect: CGRect(x: -11, y: -6.5, width: 22, height: 13), cornerRadius: 2.5)
            ctx.stroke(outline, with: .color(Color.primary.opacity(0.22)), lineWidth: 1.0)
        }
    }

    // MARK: - 14. Kement (Dashed Lasso Loop)

    private var lassoIcon: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height

            // Dashed elliptical lasso loop
            let loopRect = CGRect(x: 3.5, y: 3.5, width: w - 7, height: h * 0.62)
            let loop = Path(ellipseIn: loopRect)
            ctx.stroke(
                loop,
                with: .color(isSelected ? Color.accentColor : bodyTone),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, dash: [3.5, 3.0])
            )

            // Small lasso knot & tail
            let knot = Path(ellipseIn: CGRect(x: w * 0.5 - 2.3, y: h * 0.62, width: 4.6, height: 4.6))
            ctx.fill(knot, with: .color(Color.accentColor))

            var tail = Path()
            tail.move(to: CGPoint(x: w * 0.5, y: h * 0.72))
            tail.addQuadCurve(
                to: CGPoint(x: w * 0.74, y: h * 0.92),
                control: CGPoint(x: w * 0.52, y: h * 0.92)
            )
            ctx.stroke(
                tail,
                with: .color(isSelected ? Color.accentColor : bodyTone),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
            )
        }
    }
}

// MARK: - Live Stroke Preview Curve (for Big Tool Library Panel)

struct ToolStrokePreviewView: View {
    let tool: DrawingToolKind
    let color: Color
    let width: CGFloat
    let opacity: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let h = size.height
            let w = size.width
            let effectiveWidth = min(max(width * 0.55, 1.8), 11.0)

            var curve = Path()
            curve.move(to: CGPoint(x: 6, y: h * 0.62))
            curve.addCurve(
                to: CGPoint(x: w - 6, y: h * 0.42),
                control1: CGPoint(x: w * 0.34, y: h * 0.14),
                control2: CGPoint(x: w * 0.66, y: h * 0.88)
            )

            switch tool {
            case .dashedPen:
                ctx.stroke(
                    curve,
                    with: .color(color.opacity(opacity)),
                    style: StrokeStyle(lineWidth: effectiveWidth, lineCap: .round, dash: [8, 6])
                )

            case .dottedPen:
                ctx.stroke(
                    curve,
                    with: .color(color.opacity(opacity)),
                    style: StrokeStyle(lineWidth: effectiveWidth, lineCap: .round, dash: [0.5, max(effectiveWidth * 2.2, 6.5)])
                )

            case .doubleLinePen:
                let upper = curve.offsetBy(dx: 0, dy: -2.4)
                let lower = curve.offsetBy(dx: 0, dy: 2.4)
                let lineW = min(max(effectiveWidth * 0.75, 1.4), 3.0)
                ctx.stroke(upper, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: lineW, lineCap: .round))
                ctx.stroke(lower, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: lineW, lineCap: .round))

            case .laserPointer:
                ctx.stroke(curve, with: .color(color.opacity(0.35)), style: StrokeStyle(lineWidth: effectiveWidth * 2.2, lineCap: .round))
                ctx.stroke(curve, with: .color(Color.white.opacity(0.95)), style: StrokeStyle(lineWidth: max(effectiveWidth * 0.5, 1.5), lineCap: .round))

            case .highlighter:
                ctx.stroke(curve, with: .color(color.opacity(min(opacity, 0.55))), style: StrokeStyle(lineWidth: min(max(effectiveWidth * 1.4, 7), 13), lineCap: .butt))

            case .eraser:
                ctx.stroke(curve, with: .color(Color.secondary.opacity(0.35)), style: StrokeStyle(lineWidth: 6, lineCap: .round, dash: [4, 4]))

            case .lasso:
                ctx.stroke(curve, with: .color(Color.accentColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [4, 4]))

            default:
                ctx.stroke(curve, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: effectiveWidth, lineCap: .round))
            }
        }
        .frame(height: 24)
    }
}
