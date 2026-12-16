import SwiftData
import SwiftUI

struct EditorRequest: Identifiable {
    let id = UUID()
    var existing: Entry?
    var category: Category
    var reading: ReadingInput?
}

struct EntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let request: EditorRequest
    let didSave: (Entry) -> Void
    @State private var category: Category
    @State private var reading: ReadingInput?
    @State private var instant: Date
    @State private var zoneID: String
    @State private var note: String
    @State private var minutes: String
    @State private var problem = ""
    @State private var showError = false
    @State private var choosingZone = false
    @State private var expanded = false

    init(request: EditorRequest, didSave: @escaping (Entry) -> Void) {
        self.request = request
        self.didSave = didSave
        let entry = request.existing
        _category = State(initialValue: request.category)
        let log = try? entry?.readingLog()
        _reading = State(initialValue: log.map(ReadingInput.init(editing:)) ?? request.reading)
        _instant = State(initialValue: entry?.occurredAt ?? Date())
        _zoneID = State(initialValue: entry?.timeZoneID ?? TimeZone.current.identifier)
        _note = State(initialValue: entry?.note ?? "")
        _minutes = State(initialValue: entry?.durationMinutes.map(String.init) ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                if let fields = Binding($reading) {
                    ReadingFields(input: fields, editing: request.existing != nil)
                } else if request.existing?.readingData != nil {
                    Text("无法读取阅读明细，请保留原始备份。").foregroundStyle(.red)
                }
                if reading != nil {
                    Section {
                        noteField
                        if request.existing == nil {
                            Button { expanded.toggle() } label: {
                                Label(expanded ? "收起时间设置" : "时长和发生时间", systemImage: expanded ? "chevron.up" : "chevron.down")
                            }.accessibilityIdentifier("reading-options")
                        }
                    }
                } else {
                    Section("这件事") {
                        Picker("类别", selection: $category) {
                            ForEach(Category.allCases, id: \.self) { Text($0.title).tag($0) }
                        }.accessibilityIdentifier("category-picker")
                            .disabled(request.existing?.requiredCategory != nil)
                        if category == .exercise {
                            NavigationLink {
                                MuscleMapDemo()
                                    #if os(iOS)
                                    .toolbar(.hidden, for: .navigationBar)
                                    #endif
                            } label: {
                                Label("肌肉图谱", systemImage: "figure.strengthtraining.traditional")
                            }.accessibilityIdentifier("open-muscle-map")
                                .accessibilityHint("查看示例训练周，不会修改这条记录")
                        }
                        noteField
                    }
                }
                if reading == nil || request.existing != nil || expanded { timeFields }
            }
            .formStyle(.grouped)
            .navigationTitle(request.existing != nil ? "修改记录" : (reading == nil ? "记一件事" : "记录阅读"))
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.keyboardShortcut(.cancelAction) }
                if request.existing == nil && reading?.source != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button("换书") { reading?.chooseAgain() }.accessibilityIdentifier("reading-change")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) { Text("保存").frame(maxWidth: .infinity).padding(.vertical, 5) }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut("s", modifiers: .command)
                    .accessibilityIdentifier("save-entry").padding().background(.bar)
            }
            .sheet(isPresented: $choosingZone) { ZoneChooser(selected: $zoneID) }
            .alert("未能保存", isPresented: $showError) { Button("好") {} } message: { Text(problem) }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 440)
        #endif
    }

    private var noteField: some View {
        TextField(category.prompt, text: $note, axis: .vertical)
            .lineLimit(1...8).accessibilityLabel("备注，\(category.prompt)").accessibilityIdentifier("note-field")
    }

    @ViewBuilder private var timeFields: some View {
        Section("发生时间") {
            DatePicker("日期和时间", selection: $instant)
                .environment(\.timeZone, TimeZone(identifier: zoneID) ?? Review.utc)
            Button { choosingZone = true } label: { LabeledContent("发生地时区", value: zoneID) }
        }
        Section {
            TextField("时长（分钟，可不填）", text: $minutes)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .accessibilityLabel("时长，分钟，可不填")
        } footer: { Text("备注和时长都可以留空。") }
    }

    private func save() {
        let text = minutes.trimmingCharacters(in: .whitespacesAndNewlines)
        let number = Int(text)
        guard text.isEmpty || (number.map { (1...Int(Int32.max)).contains($0) } == true) else {
            problem = "时长请填写 1 至 2147483647 的整数，或留空。"; showError = true; return
        }
        do {
            if let reading, reading.source == nil, !reading.isExplicitlyNew {
                let query = FetchDescriptor<Entry>(predicate: #Predicate { $0.readingData != nil })
                if reading.needsChoice(in: ReadingBook.library(try context.fetch(query))) {
                    problem = "已有同名书，请选择已有书籍，或点击“新建另一本同名书”。"
                    showError = true
                    return
                }
            }
            let entry = try DiaryStore(context: context).save(existing: request.existing, category: category, occurredAt: instant,
                timeZoneID: zoneID, note: note, durationMinutes: number, reading: try reading?.record())
            didSave(entry); dismiss()
        } catch { problem = error.localizedDescription; showError = true }
    }
}

private struct ZoneChooser: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selected: String
    @State private var search = ""
    var body: some View {
        NavigationStack {
            List(Set(TimeZone.knownTimeZoneIdentifiers + [selected, "UTC"]).sorted().filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { id in
                Button { selected = id; dismiss() } label: {
                    HStack { Text(id); Spacer(); if id == selected { Image(systemName: "checkmark").accessibilityLabel("当前时区") } }
                }
            }.searchable(text: $search, prompt: "搜索时区，例如 Shanghai")
                .navigationTitle("发生地时区").toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 380)
        #endif
    }
}
