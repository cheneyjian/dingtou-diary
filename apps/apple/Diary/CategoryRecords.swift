#if os(iOS)
import SwiftUI

struct CategoryRecords: View {
    let category: Category
    let records: [Entry]
    let close: () -> Void
    let add: () -> Void
    let show: (Entry) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(category.title).font(.title.bold())
                    Text("记录手册  /  \(records.count) 条").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: add) { Image(systemName: "pencil").frame(width: 44, height: 44) }
                    .accessibilityLabel("记一条\(category.title)").accessibilityIdentifier("add-category-entry")
                Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("返回卡叠").accessibilityIdentifier("close-deck-page")
            }.padding([.horizontal, .top], 18).padding(.bottom, 12)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if category == .reading {
                        ReadingLauncher(records: records, quickAdd: add)
                        if !records.isEmpty { Text("最近阅读").font(.headline) }
                        ForEach(records, id: \.id) { entry in
                            Button { show(entry) } label: {
                                ReadingRow(entry: entry, log: try? entry.readingLog(), showTitle: true)
                                    .padding(16).background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 14))
                            }.accessibilityIdentifier("row-\(entry.id)")
                                .accessibilityLabel("读书，\(entry.readingTime)，\(entry.previewText.isEmpty ? "读了一会儿" : entry.previewText)")
                        }
                    } else {
                        if category == .exercise { WorkoutLauncher(history: records) }
                        if let latest = records.first { row(latest) }
                        else { Text("还没有\(category.title)记录。点右上角的铅笔，记下第一条。")
                            .font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18).background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 14)) }
                        ZStack {
                            ArchiveMap().accessibilityHidden(true)
                            VStack(spacing: 8) {
                                Image(systemName: category.symbol).font(.title2)
                                Text(category.title).font(.headline)
                                Text("FIELD NOTES").tracking(2).font(.caption2.bold())
                            }.foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 3)
                        }.aspectRatio(0.93, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 14))
                            .accessibilityHidden(true)
                        ForEach(records.dropFirst(), id: \.id) { row($0) }
                    }
                }.padding(.horizontal, 18).padding(.bottom, 20)
            }
        }
    }
    private func row(_ e: Entry) -> some View {
        let preview = e.previewText
        return Button { show(e) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(Review.display(e.occurredAt, zone: TimeZone(identifier: e.timeZoneID) ?? Review.utc)).font(.caption).foregroundStyle(.secondary)
                Text(preview.isEmpty ? "无备注记录" : preview).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                if let minutes = e.durationMinutes { Text("\(minutes) 分钟").font(.caption) }
            }.padding(16).background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 14))
        }.accessibilityIdentifier("row-\(e.id)").accessibilityLabel("\(category.title)，\(preview)")
    }
}

/// Static, normalized cartographic artwork; no map tiles, network or frame timer.
private struct ArchiveMap: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 320, y: size.height / 360)
            func ink(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
            context.fill(Path(CGRect(x: 0, y: 0, width: 320, height: 360)), with: .color(ink(0.04, 0.34, 0.31)))
            for i in 0..<21 {
                var contour = Path()
                for j in 0...58 {
                    let y = Double(j) * 7 - 20, x = Double(i) * 22 - 75 + 22 * sin(y / 43 + Double(i) * 0.24) + 7 * cos(y / 13 + Double(i))
                    let p = CGPoint(x: x, y: y); if j == 0 { contour.move(to: p) } else { contour.addLine(to: p) }
                }
                context.stroke(contour, with: .color(i.isMultiple(of: 4) ? ink(0.07, 0.39, 0.31) : .white.opacity(0.10)), lineWidth: i.isMultiple(of: 4) ? 12 : 0.7)
            }
            for branch in 0..<3 {
                var river = Path(); river.move(to: CGPoint(x: [210, -9, 330][branch], y: -15))
                river.addCurve(to: CGPoint(x: 143, y: 139), control1: CGPoint(x: [215, 108, 298][branch], y: 72), control2: CGPoint(x: [100, 48, 185][branch], y: 56))
                river.addCurve(to: CGPoint(x: 172, y: 377), control1: CGPoint(x: 213, y: 224), control2: CGPoint(x: 80, y: 224))
                context.stroke(river, with: .color(ink(0.095, 0.20, 0.47)), style: StrokeStyle(lineWidth: [19, 9, 13][branch], lineCap: .round))
            }
        }
    }
}
#endif
