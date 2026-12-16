import SwiftData
import SwiftUI

struct ReadingInput {
    var source: ReadingLog?
    var title = "" {
        didSet { if title != oldValue { confirmedNewTitle = nil } }
    }
    var rereading = false
    var unit: ReadingPosition.Unit = .page
    private var values: [ReadingPosition.Unit: String] = [:]
    var value: String {
        get { values[unit] ?? "" }
        set { values[unit] = newValue }
    }
    var finished = false
    var bookmark: ReadingPosition?
    private var confirmedNewTitle: String?
    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isExplicitlyNew: Bool { confirmedNewTitle == trimmedTitle }

    init() {}
    init(editing log: ReadingLog) {
        source = log
        unit = log.position?.unit ?? .page
        value = log.position?.value ?? ""
        finished = log.finished
    }
    init(book: ReadingBook) { select(book) }

    mutating func select(_ book: ReadingBook) {
        source = book.current.latest.log
        rereading = book.current.finished
        bookmark = rereading ? nil : book.current.bookmark
        if values.values.allSatisfy(\.isEmpty) { unit = book.current.bookmark?.unit ?? .page }
    }
    mutating func chooseAgain() {
        source = nil
        rereading = false
        bookmark = nil
        title = ""
        confirmedNewTitle = nil
    }
    mutating func confirmNew() { confirmedNewTitle = trimmedTitle }
    func needsChoice(in books: [ReadingBook]) -> Bool {
        source == nil && !isExplicitlyNew && books.contains {
            $0.title.localizedCaseInsensitiveCompare(trimmedTitle) == .orderedSame
        }
    }
    func record() throws -> ReadingLog {
        var log: ReadingLog
        if let source, !rereading { log = source }
        else { log = try ReadingLog.start(title: title, rereading: source) }
        guard !log.title.isEmpty else { throw ReadingError.invalid }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        log.position = text.isEmpty ? nil : ReadingPosition(unit: unit, value: text)
        try log.position?.validate()
        log.finished = finished
        return log
    }
}

private extension ReadingBook {
    var contextLine: String {
        let position = current.bookmark?.label ?? "无书签"
        let count = rounds.reduce(0) { $0 + $1.items.count }
        return "\(position) · \(count) 次 · \(current.latest.entry.readingTime)"
    }
}

extension Entry {
    var readingTime: String {
        let zone = TimeZone(identifier: timeZoneID) ?? Review.utc
        var style = Date.FormatStyle(date: .numeric, time: .shortened)
        style.locale = Locale(identifier: "zh_Hans_CN")
        style.timeZone = zone
        return occurredAt.formatted(style)
    }
}

struct ReadingFields: View {
    @Binding var input: ReadingInput
    let editing: Bool
    @Query(filter: #Predicate<Entry> { $0.readingData != nil }) private var records: [Entry]
    @FocusState private var focused: Field?
    private enum Field { case title, position }

    var body: some View {
        Section {
            if let source = input.source {
                VStack(alignment: .leading, spacing: 6) {
                    Text(input.rereading ? "重读《\(source.title)》" : "《\(source.title)》")
                        .font(.headline).lineLimit(editing ? nil : 2)
                    if let bookmark = input.bookmark { Text("上次读到：\(bookmark.label)").foregroundStyle(.secondary) }
                }
                if editing {
                    Menu("更正所属书籍") {
                        ForEach(ReadingBook.library(records)) { book in
                            Menu("\(book.title) · \(book.contextLine)") {
                                ForEach(Array(book.rounds.enumerated()), id: \.element.id) { index, round in
                                    Button("第 \(book.rounds.count - index) 轮 · \(round.bookmark?.label ?? "无书签")") {
                                        input.source = round.latest.log
                                    }
                                }
                            }
                        }
                        Button("关联新书") { input.chooseAgain(); focused = .title }
                    }
                }
            } else {
                TextField("书名", text: $input.title).focused($focused, equals: .title)
                    .accessibilityIdentifier("reading-title")
                if !input.trimmedTitle.isEmpty { matches }
            }
            Picker("位置单位", selection: $input.unit) {
                ForEach(ReadingPosition.Unit.allCases, id: \.self) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented)
            TextField("读到哪里（\(input.unit.label)，可留空）", text: $input.value)
                #if os(iOS)
                .keyboardType(input.unit == .chapter ? .default : .numberPad)
                #endif
                .focused($focused, equals: .position)
                .accessibilityIdentifier("reading-position")
            Toggle("这本读完了", isOn: $input.finished).accessibilityIdentifier("reading-finished")
        }
        .onChange(of: input.source?.bookID) { _, bookID in
            if bookID == nil { focused = .title }
        }
        .onAppear { if !editing && input.source != nil { focused = .position } }
    }

    @ViewBuilder private var matches: some View {
        let books = ReadingBook.library(records).filter { $0.title.localizedCaseInsensitiveContains(input.trimmedTitle) }
        if input.isExplicitlyNew {
            Text("将新建另一本同名书").font(.subheadline).foregroundStyle(.secondary)
        } else if input.needsChoice(in: books) {
            Text("已有同名书，请选择已有记录或明确新建。").font(.subheadline)
            Button("新建另一本同名书") { input.confirmNew(); focused = .position }
                .accessibilityIdentifier("reading-confirm-new")
        }
        ForEach(books) { book in
            Button {
                if editing { input.source = book.current.latest.log }
                else { input.select(book) }
                focused = .position
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(editing ? "关联" : (book.current.finished ? "重读" : "续记"))《\(book.title)》")
                    Text(book.contextLine).font(.caption).foregroundStyle(.secondary)
                }
            }.accessibilityIdentifier("reading-match-\(book.id)")
        }
    }
}

#if os(iOS)
struct ReadingLauncher: View {
    let records: [Entry]
    let quickAdd: () -> Void
    @State private var editor: EditorRequest?
    private struct Browser: Identifiable {
        let id = UUID()
        var selected: String?
    }
    @State private var browser: Browser?
    @State private var pendingInput: ReadingInput?

    private func write(_ input: ReadingInput) {
        editor = EditorRequest(category: .reading, reading: input)
    }
    var body: some View {
        let books = ReadingBook.library(records)
        let recent = books.first { !$0.current.finished }
        VStack(alignment: .leading, spacing: 12) {
            if let recent {
                Button { browser = Browser(selected: recent.id) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(recent.title).font(.headline)
                            Text(recent.current.bookmark.map { "上次读到：\($0.label)" } ?? "还没有书签")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(); Image(systemName: "chevron.right")
                    }.contentShape(Rectangle())
                }.accessibilityIdentifier("reading-history").accessibilityHint("查看这本书的阅读历史")
                Button { write(ReadingInput(book: recent)) } label: {
                    Text("继续记录").frame(maxWidth: .infinity, minHeight: 36)
                }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
                    .accessibilityIdentifier("reading-continue")
            } else if books.isEmpty {
                Text("最近在读什么？").font(.headline)
                Text("记下书名，下次就能接着记。也可以不选书，只写一条日记。")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { actions(empty: books.isEmpty) }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 0) { actions(empty: books.isEmpty) }
            }.foregroundStyle(.mint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(Color(white: 0.19), in: RoundedRectangle(cornerRadius: 14))
        .sheet(item: $editor) { request in
            EntryEditor(request: request) { _ in }
                .presentationDetents(request.reading?.source == nil ? [.large] : [.medium, .large])
        }
        .sheet(item: $browser, onDismiss: {
            if let input = pendingInput { pendingInput = nil; write(input) }
        }) { route in
            ReadingBrowser(selected: route.selected) { input in
                pendingInput = input; browser = nil
            }
        }
    }

    @ViewBuilder private func actions(empty: Bool) -> some View {
        Button { write(ReadingInput()) } label: {
            Label(empty ? "记第一本书" : "新书", systemImage: "plus").frame(minHeight: 44)
        }.accessibilityIdentifier("reading-new")
        if empty {
            Button(action: quickAdd) { Text("只记一条日记").frame(minHeight: 44) }
                .accessibilityIdentifier("reading-quick")
        } else {
            Button { browser = Browser() } label: { Text("全部书籍").frame(minHeight: 44) }
                .accessibilityIdentifier("reading-library")
        }
    }
}

private struct ReadingBrowser: View {
    @State var selected: String?
    let record: (ReadingInput) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Entry> { $0.readingData != nil }) private var records: [Entry]
    @State private var detailID: String?
    @State private var editor: EditorRequest?

    var body: some View {
        let books = ReadingBook.library(records)
        let current = books.first { $0.id == selected }
        NavigationStack {
            List {
                if let book = current {
                    Text(book.title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Button(book.current.finished ? "重新读这本" : "继续记录") {
                        record(ReadingInput(book: book))
                    }.accessibilityIdentifier("reading-record-book")
                    ForEach(Array(book.rounds.enumerated()), id: \.element.id) { index, round in
                        Section("第 \(book.rounds.count - index) 轮 · \(round.finished ? "已读完" : "未读完")") {
                            ForEach(round.items) { item in
                                Button { detailID = item.id } label: {
                                    ReadingRow(entry: item.entry, log: item.log, showTitle: false)
                                }.buttonStyle(.plain).accessibilityIdentifier("reading-item-\(item.id)")
                            }
                        }
                    }
                } else if books.isEmpty {
                    Text("还没有关联书籍的记录").foregroundStyle(.secondary)
                } else {
                    ForEach(books) { book in
                        Button { selected = book.id } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(book.title).font(.headline)
                                Text("\(book.current.finished ? "已读完" : "在读") · \(book.contextLine)")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("reading-book-\(book.id)")
                    }
                }
            }.navigationTitle(current == nil ? "全部书籍" : "阅读历史")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if current != nil {
                        ToolbarItem(placement: .topBarLeading) { Button("全部书籍") { selected = nil } }
                    }
                    ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } }
                }
                .navigationDestination(item: $detailID) { id in
                    if let entry = records.first(where: { $0.id == id }) {
                        EntryDetail(entry: entry, edit: {
                            editor = EditorRequest(existing: entry, category: .reading)
                        }, remove: {
                            try DiaryStore(context: context).remove(entry)
                            detailID = nil
                        })
                    }
                }
        }.sheet(item: $editor) { request in EntryEditor(request: request) { _ in } }
    }
}

struct ReadingRow: View {
    let entry: Entry
    let log: ReadingLog?
    let showTitle: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entry.readingTime).font(.caption).foregroundStyle(.secondary)
            if let log {
                if showTitle { Text(log.title).font(.headline) }
                let parts = [log.position?.label, entry.durationMinutes.map { "\($0) 分钟" }, log.finished ? "已读完" : nil].compactMap { $0 }
                if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary) }
                if !entry.note.isEmpty { Text(entry.note).lineLimit(showTitle ? 3 : nil) }
                else if parts.isEmpty && !showTitle { Text("读了一会儿") }
            } else {
                Text(entry.previewText.isEmpty ? "读了一会儿" : entry.previewText).lineLimit(3)
                if let minutes = entry.durationMinutes { Text("\(minutes) 分钟").font(.subheadline) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }
}
#endif
