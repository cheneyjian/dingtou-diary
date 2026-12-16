#if os(iOS)
import SwiftData
import SwiftUI

/// The cards own their motion; record queries and navigation stay in the host.
struct RecordDeck<Actions: View, Page: View>: View {
    let records: [String: [Entry]] // newest first within each category
    let quickAdd: (Category) -> Void
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let page: (Category, @escaping () -> Void) -> Page

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Namespace private var hero
    @Binding var front: Category
    @Binding var opened: Bool
    @State private var handoff: Handoff?
    @State private var fanSide: CGFloat = 1
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.32))) private var drag = CGSize.zero
    private let categories = Category.allCases
    private struct Handoff {
        let id = UUID()
        let card: Category
        let side: CGFloat
        let y: CGFloat
    }
    private var settle: Animation? { reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.08) }

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width * 0.65, geo.size.height * 0.43, 340)
            let size = CGSize(width: width, height: width * 1.29)
            // Short screens lack room for two rows below the card. Keep both sets of 44 pt targets.
            let sharedFooter = verticalSizeClass == .compact
            ZStack {
                Color(white: opened ? 0.065 : 0.13).ignoresSafeArea()
                if !opened {
                    HStack {
                        Text("定投日记").font(.title.bold()).accessibilityAddTraits(.isHeader)
                        Spacer(); actions()
                    }.padding(.horizontal, 20).frame(maxHeight: .infinity, alignment: .top)
                    // Reserve the space below the card for both controls, including at larger text sizes.
                    VStack(spacing: 0) {
                        if !sharedFooter {
                            Spacer(minLength: 0).frame(maxHeight: 18)
                            pageControls
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 16) {
                            if sharedFooter { pageControls.frame(width: 220) }
                            quickActions
                        }.padding(.horizontal, 14).padding(.bottom, 8)
                    }
                    .frame(height: (geo.size.height - size.height) / 2)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
                // Stable identities let a moving rear card become the interactive front card.
                ForEach(categories, id: \.self) { c in
                    let depth = depth(of: c)
                    if !opened || c != front {
                        let top = depth == 0
                        let turn = handoff?.card == c ? handoff : nil
                        let reach = width * DeckInsertion.center(side: 1, outgoing: true)
                        let dx = reduceMotion ? 0 : max(-reach, min(reach, drag.width))
                        let reveal = handoff != nil ? 1 : min(abs(dx) / max(width * 0.38, 1), 1)
                        let d = CGFloat(depth) - (top ? 0 : reveal)
                        let peek = DeckInsertion.rearOffset(depth: depth, reveal: reveal, side: fanSide, width: width)
                        let rearX = peek.width + dx * (0.10 / CGFloat(max(1, depth)))
                        // Clear the stack sideways before sliding behind it.
                        let x = handoff.map { DeckInsertion.center(side: $0.side, outgoing: top) * width } ?? (top ? dx : rearX)
                        let y = top ? (turn.map { $0.y - width * 0.055 } ?? (reduceMotion ? 0 : max(-width * 0.08, min(width * 0.08, drag.height * 0.35)))) : peek.height
                        // Both faces track the same drag: the outgoing card recedes as the next grows.
                        let scale = top ? 1 - 0.30 * reveal : DeckInsertion.rearScale(depth: depth, reveal: reveal)
                        ZStack {
                            surface(c, color: 0.30 - 0.028 * d)
                            cover(c) // The stack hides the ink by occlusion, not by fading it out.
                        }
                        .frame(width: size.width, height: size.height)
                        .contentShape(RoundedRectangle(cornerRadius: 27))
                        .background {
                            RoundedRectangle(cornerRadius: 27, style: .continuous)
                                .fill(Color(white: 0.23)).offset(y: 1.6)
                        }
                        .compositingGroup()
                        .scaleEffect(scale)
                        .rotationEffect(.degrees(top || handoff != nil ? 0 : Double(fanSide * d * 5)))
                        .shadow(color: .black.opacity(turn == nil ? 0.10 : 0.22), radius: turn == nil ? 1 : 4, y: turn == nil ? 1 : 3)
                        .offset(x: x, y: y)
                        .opacity(opened ? 0 : 1).allowsHitTesting(false).accessibilityHidden(true)
                        .zIndex(Double(5 - depth)).transition(.opacity)
                    }
                }
                if !opened {
                    // One stationary hit surface: moving the rendered cards cannot cancel the gesture.
                    Color.clear.frame(width: geo.size.width, height: size.height)
                        .contentShape(RoundedRectangle(cornerRadius: 27))
                        .gesture(swipe(width: width).exclusively(before: SpatialTapGesture().onEnded { tap in
                            if abs(tap.location.x - geo.size.width / 2) <= width / 2 { toggle() }
                        }))
                        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
                        .accessibilityLabel("\(front.title)，\(records[front.rawValue]?.count ?? 0) 条记录")
                        .accessibilityHint("打开这类记录。也可以用下方圆点切换类别。")
                        .accessibilityIdentifier("deck-\(front.rawValue)").accessibilityAction { toggle() }.zIndex(20)
                }
                if opened {
                    ZStack {
                        surface(front, color: 0.135)
                        page(front, toggle).transition(.opacity)
                    }.frame(maxWidth: 580, maxHeight: .infinity).padding(.vertical, 8)
                        .allowsHitTesting(opened)
                        .zIndex(10).transition(.opacity).accessibilityAction(.escape) { toggle() }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        }.buttonStyle(.plain).environment(\.colorScheme, .dark)
    }

    private var quickActions: some View {
        HStack(spacing: 0) {
            ForEach(categories, id: \.self) { c in
                Button { quickAdd(c) } label: {
                    VStack(spacing: 5) {
                        Image(systemName: c.symbol).font(.system(size: 20)).frame(width: 28, height: 26)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "plus.circle.fill").font(.system(size: 13, weight: .bold))
                                    .symbolRenderingMode(.palette).foregroundStyle(.black, .mint)
                                    .offset(x: 5, y: 2)
                            }
                        Text(c.title).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle())
                }.accessibilityLabel("新记一条\(c.title)").accessibilityIdentifier("new-\(c.rawValue)")
            }
        }.foregroundStyle(.secondary)
    }

    private var pageControls: some View {
        VStack(spacing: 0) {
            pageDots
            ViewThatFits(in: .horizontal) {
                Text("点卡片查看，左右滑都到下一张")
                Text("左右滑都到下一张").minimumScaleFactor(0.75)
            }.font(.caption).lineLimit(1).foregroundStyle(.secondary)
        }
    }

    private var pageDots: some View {
        HStack(spacing: 0) {
            ForEach(categories, id: \.self) { c in
                Button { select(c) } label: {
                    Circle().fill(.white.opacity(c == front ? 0.85 : 0.23)).frame(width: 7, height: 7)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("切换到\(c.title)").accessibilityIdentifier("page-\(c.rawValue)")
                    .accessibilityAddTraits(c == front ? .isSelected : [])
            }
        }
    }

    private func depth(of c: Category) -> Int {
        (categories.firstIndex(of: c)! - categories.firstIndex(of: front)! + categories.count) % categories.count
    }
    @ViewBuilder private func surface(_ c: Category, color: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)
        let panel = shape.fill(Color(white: color)).overlay(shape.strokeBorder(.white.opacity(0.13)))
        if reduceMotion { panel } else { panel.matchedGeometryEffect(id: c.rawValue, in: hero) }
    }
    private func cover(_ c: Category) -> some View {
        let rows = records[c.rawValue] ?? []
        return VStack(alignment: .leading, spacing: 7) {
            HStack { Image(systemName: c.symbol); Spacer(); Text(String(format: "%02d / %02d", categories.firstIndex(of: c)! + 1, categories.count)).font(.caption.monospacedDigit()) }.foregroundStyle(.white.opacity(0.74))
            Spacer(minLength: 4)
            Text(c.title).font(.system(.largeTitle, design: .rounded, weight: .bold))
            Text("\(rows.count) 条记录").font(.subheadline.monospacedDigit())
            if let row = rows.first {
                let preview = row.previewText
                Text(preview.isEmpty ? "最近有一条无备注记录" : preview)
                    .font(.footnote).lineLimit(2).foregroundStyle(.white.opacity(0.76))
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
    }
    private func select(_ c: Category) {
        withAnimation(settle) { handoff = nil; front = c }
    }
    private func toggle() { withAnimation(settle) {
        if let turn = handoff { front = successor(of: turn.card); handoff = nil }
        opened.toggle()
    } }
    private func successor(of c: Category) -> Category {
        categories[(categories.firstIndex(of: c)! + 1) % categories.count]
    }
    private func swipe(width: CGFloat) -> some Gesture {
        // Let the tap recognizer handle small movements before the drag takes over.
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($drag) { value, offset, _ in offset = value.translation }
            .onEnded { value in
                guard !opened, DeckStroke.shouldTurnOnLift(value.translation, width: width, velocity: value.velocity.width) else { return }
                release(value.translation, width: width, velocity: value.velocity.width)
            }
    }

    private func release(_ delta: CGSize, width: CGFloat, velocity: CGFloat) {
        // Finish an interrupted outward stroke before handing its successor to the finger.
        let current = handoff.map { successor(of: $0.card) } ?? front
        let next = successor(of: current)
        if reduceMotion { select(next); return }
        let side: CGFloat = delta.width < 0 ? -1 : 1
        let turn = Handoff(card: current, side: side, y: max(-width * 0.08, min(width * 0.08, delta.height * 0.35)))
        let duration = max(0.16, 0.22 - Double(abs(velocity)) / 18000)
        // A finite curve finishes at the clearance pose; never swap at a spring's estimated finish.
        withAnimation(.easeOut(duration: duration), completionCriteria: .removed) {
            front = current; handoff = turn
        } completion: {
            guard handoff?.id == turn.id else { return }
            withAnimation(.spring(duration: 0.40, bounce: 0)) { fanSide = side; front = next; handoff = nil }
        }
    }
}

/// Coordinates in units of one unscaled card width. At the layer swap the old
/// face stays parallel to the stack; its outer edge can extend past the viewport.
enum DeckInsertion {
    static let clearance: CGFloat = 0.04

    static func rearScale(depth: Int, reveal: CGFloat) -> CGFloat {
        // Reserve the final approach for after the old card clears, when the new face is visible.
        let resting = 0.78 - CGFloat(depth - 1) * 0.055
        return resting + reveal * (depth == 1 ? 0.12 : 0.055)
    }
    static func rearOffset(depth: Int, reveal: CGFloat, side: CGFloat, width: CGFloat) -> CGSize {
        func resting(_ layer: Int) -> CGSize {
            guard layer > 0 else { return .zero }
            // Align the smaller card to the top/side edges, then leave a narrow rim exposed.
            let inset = (1 - rearScale(depth: layer, reveal: 0)) / 2
            let rim = 0.027 * CGFloat(layer)
            return CGSize(width: side * width * (inset + rim), height: -width * (1.29 * inset + rim))
        }
        let start = resting(depth), end = resting(depth - 1)
        return CGSize(width: start.width + reveal * (end.width - start.width),
                      height: start.height + reveal * (end.height - start.height))
    }
    static func center(side: CGFloat, outgoing: Bool) -> CGFloat {
        guard outgoing else { return 0 }
        return side * (0.35 + rearScale(depth: 1, reveal: 1) / 2 + clearance)
    }
}

enum DeckStroke {
    static func shouldTurnOnLift(_ delta: CGSize, width: CGFloat, velocity: CGFloat) -> Bool {
        guard abs(delta.width) > abs(delta.height) else { return false }
        let flick = abs(delta.width) > 12 && delta.width * velocity > 0 && abs(velocity) > 520
        return abs(delta.width) >= width * 0.30 || flick
    }
}

#Preview("五类记录卡叠") {
    JournalView().modelContainer(for: [Entry.self, WorkoutDraft.self], inMemory: true)
}
#endif
