import SwiftData
import SwiftUI

private enum SetInput {
    static func kilograms(_ grams: Int) -> String {
        (Double(grams) / 1000).formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
    }
    static func description(_ set: WorkoutSet) -> String {
        "\(set.weightGrams.map { kilograms($0) + " kg" } ?? "自重") × \(set.reps) 次"
    }
    static func make(_ exercise: WorkoutExercise, _ weight: String, _ reps: String) -> WorkoutSet? {
        guard let n = Int(reps), (1...999).contains(n) else { return nil }
        let text = weight.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        var grams: Int?
        if !text.isEmpty {
            guard text.range(of: #"\A[0-9]{1,4}(\.[0-9]{1,3})?\z"#, options: .regularExpression) != nil,
                  let kg = Double(text), kg <= 1000 else { return nil }
            grams = Int((kg * 1000).rounded())
        }
        return WorkoutSet(exerciseID: exercise.rawValue, reps: n, weightGrams: grams)
    }
}

private struct ExercisePicker: View {
    @Binding var exercise: WorkoutExercise
    var body: some View {
        Picker("动作", selection: $exercise) {
            ForEach(WorkoutExercise.allCases) { Text($0.title).tag($0) }
        }.accessibilityIdentifier("workout-exercise")
    }
}

private struct SetSelection: Identifiable {
    let id: Int
    let set: WorkoutSet
}

private struct SetValues: View {
    @Binding var weight: String
    @Binding var reps: String

    var body: some View {
        LabeledContent("重量（kg）") {
            TextField("自重可留空", text: $weight)
                #if os(iOS)
                .keyboardType(.decimalPad)
                #endif
                .multilineTextAlignment(.trailing).accessibilityIdentifier("set-weight")
        }
        Stepper(value: Binding(get: { Int(reps) ?? 1 }, set: { reps = String($0) }), in: 1...999) {
            HStack {
                Text("次数"); Spacer()
                TextField("次数", text: $reps)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .multilineTextAlignment(.trailing).frame(maxWidth: 75).accessibilityIdentifier("set-reps")
            }
        }
    }
}

struct WorkoutDetailSection: View {
    @Environment(\.modelContext) private var context
    let entry: Entry
    @State private var editing: SetSelection?

    var body: some View {
        Section("训练明细") {
            if let log = try? entry.workoutLog() {
                Text(log.summary).foregroundStyle(.secondary)
                ForEach(Array(log.sets.enumerated()), id: \.offset) { i, set in
                    Button { editing = SetSelection(id: i, set: set) } label: {
                        LabeledContent("\(i + 1). \(WorkoutExercise(rawValue: set.exerciseID)?.title ?? set.exerciseID)", value: SetInput.description(set))
                    }.accessibilityIdentifier("workout-saved-set-\(i)")
                }
            } else { Text("无法读取训练明细，请保留原始备份。").foregroundStyle(.secondary) }
        }.sheet(item: $editing) { selection in
            SetCorrection(set: selection.set) { corrected in
                try WorkoutStore(context: context).replaceSet(at: selection.id, with: corrected, in: entry)
            }
        }
    }
}

private struct SetCorrection: View {
    @Environment(\.dismiss) private var dismiss
    let save: (WorkoutSet) throws -> Void
    @State private var exercise: WorkoutExercise
    @State private var weight: String
    @State private var reps: String
    @State private var problem: String?
    init(set: WorkoutSet, save: @escaping (WorkoutSet) throws -> Void) {
        self.save = save
        _exercise = State(initialValue: WorkoutExercise(rawValue: set.exerciseID) ?? .benchPress)
        _weight = State(initialValue: set.weightGrams.map(SetInput.kilograms) ?? "")
        _reps = State(initialValue: String(set.reps))
    }
    var body: some View {
        NavigationStack {
            Form {
                ExercisePicker(exercise: $exercise)
                SetValues(weight: $weight, reps: $reps)
                if let problem { Text(problem).foregroundStyle(.red) }
            }.formStyle(.grouped).navigationTitle("修改这一组")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            guard let set = SetInput.make(exercise, weight, reps) else { return }
                            do { try save(set); dismiss() } catch { problem = error.localizedDescription }
                        }.disabled(SetInput.make(exercise, weight, reps) == nil)
                    }
                }
        }
    }
}

#if os(iOS)
struct WorkoutLauncher: View {
    @Environment(\.modelContext) private var context
    @Query private var drafts: [WorkoutDraft]
    let history: [Entry]
    @State private var selected: WorkoutDraft?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading) {
            Button {
                do { selected = try WorkoutStore(context: context).start() } catch { problem = error.localizedDescription }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "dumbbell.fill").foregroundStyle(.mint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(drafts.isEmpty ? "开始训练" : "继续训练").font(.headline)
                        Text(drafts.isEmpty ? "逐组记录动作、重量和次数" : "上次记下的组数已保留在本机").font(.caption).foregroundStyle(.secondary)
                    }; Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }.padding(16).background(Color(white: 0.19), in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).accessibilityIdentifier("workout-start")
            if let problem { Text(problem).foregroundStyle(.red) }
        }.sheet(item: $selected) { draft in WorkoutSessionView(draft: draft, history: history) }
    }
}

private struct WorkoutSessionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let draft: WorkoutDraft
    let history: [Entry]
    @State private var exercise = WorkoutExercise.benchPress
    @State private var weight = ""
    @State private var reps = ""
    @State private var previous: WorkoutSet?
    @State private var problem: String?
    @State private var confirmDiscard = false
    @State private var finishing = false
    @State private var restUntil: Date?
    @FocusState private var keyboard: Bool
    @State private var editing: SetSelection?

    var body: some View {
        let log = try? draft.log()
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    if let log {
                        Section("已记录 · \(log.sets.count) 组") {
                            ExercisePicker(exercise: $exercise).pickerStyle(.menu)
                        }
                        ForEach(log.groups(selecting: exercise)) { group in
                            exerciseSection(group, in: log)
                        }
                    } else { Text("无法读取草稿，请勿丢弃。").foregroundStyle(.red) }
                    if let problem { Text(problem).foregroundStyle(.red) }
                    Button("丢弃本次草稿", role: .destructive) { confirmDiscard = true }
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: exercise) { _, selected in
                    keyboard = false
                    prefill()
                    proxy.scrollTo(selected, anchor: .top)
                }
            }.navigationTitle("训练记录").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("稍后继续") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成训练") {
                            guard !finishing else { return }; finishing = true
                            do { _ = try WorkoutStore(context: context).finish(draft); dismiss() }
                            catch { finishing = false; problem = error.localizedDescription }
                        }.disabled(finishing || (log?.sets.isEmpty ?? true)).accessibilityIdentifier("workout-finish")
                    }
                }
                .confirmationDialog("丢弃已记下的所有组？", isPresented: $confirmDiscard) {
                    Button("丢弃草稿", role: .destructive) {
                        do { try WorkoutStore(context: context).discard(draft); dismiss() }
                        catch { problem = error.localizedDescription }
                    }
                }
        }.onAppear {
            if let last = try? draft.log().sets.last, let id = WorkoutExercise(rawValue: last.exerciseID) { exercise = id }
            prefill()
        }
        .sheet(item: $editing) { selection in
            SetCorrection(set: selection.set) { corrected in
                try WorkoutStore(context: context).replaceSet(at: selection.id, with: corrected, in: draft)
                refreshInput(afterChanging: selection.set, to: corrected)
            }
        }
    }

    private func exerciseSection(_ group: WorkoutLog.ExerciseGroup, in log: WorkoutLog) -> some View {
        let active = group.exercise == exercise
        return Section {
            Button { exercise = group.exercise } label: {
                HStack {
                    Text(group.exercise.title).font(.headline)
                    Text("\(group.indices.count) 组").foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                    Text(active ? "当前动作" : "继续记组").font(.subheadline).foregroundStyle(Color.accentColor)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("workout-group-\(group.exercise.id)")
            .id(group.exercise)
            if active { nextSet }
            ForEach(Array(group.indices.enumerated()), id: \.element) { number, index in
                let set = log.sets[index]
                Button {
                    keyboard = false
                    editing = SetSelection(id: index, set: set)
                } label: {
                    LabeledContent("第 \(number + 1) 组", value: SetInput.description(set))
                        .monospacedDigit().contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workout-draft-set-\(index)")
                .swipeActions {
                    Button("删除", role: .destructive) {
                        do {
                            try WorkoutStore(context: context).removeSet(at: index, from: draft)
                            refreshInput(afterChanging: set, to: nil)
                        } catch { problem = error.localizedDescription }
                    }
                }
            }
        }
    }

    @ViewBuilder private var nextSet: some View {
        if let previous {
            Text("上次完成：\(SetInput.description(previous))").font(.footnote).foregroundStyle(.secondary)
        }
        SetValues(weight: $weight, reps: $reps).focused($keyboard)
        Button {
            guard let set = SetInput.make(exercise, weight, reps) else { return }
            do {
                try WorkoutStore(context: context).append(set, to: draft)
                keyboard = false; problem = nil; restUntil = .now.addingTimeInterval(60)
            } catch { problem = error.localizedDescription }
        } label: { Label("记下一组", systemImage: "checkmark.circle.fill") }
            .accessibilityIdentifier("workout-log-set").disabled(SetInput.make(exercise, weight, reps) == nil)
        if let until = restUntil {
            HStack {
                Label("组间休息", systemImage: "timer"); Spacer()
                Text(timerInterval: min(Date.now, until)...until, countsDown: true).monospacedDigit()
                    .fixedSize()
                Button("跳过") { restUntil = nil }.buttonStyle(.borderless)
            }
        }
    }

    private func refreshInput(afterChanging set: WorkoutSet, to corrected: WorkoutSet?) {
        problem = nil
        if set.exerciseID == exercise.id || corrected?.exerciseID == exercise.id { prefill() }
    }

    private func prefill() {
        do {
            let suggestion = try draft.suggestion(for: exercise, newestFirst: history)
            previous = suggestion.previous
            reps = String(suggestion.next.reps)
            weight = suggestion.next.weightGrams.map(SetInput.kilograms) ?? ""
        } catch { problem = error.localizedDescription }
    }
}
#endif
