import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct JournalView: View {
    @Query(sort: [SortDescriptor(\Entry.occurredAt, order: .reverse), SortDescriptor(\Entry.id)]) private var entries: [Entry]
    #if os(iOS)
    @State private var deckCategory = Category.reading
    @State private var deckOpened = false
    #endif
    @ScaledMetric(relativeTo: .headline) private var categoryWidth: CGFloat = 140
    @Environment(\.modelContext) private var context
    @State private var filter: Category?
    @State private var scope = Review.Scope.all
    @State private var selection: String?
    @State private var path = [String]()
    @State private var editor: EditorRequest?
    @State private var importing = false
    @State private var exporting = false
    @State private var exportWarning = false
    @State private var document: BackupFile?
    @State private var message: String?

    var body: some View {
        Group {
            #if os(macOS)
            NavigationSplitView {
                List {
                    Section("回顾") {
                        ForEach(Review.Scope.allCases, id: \.self) { range in
                            Button { scope = range; filter = nil; selection = nil } label: {
                                Label(range.rawValue, systemImage: range == .all ? "list.bullet" : "calendar")
                            }.accessibilityAddTraits(scope == range ? .isSelected : [])
                        }
                    }
                    Section("类别筛选") {
                        ForEach(Category.allCases, id: \.self) { category in
                            Button { filter = filter == category ? nil : category } label: {
                                Label(category.title, systemImage: category == filter ? "checkmark.circle.fill" : category.symbol)
                            }.accessibilityAddTraits(category == filter ? .isSelected : [])
                        }
                    }
                }.listStyle(.sidebar).navigationTitle("定投日记")
            } content: {
                timeline.navigationSplitViewColumnWidth(min: 240, ideal: 300)
                    .toolbar { actions }
            } detail: {
                if let entry = entries.first(where: { $0.id == selection }) { detail(entry) }
                else { ContentUnavailableView("选择一条记录", systemImage: "book.pages", description: Text("在列表中打开原文，也可以按 ⌘N 新建。")) }
            }
            #else
            mobileJournal
            #endif
        }
        .sheet(item: $editor) { request in EntryEditor(request: request) { entry in
            if request.existing == nil {
                scope = .all; filter = nil; selection = entry.id
                #if os(iOS)
                if path.isEmpty { deckCategory = Category(rawValue: entry.categoryRaw) ?? .reading; deckOpened = true }
                #endif
            }
        } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            Task { @MainActor in
                do {
                    let url = try result.get()
                    let data = try await Task.detached { try readSelectedFile(url) }.value
                    let result = try DiaryStore(context: context).importData(data)
                    message = "导入完成：新增 \(result.inserted) 条，跳过相同记录 \(result.skipped) 条。"
                } catch { report(error) }
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "定投日记备份") { result in
            document = nil
            switch result { case .success: message = "已导出 JSON 备份。"; case .failure(let error): report(error) }
        }
        .confirmationDialog("导出的 JSON 是明文", isPresented: $exportWarning, titleVisibility: .visible) {
            Button("继续选择保存位置") {
                do { document = try BackupFile(data: DiaryStore(context: context).exportData()); exporting = true }
                catch { report(error) }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("备份包含所有日记原文。请仅保存在可信位置；文件备份不会自动同步。") }
        .alert("日记备份", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        } message: { Text(message ?? "") }
    }

    #if os(iOS)
    private var mobileJournal: some View {
            NavigationStack(path: $path) {
                let byCategory = Dictionary(grouping: entries, by: \.categoryRaw)
                RecordDeck(records: byCategory, quickAdd: start, actions: {
                    HStack(spacing: 4) {
                        Button { path.append("review") } label: {
                            Text("回顾").font(.subheadline.weight(.semibold))
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }.accessibilityHint("查看时间线、本周和长期小结").accessibilityIdentifier("home-review")
                        Menu {
                            Section("文件备份") { backupActions }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
                        }.accessibilityLabel("更多").accessibilityIdentifier("home-more")
                    }
                }, page: { c, close in
                    CategoryRecords(category: c, records: byCategory[c.rawValue] ?? [], close: close,
                                    add: { start(c) }, show: { path.append($0.id) })
                }, front: $deckCategory, opened: $deckOpened)
                    .preferredColorScheme(.dark)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: String.self) { id in
                        if id == "review" { timeline.navigationTitle("记录回顾").toolbar { actions } }
                        else if let entry = entries.first(where: { $0.id == id }) { detail(entry) }
                    }
            }
    }
    #endif

    @ToolbarContentBuilder private var actions: some ToolbarContent {
        #if os(macOS)
        ToolbarItem { Button { start(filter ?? .reading) } label: { Label("新建记录", systemImage: "plus") }
                .keyboardShortcut("n", modifiers: .command).accessibilityIdentifier("new-entry") }
        #endif
        ToolbarItem { backupMenu }
    }

    @ViewBuilder private var backupActions: some View {
        Button { importing = true } label: { Label("导入 JSON 备份", systemImage: "square.and.arrow.down") }
        Button { exportWarning = true } label: { Label("导出全部记录", systemImage: "square.and.arrow.up") }
    }

    private var backupMenu: some View {
        Menu { backupActions } label: { Label("文件备份", systemImage: "folder").labelStyle(.iconOnly) }
        .accessibilityLabel("文件备份")
    }

    private func start(_ category: Category) { editor = EditorRequest(category: category) }
    private var timeline: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            let period = scope.period(at: clock.date, deviceZone: .autoupdatingCurrent)
            let report = Review.report(entries, category: filter, period: period)
            let groups = report.groups
            List {
                Section {
                    Picker("回顾范围", selection: $scope) {
                        ForEach(Review.Scope.allCases, id: \.self) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }.pickerStyle(.menu).accessibilityIdentifier("review-range")
                    Picker("类别筛选", selection: $filter) {
                        Text("全部类别").tag(Optional<Category>.none)
                        ForEach(Category.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                    }.pickerStyle(.menu).accessibilityIdentifier("review-filter")
                }
                #if os(iOS)
                if scope == .all || scope == .thisWeek {
                    Section {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: categoryWidth), spacing: 8)], alignment: .leading, spacing: 8) {
                            ForEach(Category.allCases, id: \.self) { category in
                                Button { start(category) } label: {
                                    Label(category.title, systemImage: category.symbol)
                                        .font(.headline).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 4)
                                }.buttonStyle(.bordered).accessibilityIdentifier("new-\(category.rawValue)")
                                    .accessibilityHint("新增一条\(category.title)记录")
                            }
                        }.padding(.vertical, 4)
                    } header: { Text("记一件事") } footer: { Text("仅保存在此设备") }
                }
                #endif
                if let period {
                    if period.previous != nil {
                        PeriodSummary(summary: report.summary, dates: period.dates, category: filter)
                        if !report.reflections.isEmpty {
                            ReflectionSection(items: report.reflections, open: openEntry)
                                .id("\(scope.rawValue)-\(filter?.rawValue ?? "all")")
                        }
                    }
                    if filter == nil || scope == .thisWeek {
                        Section(scope == .thisWeek ? "本周 · 按发生地日期" : "各类记录 · 点按查看原文") {
                            ForEach(Category.allCases, id: \.self) { category in
                                let count = report.categories[category] ?? Review.Count()
                                Button { filter = category } label: {
                                    LabeledContent(category.title, value: "\(count.days) 天 · \(count.entries) 条")
                                }.accessibilityIdentifier("review-category-\(category.rawValue)")
                                    .accessibilityHint("查看这一类的记录")
                            }
                        }
                    }
                    if filter != nil {
                        Button("查看全部类别") { filter = nil }.accessibilityIdentifier("review-clear")
                    }
                }
                if groups.isEmpty { Text("还没有符合条件的记录").foregroundStyle(.secondary) }
                ForEach(groups, id: \.day) { group in
                    Section(Review.display(group.day, zone: Review.utc)) {
                        ForEach(group.entries, id: \.id) { entry in
                            let preview = entry.previewText
                            Button { openEntry(entry) } label: { EntryRow(entry: entry, preview: preview) }.buttonStyle(.plain)
                            .accessibilityIdentifier("row-\(entry.id)")
                            .accessibilityLabel("\(Category(rawValue: entry.categoryRaw)?.title ?? entry.categoryRaw)，\(Review.display(entry.occurredAt, zone: TimeZone(identifier: entry.timeZoneID) ?? Review.utc, timeOnly: true))，\(preview)")
                        }
                    }
                }
            }
        }
    }

    private func openEntry(_ entry: Entry) {
        selection = entry.id
        #if os(iOS)
        path.append(entry.id)
        #endif
    }

    private func detail(_ entry: Entry) -> some View {
        EntryDetail(entry: entry, edit: {
            editor = EditorRequest(existing: entry, category: Category(rawValue: entry.categoryRaw) ?? .reading)
        }, remove: {
            let id = entry.id
            try DiaryStore(context: context).remove(entry)
            selection = nil
            if path.last == id { path.removeLast() }
        })
    }
    private func report(_ error: Error) {
        if (error as NSError).domain == NSCocoaErrorDomain && (error as NSError).code == NSUserCancelledError { return }
        message = error.localizedDescription
    }
}

private struct ReflectionSection: View {
    let items: [Review.Reflection]
    let open: (Entry) -> Void
    @State private var expanded = false

    var body: some View {
        Section {
            Button { expanded.toggle() } label: {
                HStack {
                    Image(systemName: "text.book.closed").accessibilityHidden(true)
                    Text("自我观察").fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                }
            }.accessibilityIdentifier("review-reflections")
                .accessibilityValue(expanded ? "已展开" : "已收起")
            if expanded {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        Text(item.title).font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(item.sources) { source in
                            Button { open(source.entry) } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(source.entry.readingTime).font(.caption).foregroundStyle(.secondary)
                                        Text(source.detail).lineLimit(3)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }.frame(minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityHint("查看原始记录")
                                .accessibilityIdentifier("reflection-\(item.id)-\(source.id)")
                        }
                        Text(item.question).font(.subheadline).foregroundStyle(.secondary)
                    }.padding(.vertical, 6)
                }
            }
        }
    }
}

private struct PeriodSummary: View {
    let summary: Review.Summary
    let dates: String
    let category: Category?

    private var comparison: String {
        guard summary.previousDays > 0 else { return "上一周期没有记录" }
        let delta = summary.total.days - summary.previousDays
        if delta == 0 { return "记录天数与上一周期相同" }
        return "比上一周期\(delta > 0 ? "多" : "少")记录了 \(abs(delta)) 天"
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(category?.title ?? "全部类别") · \(summary.total.days) 天，\(summary.total.entries) 条")
                    .font(.headline).accessibilityIdentifier("review-total")
                Text(comparison).foregroundStyle(.secondary)
                if summary.timed > 0 {
                    Text("\(summary.timed) 条有时长，合计 \(summary.minutes) 分钟")
                } else if summary.total.entries > 0 {
                    Text("未记录时长").foregroundStyle(.secondary)
                }
                if !summary.books.isEmpty { Text("阅读记录关联了 \(summary.books.count) 本书") }
                if summary.workouts > 0 { Text("有明细的训练 \(summary.workouts) 次，共 \(summary.sets) 组") }
                if summary.unreadable > 0 {
                    Text("\(summary.unreadable) 条明细无法读取，仅计入日记统计。")
                }
            }.font(.subheadline).padding(.vertical, 4)
        } header: { Text(dates) } footer: { Text("按记录发生地的日期统计，同一天只计一次。") }
    }
}

private func readSelectedFile(_ url: URL) throws -> Data {
    let accessed = url.startAccessingSecurityScopedResource()
    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
    var coordinationError: NSError?
    var result: Result<Data, Error>?
    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
        result = Result { try Data(contentsOf: file) }
    }
    if let coordinationError { throw coordinationError }
    guard let result else { throw CocoaError(.fileReadUnknown) }; return try result.get()
}

private struct EntryRow: View {
    let entry: Entry
    let preview: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let category = Category(rawValue: entry.categoryRaw)
            Label(category?.title ?? entry.categoryRaw, systemImage: category?.symbol ?? "circle").font(.headline)
            if !preview.isEmpty { Text(preview).lineLimit(2) }
            Text(Review.display(entry.occurredAt, zone: TimeZone(identifier: entry.timeZoneID) ?? Review.utc, timeOnly: true)).font(.subheadline).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}

struct EntryDetail: View {
    let entry: Entry
    let edit: () -> Void
    let remove: () throws -> Void
    @State private var confirm = false
    @State private var error: String?
    var body: some View {
        let zone = TimeZone(identifier: entry.timeZoneID) ?? Review.utc
        Form {
            if entry.readingData != nil {
                Section("阅读明细") {
                    if let log = try? entry.readingLog() { Text(log.summary) }
                    else { Text("无法读取阅读明细，请保留原始备份。").foregroundStyle(.red) }
                }
            }
            if entry.hasWorkoutDetail { WorkoutDetailSection(entry: entry) }
            Section("原文") { Text(entry.note.isEmpty ? "未填写备注" : entry.note).textSelection(.enabled) }
            Section("发生时间") {
                Text("\(Review.display(entry.occurredAt, zone: zone)) · \(Review.display(entry.occurredAt, zone: zone, timeOnly: true))")
                Text(entry.timeZoneID).foregroundStyle(.secondary)
                if let minutes = entry.durationMinutes { LabeledContent("时长", value: "\(minutes) 分钟") }
            }
            Section {
                Button("修改记录", action: edit).keyboardShortcut("e", modifiers: .command).accessibilityIdentifier("edit-entry")
                Button("删除记录", role: .destructive) { confirm = true }.accessibilityIdentifier("delete-entry")
            }
        }.formStyle(.grouped).navigationTitle(Category(rawValue: entry.categoryRaw)?.title ?? "记录")
            .confirmationDialog("删除这条记录？", isPresented: $confirm, titleVisibility: .visible) {
                Button("确认删除", role: .destructive) { do { try remove() } catch { self.error = error.localizedDescription } }
                Button("取消", role: .cancel) {}
            }.alert("未能删除", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("好") {} } message: { Text(error ?? "") }
    }
}
