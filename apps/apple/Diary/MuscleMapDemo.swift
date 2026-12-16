import SwiftUI

struct MuscleMapDemo: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection = MuscleMapSelection()
    @State private var replay: UUID?
    @State private var showingSettings = false

    var body: some View {
        GeometryReader { proxy in
            let width = min(535, proxy.size.width - 28)
            let cardHeight = max(435, width * 564 / 535)
            ZStack(alignment: .topTrailing) {
                Color(red: 0.915, green: 0.922, blue: 0.914).ignoresSafeArea()
                    .onTapGesture { clearFocus() }
                ScrollView {
                    VStack(spacing: 9) {
                        Text("Muscle Map").font(.system(size: 29, weight: .heavy, design: .rounded)).tracking(-1.3)
                            .onTapGesture { clearFocus() }
                        Text("Press on days to see body activations for days separately.")
                            .font(.system(size: 12)).multilineTextAlignment(.center).foregroundStyle(.secondary)
                        HStack(spacing: 7) {
                            Button("Play with settings") { clearFocus(); showingSettings = true }
                                .popover(isPresented: $showingSettings) { settings.presentationCompactAdaptation(.popover) }
                            Button { replay = UUID() } label: {
                                Label("Replay", systemImage: "play.fill")
                            }.accessibilityIdentifier("map-replay")
                        }.buttonStyle(MapPillStyle())
                        MuscleMapCard(selection: $selection, onInteract: { replay = nil })
                            .frame(width: width, height: cardHeight).padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, max(46, (proxy.size.height - cardHeight - 135) / 2))
                    .padding(.bottom, 16)
                    .background(Color.clear.contentShape(Rectangle()).onTapGesture { clearFocus() })
                }.scrollBounceBehavior(.basedOnSize)
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold))
                        .frame(width: 30, height: 30).background(Color.white.opacity(0.8), in: Circle())
                        .frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("关闭肌肉图谱演示").padding(4)
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 620)
        #endif
        .foregroundStyle(.black).environment(\.colorScheme, .light)
        .task(id: replay) {
            // Changing the token (including manual input) cancels the old sequence.
            guard replay != nil else { return }
            selection = .init()
            guard !reduceMotion else { return }
            do {
                try await Task.sleep(for: .milliseconds(450)); selection.muscle = .abs
                try await Task.sleep(for: .seconds(1)); selection.muscle = nil
                try await Task.sleep(for: .milliseconds(340)); selection.period = .week
                try await Task.sleep(for: .milliseconds(440)); selection.muscle = .sideDelts
                try await Task.sleep(for: .seconds(1)); selection = .init()
                replay = nil
            } catch { /* A newer interaction owns the selection. */ }
        }
    }

    private func clearFocus() { replay = nil; selection.muscle = nil }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Play with settings").font(.headline)
            Picker("Figure", selection: $selection.female) {
                Text("Male").tag(false); Text("Female").tag(true)
            }.pickerStyle(.segmented)
            Button("Reset to March 26") { selection = .init(); showingSettings = false }
        }.padding().frame(width: 235).environment(\.colorScheme, .light)
    }
}

private struct MapPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 14).frame(height: 30)
            .background(.white.opacity(configuration.isPressed ? 0.7 : 1), in: Capsule())
    }
}

#Preview { MuscleMapDemo() }
