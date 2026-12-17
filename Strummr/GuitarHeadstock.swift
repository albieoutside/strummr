//
//  GuitarHeadstock.swift
//  Strummr
//
//  The home screen's headstock, drawn to match the Figma design: a mahogany
//  3+3 headstock with a wavy crown, silver tuner buttons, hex-nut posts, a black
//  bell truss rod cover with three screws, and the strings fanning in to a bone nut.
//
//  Everything is drawn in "design units", the pixels of the original artwork:
//  x = 0 is the center line, y = 0 is the top of the crown and the nut starts at
//  y = 814. The neck (fretboard) is 284 units wide, so the whole drawing scales
//  from the neck width you give it.
//

import SwiftUI

struct GuitarHeadstock: View {
    /// Width of the fretboard the headstock sits on, in points.
    let neckWidth: CGFloat

    /// The size the headstock needs for a neck of this width.
    static func size(forNeckWidth neckWidth: CGFloat) -> CGSize {
        let scale = neckWidth / HeadstockArt.neckWidth
        return CGSize(width: HeadstockArt.width * scale, height: HeadstockArt.nutY * scale)
    }

    var body: some View {
        Canvas { context, size in
            let scale = size.width / HeadstockArt.width
            var art = context
            art.translateBy(x: size.width / 2, y: 0)
            art.scaleBy(x: scale, y: scale)
            HeadstockArt.draw(in: art)
        }
        .accessibilityHidden(true)
    }
}

/// The headstock's shapes and colors, in design units.
enum HeadstockArt {
    static let width: CGFloat = 692
    static let nutY: CGFloat = 814
    static let neckWidth: CGFloat = 284

    /// Left half of the outline, from the dip in the crown down to the nut.
    static let halfOutline: [CGPoint] = [
        CGPoint(x: 0, y: 15.4), CGPoint(x: -7.5, y: 15), CGPoint(x: -19.3, y: 11.3),
        CGPoint(x: -41, y: 0.3), CGPoint(x: -46.2, y: -0.4), CGPoint(x: -56.9, y: -0.1),
        CGPoint(x: -60.1, y: 1), CGPoint(x: -69.4, y: 6.1), CGPoint(x: -89.8, y: 25),
        CGPoint(x: -105.1, y: 36.3), CGPoint(x: -115.8, y: 42.3), CGPoint(x: -125.3, y: 46.6),
        CGPoint(x: -146.9, y: 53.9), CGPoint(x: -152.1, y: 54.9), CGPoint(x: -168, y: 56.8),
        CGPoint(x: -184, y: 56.7), CGPoint(x: -201.6, y: 54.5), CGPoint(x: -219.6, y: 48),
        CGPoint(x: -224.8, y: 47.2), CGPoint(x: -228.1, y: 47.6), CGPoint(x: -229.3, y: 48.4),
        CGPoint(x: -230.5, y: 51.2), CGPoint(x: -229.5, y: 63.5), CGPoint(x: -227.2, y: 77.5),
        CGPoint(x: -222.6, y: 116.3), CGPoint(x: -221.4, y: 132.2), CGPoint(x: -218.5, y: 155.1),
        CGPoint(x: -217.4, y: 176.4), CGPoint(x: -215.7, y: 188.7), CGPoint(x: -214.9, y: 199.2),
        CGPoint(x: -213.3, y: 240), CGPoint(x: -211.8, y: 259.5), CGPoint(x: -211.7, y: 282.6),
        CGPoint(x: -210.9, y: 293.2), CGPoint(x: -210.9, y: 346.7), CGPoint(x: -213.7, y: 403.3),
        CGPoint(x: -214.4, y: 430), CGPoint(x: -215.5, y: 447.7), CGPoint(x: -217.5, y: 463.6),
        CGPoint(x: -218.1, y: 479.6), CGPoint(x: -225.8, y: 541.2), CGPoint(x: -229.2, y: 560.3),
        CGPoint(x: -230.4, y: 570.8), CGPoint(x: -233, y: 578.8), CGPoint(x: -234.7, y: 592.9),
        CGPoint(x: -242, y: 625.6), CGPoint(x: -243.2, y: 637.9), CGPoint(x: -241.2, y: 642.6),
        CGPoint(x: -234, y: 650.2), CGPoint(x: -217.4, y: 662.7), CGPoint(x: -205.2, y: 672.8),
        CGPoint(x: -187.7, y: 689.8), CGPoint(x: -176.6, y: 703.1), CGPoint(x: -166.9, y: 717.6),
        CGPoint(x: -155.1, y: 739.2), CGPoint(x: -150.8, y: 750.7), CGPoint(x: -147.3, y: 762.5),
        CGPoint(x: -142.6, y: 781.3), CGPoint(x: -139.9, y: 802.5), CGPoint(x: -138.9, y: 814)
    ]

    /// One tuner button, origin at the tip of its shaft (left side; mirrored on the right).
    static let button: [CGPoint] = [
        CGPoint(x: -28, y: 54.8), CGPoint(x: -38, y: 53.8), CGPoint(x: -74, y: 45),
        CGPoint(x: -76, y: 43.8), CGPoint(x: -79.2, y: 39.5), CGPoint(x: -87.5, y: 24.5),
        CGPoint(x: -91.5, y: 10.5), CGPoint(x: -91.3, y: -9.5), CGPoint(x: -90.3, y: -15.5),
        CGPoint(x: -87.3, y: -25.5), CGPoint(x: -83.5, y: -33.5), CGPoint(x: -76, y: -44.9),
        CGPoint(x: -74, y: -47), CGPoint(x: -70.7, y: -48.5), CGPoint(x: -30, y: -55.5),
        CGPoint(x: -25, y: -54.7), CGPoint(x: -22.5, y: -51.5), CGPoint(x: -8, y: -21.7),
        CGPoint(x: -6, y: -20.2), CGPoint(x: -1.2, y: -19.5), CGPoint(x: -1.5, y: 16.5),
        CGPoint(x: -3, y: 18), CGPoint(x: -8, y: 18.1), CGPoint(x: -9.5, y: 19.5),
        CGPoint(x: -23.6, y: 48.5)
    ]

    /// Truss rod cover half-width at each height: (y, half-width).
    static let coverHalfWidths: [CGPoint] = [
        CGPoint(x: 585.5, y: 0), CGPoint(x: 587, y: 6), CGPoint(x: 590, y: 11.5),
        CGPoint(x: 594, y: 17), CGPoint(x: 602, y: 24.5), CGPoint(x: 610, y: 30.5),
        CGPoint(x: 618, y: 35.5), CGPoint(x: 626, y: 39.5), CGPoint(x: 634, y: 43),
        CGPoint(x: 650, y: 49.5), CGPoint(x: 666, y: 53.5), CGPoint(x: 682, y: 57.5),
        CGPoint(x: 698, y: 61), CGPoint(x: 714, y: 64.5), CGPoint(x: 730, y: 68),
        CGPoint(x: 750, y: 72.5), CGPoint(x: 770, y: 76.5), CGPoint(x: 790, y: 80),
        CGPoint(x: 810, y: 83), CGPoint(x: 822, y: 84.5)
    ]

    /// Tuner button shaft tips on the left (mirrored on the right), top to bottom.
    static let buttonTips = [CGPoint(x: -235.5, y: 177.5), CGPoint(x: -238.5, y: 368), CGPoint(x: -254.5, y: 560)]
    /// String posts on the left (mirrored on the right), top to bottom.
    static let posts = [CGPoint(x: -132.5, y: 202.5), CGPoint(x: -136, y: 392.5), CGPoint(x: -150, y: 583)]
    /// Which string each post holds: left posts carry D, A, low E; right posts G, B, high e.
    static let leftPostStrings = [2, 1, 0]
    static let rightPostStrings = [3, 4, 5]
    /// Truss rod cover screws.
    static let screws = [CGPoint(x: 0, y: 610), CGPoint(x: -57.5, y: 789), CGPoint(x: 57.5, y: 789)]

    // MARK: - Drawing

    static func draw(in context: GraphicsContext) {
        var ctx = context
        ctx.clip(to: Path(CGRect(x: -width / 2, y: -2, width: width, height: nutY + 2)))

        // 1. Tuner buttons and their collars sit behind the body.
        for tip in buttonTips {
            drawButton(in: ctx, at: tip, mirrored: false)
            drawButton(in: ctx, at: CGPoint(x: -tip.x, y: tip.y), mirrored: true)
        }

        // 2. The mahogany body.
        ctx.fill(outline, with: .color(Theme.headstockWood))

        // 3. Hex-nut string posts.
        for post in posts {
            drawPost(in: ctx, at: post, mirrored: false)
            drawPost(in: ctx, at: CGPoint(x: -post.x, y: post.y), mirrored: true)
        }

        // 4. Bell truss rod cover with a thin white edge, and its screws.
        let cover = coverPath
        ctx.fill(cover, with: .color(Theme.trussBlack))
        var edge = ctx
        edge.clip(to: cover)
        edge.stroke(cover, with: .color(Theme.trussEdge), lineWidth: 6)
        for screw in screws {
            drawScrew(in: ctx, at: screw)
        }

        // 5. Strings: from the hole in each post down to its slot in the nut.
        for (index, post) in posts.enumerated() {
            drawString(in: ctx, from: CGPoint(x: post.x + 17.7, y: post.y - 3.5), string: leftPostStrings[index])
            drawString(in: ctx, from: CGPoint(x: -post.x - 17.7, y: post.y - 3.5), string: rightPostStrings[index])
        }
    }

    /// Where a string crosses the nut, in design units.
    static func nutX(forString string: Int) -> CGFloat {
        -neckWidth / 2 + neckWidth * NeckGeometry.stringFractions[string]
    }

    private static func drawString(in ctx: GraphicsContext, from start: CGPoint, string: Int) {
        var path = Path()
        path.move(to: start)
        path.addLine(to: CGPoint(x: nutX(forString: string), y: nutY + 2))
        ctx.stroke(path, with: .color(Theme.stringSteel),
                   style: StrokeStyle(lineWidth: NeckGeometry.stringWidths[string], lineCap: .round))
    }

    // MARK: Shapes

    /// The full silhouette: the left half, plus the same curve mirrored on the right.
    static var outline: Path {
        Path { path in
            let left = Array(halfOutline.reversed())                         // nut → crown dip
            let right = halfOutline.dropFirst().map { CGPoint(x: -$0.x, y: $0.y) }   // dip → nut
            path.addLines(left + right)
            path.closeSubpath()
        }
    }

    static var coverPath: Path {
        Path { path in
            let left = coverHalfWidths.reversed().map { CGPoint(x: -$0.y, y: $0.x) }
            let right = coverHalfWidths.dropFirst().map { CGPoint(x: $0.y, y: $0.x) }
            path.addLines(left + right)
            path.closeSubpath()
        }
    }

    private static func polygon(_ points: [CGPoint]) -> Path {
        Path { path in
            path.addLines(points)
            path.closeSubpath()
        }
    }

    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
    }

    private static func band(_ x: CGFloat, _ y0: CGFloat, _ width: CGFloat, _ y1: CGFloat) -> Path {
        Path(CGRect(x: x, y: y0, width: width, height: y1 - y0))
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color {
        Color(red: r / 255, green: g / 255, blue: b / 255)
    }

    // MARK: Tuner button

    private static func drawButton(in context: GraphicsContext, at tip: CGPoint, mirrored: Bool) {
        var ctx = context
        ctx.translateBy(x: tip.x, y: tip.y)
        if mirrored { ctx.scaleBy(x: -1, y: 1) }

        let light = rgb(203, 205, 206)
        let mid = rgb(183, 186, 187)
        let dark = rgb(111, 114, 115)
        let darker = rgb(93, 92, 92)

        // Collar: the short metal bushing between the button and the wood.
        let collar: [(CGFloat, CGFloat, Color)] = [
            (-19.5, -14.5, rgb(130, 131, 131)), (-14.5, -5.5, light), (-5.5, -1.5, mid),
            (-1.5, 7.5, dark), (7.5, 18.5, darker),
        ]
        for (y0, y1, color) in collar {
            ctx.fill(band(6, y0, 40, y1), with: .color(color))
        }

        // The button: light top, a mid band, darker bottom, and a dark facet on the lower inside.
        var face = ctx
        face.clip(to: polygon(button))
        let faceBands: [(CGFloat, CGFloat, Color)] = [
            (-60, -18.5, light), (-18.5, 1, mid), (1, 2, rgb(140, 142, 143)), (2, 60, dark),
        ]
        for (y0, y1, color) in faceBands {
            face.fill(band(-100, y0, 110, y1), with: .color(color))
        }
        let shaftBands: [(CGFloat, CGFloat, Color)] = [
            (-22, -13.5, rgb(162, 159, 159)), (-13.5, -4.5, light), (-4.5, -0.5, mid),
            (-0.5, 8.5, dark), (8.5, 22, darker),
        ]
        for (y0, y1, color) in shaftBands {
            face.fill(band(-8.5, y0, 8.5, y1), with: .color(color))
        }
        face.fill(polygon([CGPoint(x: -14, y: 9.5), CGPoint(x: -8, y: 18.1), CGPoint(x: -9.5, y: 19.5),
                           CGPoint(x: -23.6, y: 48.5), CGPoint(x: -28, y: 54.8), CGPoint(x: -33, y: 52),
                           CGPoint(x: -16, y: 13)]),
                  with: .color(darker))
    }

    // MARK: String post

    private static func drawPost(in context: GraphicsContext, at center: CGPoint, mirrored: Bool) {
        var ctx = context
        ctx.translateBy(x: center.x, y: center.y)
        if mirrored { ctx.scaleBy(x: -1, y: 1) }

        // Soft shadow on the wood, then the washer.
        ctx.fill(circle(1, 4.5, 40.5), with: .color(Theme.headstockShadow))
        ctx.fill(circle(0, 0, 39),
                 with: .linearGradient(Gradient(stops: [
                    .init(color: rgb(208, 207, 205), location: 0),
                    .init(color: rgb(188, 188, 186), location: 0.5),
                    .init(color: rgb(140, 139, 140), location: 1),
                 ]), startPoint: CGPoint(x: 12, y: -38), endPoint: CGPoint(x: -12, y: 38)))
        ctx.stroke(circle(0, 0, 30.8), with: .color(rgb(96, 94, 94)), lineWidth: 3.4)
        ctx.fill(circle(0, 0, 29.1), with: .color(rgb(194, 194, 191)))

        // Hex nut, seen slightly from above: a dark side face under a lighter top.
        func hexagon(dropping drop: CGFloat) -> Path {
            polygon(stride(from: 0, to: 360, by: 60).map { degrees in
                let angle = Double(degrees - 7) * .pi / 180
                return CGPoint(x: 30.5 * cos(angle), y: 2.5 + drop + 0.86 * 30.5 * sin(angle))
            })
        }
        ctx.fill(hexagon(dropping: 4.5), with: .color(rgb(96, 94, 94)))
        ctx.fill(hexagon(dropping: 0),
                 with: .linearGradient(Gradient(colors: [rgb(210, 209, 208), rgb(166, 165, 165)]),
                                       startPoint: CGPoint(x: 0, y: -24), endPoint: CGPoint(x: 0, y: 28)))

        // The post's top.
        ctx.fill(circle(0, -3.5, 23.5), with: .color(rgb(158, 157, 157)))
        ctx.fill(circle(0, -4.5, 22.3), with: .color(rgb(203, 202, 200)))

        // The string hole: a dark bowl with a gray inside and a slightly sloped top edge.
        var hole = ctx
        hole.clip(to: polygon([CGPoint(x: -26, y: -17), CGPoint(x: 26, y: -10),
                               CGPoint(x: 26, y: 30), CGPoint(x: -26, y: 30)]))
        hole.fill(circle(-1, -8, 19.5), with: .color(rgb(13, 10, 9)))
        hole.fill(circle(1, -11, 19), with: .color(rgb(120, 121, 123)))
    }

    // MARK: Screw

    private static func drawScrew(in context: GraphicsContext, at center: CGPoint) {
        var ctx = context
        ctx.translateBy(x: center.x, y: center.y)
        ctx.fill(circle(0, 0, 9.3), with: .color(rgb(152, 153, 155)))
        ctx.rotate(by: .degrees(20))
        let slot = Path(CGRect(x: -5.5, y: -1.6, width: 11, height: 3.2))
        ctx.fill(slot, with: .color(rgb(86, 87, 89)))
        ctx.rotate(by: .degrees(90))
        ctx.fill(slot, with: .color(rgb(86, 87, 89)))
    }
}

#Preview {
    VStack(spacing: 0) {
        GuitarHeadstock(neckWidth: 140)
            .frame(width: GuitarHeadstock.size(forNeckWidth: 140).width,
                   height: GuitarHeadstock.size(forNeckWidth: 140).height)
        FlatFretboard(neck: NeckGeometry(width: 140, height: 160))
            .frame(width: 140, height: 160)
    }
    .padding()
    .background(Color.white)
}
