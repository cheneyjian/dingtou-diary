import SwiftUI

struct MuscleMapSelection: Equatable {
    var period = MapPeriod.day(26)
    var female = false
    var muscle: MapMuscle?
}

private let lime = Color(red: 0.19, green: 0.78, blue: 0.02)
private let panelGray = Color(white: 0.92)
private let spring = Animation.spring(response: 0.32, dampingFraction: 0.90)

/// The host owns the selection so it can reuse the same card for a demo or a workout log.
struct MuscleMapCard: View {
    @Binding var selection: MuscleMapSelection
    var onInteract: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            let u = min(w / 535, h / 564), control = max(0.86, u)
            let calendarTop = 22 * u, calendarHeight = 112 * control
            let toggleTop = calendarTop + calendarHeight + 11 * u
            let figureTop = toggleTop + 40 * control + 16 * u
            let figureH = min(298 * u, h - figureTop - 46 * u)
            let focused = selection.muscle != nil
            let zoom = focused && !reduceMotion ? 1.14 : 1
            let focusedTop = h * 0.41 - figureH * zoom * focusLine
            ZStack(alignment: .top) {
                Color.white.contentShape(Rectangle()).onTapGesture { choose(nil) }
                MuscleFigures(female: selection.female, selected: selection.muscle,
                              load: { MuscleWeek.load($0, in: selection.period) }, onSelect: choose)
                    .frame(width: figureH * 292 / 298, height: figureH)
                    .accessibilityElement(children: .contain).accessibilityIdentifier("map-figures")
                    .scaleEffect(zoom, anchor: .top)
                    .offset(y: focused && !reduceMotion ? focusedTop : figureTop)

                if !focused {
                    sexToggle(control).offset(y: toggleTop).transition(.opacity)
                    legend(u).position(x: w / 2, y: h - 29 * u).transition(.opacity)
                }
                weekStrip(control).offset(y: calendarTop)
                if let muscle = selection.muscle {
                    MuscleDetail(muscle: muscle, period: selection.period, unit: control) { choose(nil) }
                        .frame(maxHeight: h * 0.58, alignment: .bottom)
                        .padding(.horizontal, 18 * u).padding(.bottom, 18 * u)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 44 * u, style: .continuous))
            .animation(reduceMotion ? .easeOut(duration: 0.12) : spring, value: selection)
        }
        .foregroundStyle(.black).environment(\.colorScheme, .light)
        .accessibilityAction(.escape) { choose(nil) }
    }

    private var focusLine: CGFloat {
        switch selection.muscle {
        case .abs, .obliques, .lowerBack: 0.40
        case .forearms: 0.46
        case .quadriceps, .hamstrings, .adductors: 0.63
        case .glutes: 0.51
        case .calves: 0.83
        case .biceps, .triceps, .lats: 0.32
        default: 0.22
        }
    }

    private func choose(_ muscle: MapMuscle?) {
        onInteract()
        selection.muscle = selection.muscle == muscle ? nil : muscle
    }

    private func period(_ next: MapPeriod) {
        onInteract(); selection.muscle = nil; selection.period = next
    }

    private func weekStrip(_ u: CGFloat) -> some View {
        VStack(spacing: 7 * u) {
            HStack {
                Text("March, 2026").font(.system(size: 17 * u, weight: .bold))
                Spacer()
                let active = selection.period == .week
                Button { period(active ? .day(26) : .week) } label: {
                    Label("Week", systemImage: "calendar")
                        .font(.system(size: 11 * u, weight: .semibold))
                        .padding(.horizontal, 12 * u).frame(height: 30 * u)
                        .background(active ? Color.white : Color(white: 0.88), in: Capsule())
                }.accessibilityAddTraits(active ? .isSelected : []).accessibilityIdentifier("map-week")
            }
            HStack(spacing: 0) {
                ForEach(22...28, id: \.self) { day in
                    let active = selection.period == .day(day)
                    let rest = day == 22 || day == 25
                    Button { period(.day(day)) } label: {
                        VStack(spacing: 4 * u) {
                            Text(["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"][day - 22])
                                .font(.system(size: 9 * u, weight: .bold))
                                .foregroundStyle(day == 26 ? Color.red : Color(white: 0.42))
                            ZStack {
                                if rest {
                                    Circle().fill(active ? Color.white : Color.clear)
                                    Text("\(day)").font(.system(size: 13 * u, weight: .bold))
                                } else {
                                    Circle().fill(active ? lime : .clear)
                                    Circle().trim(from: 0.10, to: 0.90).stroke(lime, style: .init(lineWidth: 1.7 * u, lineCap: .round)).rotationEffect(.degrees(90))
                                    Image(systemName: "bolt.fill").font(.system(size: 12 * u, weight: .bold)).foregroundStyle(active ? Color.white : lime)
                                    Text("\(day)").font(.system(size: 10 * u, weight: .semibold))
                                        .foregroundStyle(active ? .white : Color(red: 0.12, green: 0.48, blue: 0.07))
                                        .padding(.horizontal, 1).background(active ? lime : panelGray, in: Capsule()).offset(y: 13 * u)
                                }
                            }.frame(width: 26 * u, height: 26 * u)
                        }.frame(maxWidth: .infinity).frame(height: 50 * u).contentShape(Rectangle())
                    }.accessibilityLabel("March \(day), \(rest ? "rest day" : "training day")")
                        .accessibilityAddTraits(active ? .isSelected : []).accessibilityIdentifier("map-day-\(day)")
                }
            }
        }
        .padding(.horizontal, 12 * u).frame(width: 282 * u, height: 112 * u)
        .background(panelGray, in: RoundedRectangle(cornerRadius: 17 * u)).buttonStyle(.plain)
    }

    private func sexToggle(_ u: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { female in
                Button { onInteract(); selection.female = female } label: {
                    Text(female ? "Female" : "Male").font(.system(size: 13 * u, weight: selection.female == female ? .semibold : .regular))
                        .frame(width: 67 * u, height: 37 * u)
                        .background { if selection.female == female { Capsule().fill(.white).shadow(color: .black.opacity(0.11), radius: 1, y: 1) } }
                        .contentShape(Capsule())
                }.accessibilityAddTraits(selection.female == female ? .isSelected : []).accessibilityIdentifier(female ? "map-female" : "map-male")
            }
        }.buttonStyle(.plain).padding(2 * u).background(Color(white: 0.89), in: Capsule())
    }

    private func legend(_ u: CGFloat) -> some View {
        HStack(spacing: 12 * u) {
            ForEach(MapLoadStyle.scale, id: \.label) { mark in
                HStack(spacing: 4 * u) {
                    Circle().fill(mark.color).frame(width: 9 * u, height: 9 * u)
                    Text(mark.label).font(.system(size: max(9, 10 * u), weight: .medium))
                }
            }
        }.foregroundStyle(Color(white: 0.35)).allowsHitTesting(false)
    }
}

private struct MuscleDetail: View {
    let muscle: MapMuscle
    let period: MapPeriod
    let unit: CGFloat
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(muscle.rawValue).font(.system(size: 17 * unit, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 12 * unit, weight: .bold))
                        .frame(width: 30 * unit, height: 30 * unit).background(Color(white: 0.95), in: Circle())
                        .frame(minWidth: 40, minHeight: 40)
                }.accessibilityLabel("Close details").accessibilityIdentifier("map-close-detail")
            }.padding(.horizontal, 18 * unit).frame(height: 56 * unit)
            Rectangle().fill(Color.black.opacity(0.055)).frame(height: 1)
            ViewThatFits(in: .vertical) {
                contents
                ScrollView { contents }
            }
        }
        .buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
        .background {
            let surface = RoundedRectangle(cornerRadius: 24 * unit)
            surface.fill(.ultraThinMaterial)
                .overlay { surface.fill(.white.opacity(0.80)) }
                .shadow(color: .black.opacity(0.08), radius: 14 * unit, y: 6 * unit)
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("map-detail")
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: 6 * unit) {
            let rows = MuscleWeek.rows(muscle, in: period)
            if rows.isEmpty {
                Label("No exercises logged for this muscle \(period == .week ? "this week" : "on this day").", systemImage: "bed.double")
                    .font(.system(size: 12 * unit)).padding(11 * unit).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(white: 0.94), in: RoundedRectangle(cornerRadius: 8 * unit))
            } else {
                sectionLabel("Exercises Done")
                ForEach(rows.indices, id: \.self) { i in
                    HStack(spacing: 6) {
                        Text(rows[i].name).fontWeight(.semibold)
                        Spacer(minLength: 2)
                        Text(rows[i].detail).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }.font(.system(size: 12 * unit)).padding(.horizontal, 12 * unit).padding(.vertical, 9 * unit)
                        .background(chip)
                }
            }
            sectionLabel("Other Exercises for \(muscle.rawValue)").padding(.top, 12 * unit)
            ScrollView(.horizontal) {
                HStack(spacing: 4 * unit) {
                    ForEach(MuscleWeek.suggestions(muscle, in: period), id: \.self) { name in
                        Text(name).font(.system(size: 11.5 * unit, weight: .medium))
                            .padding(.horizontal, 10 * unit).padding(.vertical, 8 * unit).background(chip)
                    }
                }
            }.scrollIndicators(.hidden)
        }.padding(18 * unit).fixedSize(horizontal: false, vertical: true)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title).font(.system(size: 12.5 * unit)).foregroundStyle(.secondary)
    }
    private var chip: some View {
        RoundedRectangle(cornerRadius: 9 * unit).fill(Color.white.opacity(0.82))
            .strokeBorder(Color.black.opacity(0.07), lineWidth: 1)
    }
}
