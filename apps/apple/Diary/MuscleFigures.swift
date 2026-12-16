import SwiftUI

enum MapMuscle: String, CaseIterable {
    case traps = "Traps", sideDelts = "Side Delts", frontDelts = "Front Delts", rearDelts = "Rear Delts"
    case chest = "Chest", biceps = "Biceps", triceps = "Triceps", forearms = "Forearms"
    case abs = "Abs", obliques = "Obliques", lats = "Lats", lowerBack = "Lower Back"
    case glutes = "Glutes", quadriceps = "Quadriceps", adductors = "Adductors", hamstrings = "Hamstrings", calves = "Calves"
}

/// Shared swatches sampled from the centers of the reference legend dots (sRGB).
struct MapLoadStyle {
    let label: String
    let color: Color

    private init(_ label: String, _ r: Double, _ g: Double, _ b: Double) {
        self.label = label
        self.color = Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255)
    }

    static let scale = [MapLoadStyle("Not worked", 215, 215, 215), MapLoadStyle("Light", 232, 225, 87),
                        MapLoadStyle("Moderate", 180, 238, 99), MapLoadStyle("Strong", 81, 211, 82),
                        MapLoadStyle("Max", 23, 133, 47)]
}

struct MuscleFigures: View {
    var female: Bool
    var selected: MapMuscle?
    var load: (MapMuscle) -> Int
    var onSelect: (MapMuscle?) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var atlas: FigureAtlas { female ? .female : .male }

    var body: some View {
        GeometryReader { geo in
            let scale = min(geo.size.width / 292, geo.size.height / 298)
            let origin = CGPoint(x: (geo.size.width - 292 * scale) / 2, y: (geo.size.height - 298 * scale) / 2)
            let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: origin.x, ty: origin.y)
            ZStack {
                atlas.heads.applying(transform).fill(MapLoadStyle.scale[0].color)
                    .opacity(selected == nil ? 1 : 0.2)
                ForEach(MapMuscle.allCases, id: \.self) { muscle in
                    if let region = atlas.regions[muscle] {
                        let level = max(0, min(4, load(muscle)))
                        let focused = selected == muscle
                        region.outline.applying(transform)
                            .fill(focused && level == 0 ? Color(white: 0.35) : MapLoadStyle.scale[level].color)
                            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.95)
                                .delay(0.08 * Double(region.anchor.y) / 298), value: level)
                            .opacity(selected == nil || focused ? 1 : 0.21)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .onTapGesture(count: 1, coordinateSpace: .local) { point in
                guard scale > 0 else { return }
                let p = point.applying(transform.inverted())
                // Only expand hits into the small white seams after testing the actual fills.
                let exact = MapMuscle.allCases.first { atlas.regions[$0]?.outline.contains(p) == true }
                let hit = exact ?? MapMuscle.allCases.first { atlas.regions[$0]?.seam.contains(p) == true }
                onSelect(hit)
            }
            .accessibilityRepresentation {
                ZStack {
                    ForEach(MapMuscle.allCases, id: \.self) { muscle in
                        if let region = atlas.regions[muscle] {
                            let center = region.anchor.applying(transform)
                            Button(muscle.rawValue) { onSelect(muscle) }
                                .frame(width: 8, height: 8)
                                .accessibilityValue(MapLoadStyle.scale[max(0, min(4, load(muscle)))].label)
                                .accessibilityAddTraits(selected == muscle ? .isSelected : [])
                                .accessibilityIdentifier("muscle.\(muscle.rawValue)")
                                .position(center)
                        }
                    }
                }
            }
        }
        .aspectRatio(292.0 / 298.0, contentMode: .fit)
    }
}

private struct FigureAtlas {
    struct Region {
        let outline: Path, seam: Path, anchor: CGPoint
    }
    let heads: Path
    let regions: [MapMuscle: Region]
    static let male = Self(female: false), female = Self(female: true)

    private init(female: Bool) {
        var heads = Path(), outlines = [MapMuscle: Path](), anchors = [MapMuscle: CGPoint]()
        var largest = [MapMuscle: CGFloat]()
        for island in Island.atlas {
            for mirror in (island.muscle == nil ? [false] : [false, true]) {
                let points = island.points(female: female, mirror: mirror)
                let path = Self.smooth(points)
                guard let muscle = island.muscle else { heads.addPath(path); continue }
                outlines[muscle, default: Path()].addPath(path)
                // Pick a point *inside* an island (not the midpoint between the arms) for VoiceOver.
                let box = path.boundingRect, area = box.width * box.height
                let center = CGPoint(x: box.midX, y: box.midY)
                if area > largest[muscle, default: 0], path.contains(center) {
                    largest[muscle] = area
                    anchors[muscle] = center
                }
            }
        }
        self.heads = heads
        self.regions = Dictionary(uniqueKeysWithValues: outlines.map { muscle, outline in
            let anchor = anchors[muscle] ?? CGPoint(x: outline.boundingRect.midX, y: outline.boundingRect.midY)
            return (muscle, Region(outline: outline, seam: outline.strokedPath(.init(lineWidth: 3, lineJoin: .round)), anchor: anchor))
        })
    }

    // Quadratic segments round the corners of the sampled contour without erasing the white fascia.
    private static func smooth(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let last = points.last, let first = points.first else { return path }
        func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x+b.x)/2, y: (a.y+b.y)/2) }
        path.move(to: midpoint(last, first))
        for index in points.indices {
            path.addQuadCurve(to: midpoint(points[index], points[(index + 1) % points.count]), control: points[index])
        }
        path.closeSubpath()
        return path
    }
}

private struct Island {
    enum Side { case front, back }
    let muscle: MapMuscle?, side: Side, vertices: [Int]
    init(_ muscle: MapMuscle?, _ side: Side, _ vertices: [Int]) {
        self.muscle = muscle; self.side = side; self.vertices = vertices
    }

    func points(female: Bool, mirror: Bool) -> [CGPoint] {
        let center: CGFloat = side == .front ? 58.8 : 232
        return stride(from: 0, to: vertices.count, by: 2).map { i in
            let y = CGFloat(vertices[i + 1])
            var dx = CGFloat(vertices[i]) - center
            if female {
                // A continuous change of proportions preserves the seams in both projections.
                func taper(_ centerY: CGFloat, _ radius: CGFloat) -> CGFloat { max(0, 1 - abs(y-centerY)/radius) }
                dx *= 1 - 0.16*taper(68, 39) - 0.10*taper(114, 31) + 0.19*taper(156, 44)
            }
            return CGPoint(x: center + (mirror ? -dx : dx), y: y)
        }
    }

    // Resting-frame contours, in a shared 292 × 298 coordinate space. Only one half of each
    // bilateral muscle is stored; the two distinct head silhouettes sit on the midlines.
    static let atlas: [Island] = [
        Island(nil, .front, [58, 3, 64, 4, 70, 8, 71, 11, 71, 18, 74, 21, 74, 25, 70, 33, 63, 39, 60, 40, 54, 39, 49, 34, 44, 24, 44, 21, 46, 18, 46, 11, 47, 8, 50, 5]),
        Island(nil, .back, [228, 4, 238, 4, 243, 8, 245, 18, 246, 20, 246, 25, 244, 29, 239, 26, 233, 26, 225, 26, 222, 29, 219, 28, 218, 22, 219, 18, 221, 8, 224, 5]),
        Island(.traps, .back, [228, 30, 230, 30, 230, 37, 226, 51, 230, 66, 230, 96, 227, 94, 218, 76, 218, 66, 216, 59, 204, 50, 207, 47, 218, 43, 221, 40, 224, 36, 223, 32]),
        Island(.traps, .front, [49, 38, 50, 39, 52, 41, 56, 53, 52, 50, 51, 50, 49, 53, 46, 52]),
        Island(.traps, .front, [44, 44, 46, 44, 46, 46, 45, 49, 43, 52, 37, 52, 33, 50, 34, 48]),
        Island(.sideDelts, .back, [194, 53, 196, 53, 194, 62, 194, 70, 191, 73, 185, 74, 184, 74, 185, 64, 188, 58]),
        Island(.sideDelts, .front, [19, 54, 20, 55, 20, 58, 18, 63, 18, 76, 15, 79, 13, 79, 12, 78, 11, 76, 11, 65, 14, 59]),
        Island(.frontDelts, .front, [25, 52, 31, 52, 33, 54, 24, 70, 20, 74, 19, 74, 22, 54, 23, 53]),
        Island(.rearDelts, .back, [198, 52, 205, 56, 207, 60, 203, 64, 196, 68, 195, 66, 196, 59]),
        Island(.rearDelts, .back, [209, 62, 212, 63, 214, 68, 216, 74, 215, 80, 210, 78, 202, 69, 202, 66, 206, 63]),
        Island(.rearDelts, .back, [200, 70, 208, 79, 208, 81, 205, 82, 200, 80, 198, 76, 198, 72]),
        Island(.chest, .front, [40, 56, 48, 56, 54, 58, 56, 60, 57, 66, 57, 76, 47, 77, 30, 76, 28, 76, 28, 69, 30, 63, 34, 58]),
        Island(.chest, .front, [54, 77, 57, 78, 56, 81, 53, 84, 47, 85, 36, 85, 33, 84, 30, 80, 30, 78, 32, 78, 44, 79, 54, 78]),
        Island(.biceps, .front, [22, 76, 24, 77, 26, 80, 25, 96, 22, 104, 18, 108, 16, 109, 14, 106, 13, 103, 12, 96, 13, 89, 16, 80, 18, 78]),
        Island(.triceps, .back, [193, 73, 196, 75, 197, 78, 198, 90, 198, 94, 194, 99, 186, 103, 184, 102, 186, 93, 189, 78, 190, 75]),
        Island(.triceps, .back, [186, 78, 187, 78, 187, 81, 182, 98, 181, 91, 182, 84]),
        Island(.triceps, .front, [10, 82, 11, 83, 11, 92, 10, 98, 9, 100, 8, 98, 7, 92, 8, 86]),
        Island(.triceps, .back, [196, 99, 198, 101, 196, 105, 192, 110, 190, 110, 189, 110, 189, 105]),
        Island(.obliques, .front, [29, 85, 33, 87, 35, 89, 33, 98, 32, 99, 30, 97, 28, 93, 28, 88]),
        Island(.obliques, .front, [40, 90, 42, 90, 43, 91, 43, 94, 42, 96, 40, 96, 37, 94, 37, 91]),
        Island(.obliques, .front, [36, 97, 39, 97, 42, 99, 42, 101, 42, 104, 40, 104, 37, 102, 35, 100]),
        Island(.obliques, .front, [34, 104, 38, 105, 42, 108, 43, 112, 41, 114, 39, 114, 36, 111, 34, 107]),
        Island(.obliques, .front, [35, 114, 39, 115, 42, 117, 45, 130, 44, 133, 38, 131, 34, 128, 33, 126, 33, 118, 34, 114]),
        Island(.abs, .front, [52, 87, 56, 88, 57, 90, 56, 93, 50, 96, 46, 97, 46, 94, 47, 90]),
        Island(.abs, .front, [53, 98, 57, 98, 57, 106, 53, 108, 47, 108, 46, 106, 46, 103, 50, 99]),
        Island(.abs, .front, [51, 109, 57, 111, 57, 118, 55, 120, 48, 119, 46, 116, 46, 112, 47, 110]),
        Island(.abs, .front, [48, 122, 56, 123, 57, 125, 58, 146, 58, 149, 56, 150, 54, 149, 52, 145, 47, 130, 47, 122]),
        Island(.lats, .back, [214, 83, 218, 83, 220, 84, 228, 100, 227, 104, 217, 122, 214, 119, 206, 104, 200, 87, 200, 83, 210, 84]),
        Island(.lowerBack, .back, [230, 105, 231, 130, 231, 131, 230, 131, 223, 126, 222, 122, 224, 114]),
        Island(.lowerBack, .back, [208, 115, 210, 115, 212, 118, 213, 123, 210, 126, 206, 127, 206, 122]),
        Island(.glutes, .back, [213, 127, 219, 127, 221, 128, 221, 130, 213, 135, 204, 143, 204, 140, 206, 130]),
        Island(.glutes, .back, [221, 132, 225, 132, 230, 139, 231, 146, 231, 160, 230, 162, 226, 166, 220, 167, 214, 167, 212, 166, 207, 161, 206, 158, 206, 148, 210, 140, 214, 136]),
        Island(.forearms, .front, [7, 104, 8, 104, 10, 106, 14, 115, 14, 125, 10, 145, 8, 147, 8, 132, 5, 115, 5, 111]),
        Island(.forearms, .back, [180, 109, 182, 110, 183, 115, 184, 123, 181, 142, 180, 146, 178, 146, 177, 119]),
        Island(.forearms, .back, [193, 111, 195, 112, 194, 125, 186, 146, 184, 149, 182, 149, 182, 142, 186, 123, 189, 116]),
        Island(.forearms, .front, [19, 112, 20, 112, 21, 114, 20, 126, 13, 145, 12, 146, 12, 144, 15, 132, 16, 116]),
        Island(.forearms, .front, [3, 122, 4, 122, 6, 132, 6, 140, 5, 147, 4, 146]),
        Island(.forearms, .front, [8, 152, 13, 153, 18, 158, 18, 166, 17, 166, 15, 164, 13, 165, 14, 169, 16, 173, 16, 175, 11, 174, 8, 172, 4, 167, 4, 154, 6, 152]),
        Island(.forearms, .back, [182, 152, 188, 153, 191, 159, 192, 163, 192, 166, 190, 166, 188, 163, 186, 164, 186, 167, 190, 172, 189, 174, 182, 173, 178, 168, 178, 154]),
        Island(.quadriceps, .front, [33, 132, 36, 136, 36, 142, 28, 165, 27, 167, 26, 161, 29, 145, 31, 135]),
        Island(.quadriceps, .front, [37, 146, 38, 146, 39, 148, 47, 171, 46, 196, 44, 202, 42, 203, 41, 203, 40, 202, 38, 198, 34, 177, 34, 159, 35, 151]),
        Island(.quadriceps, .front, [30, 168, 32, 172, 33, 184, 39, 203, 39, 209, 38, 211, 35, 210, 31, 202, 28, 188, 28, 176]),
        Island(.quadriceps, .front, [50, 182, 54, 190, 55, 199, 54, 209, 52, 213, 48, 212, 46, 208, 46, 201, 49, 183]),
        Island(.quadriceps, .front, [42, 216, 46, 216, 48, 218, 48, 220, 46, 223, 44, 224, 42, 222, 41, 218]),
        Island(.quadriceps, .back, [201, 162, 203, 164, 205, 176, 205, 189, 204, 194, 202, 192, 200, 180, 200, 163]),
        Island(.adductors, .front, [40, 138, 42, 139, 56, 162, 56, 178, 55, 184, 54, 184, 44, 158, 39, 139]),
        Island(.adductors, .back, [227, 168, 230, 168, 230, 170, 230, 182, 228, 195, 226, 194, 224, 184, 221, 174, 222, 170]),
        Island(.hamstrings, .back, [214, 170, 216, 170, 216, 172, 215, 200, 213, 210, 210, 214, 208, 215, 206, 202, 206, 184, 209, 175]),
        Island(.hamstrings, .back, [218, 176, 220, 176, 222, 180, 225, 198, 226, 210, 226, 220, 225, 221, 224, 220, 216, 206, 217, 184]),
        Island(.calves, .back, [211, 217, 213, 218, 214, 219, 216, 232, 215, 248, 214, 250, 212, 251, 210, 250, 208, 249, 206, 246, 206, 240, 208, 225, 209, 219]),
        Island(.calves, .back, [218, 218, 220, 218, 223, 222, 227, 239, 227, 250, 226, 253, 225, 254, 220, 251, 218, 246, 217, 223]),
        Island(.calves, .front, [37, 223, 38, 224, 40, 228, 43, 236, 46, 260, 46, 270, 41, 258, 36, 234, 36, 226]),
        Island(.calves, .front, [52, 228, 53, 228, 54, 230, 55, 242, 52, 255, 51, 266, 50, 267, 48, 254, 48, 236]),
        Island(.calves, .front, [33, 232, 34, 232, 36, 246, 42, 267, 43, 276, 42, 277, 41, 275, 38, 259, 34, 247, 33, 237]),
        Island(.calves, .back, [212, 256, 218, 256, 220, 258, 218, 282, 217, 282, 216, 282, 214, 279, 213, 270, 210, 258, 210, 256]),
        Island(.calves, .back, [224, 269, 226, 281, 226, 294, 223, 296, 220, 296, 208, 293, 208, 292, 208, 290, 213, 286, 216, 286, 219, 288, 222, 287, 222, 273]),
        Island(.calves, .front, [46, 280, 50, 280, 52, 281, 52, 290, 52, 294, 49, 296, 38, 295, 35, 294, 35, 292, 40, 286, 42, 282]),
    ]
}
