import SwiftData
import SwiftUI

@main
struct DiaryApp: App {
    private let database: Result<ModelContainer, Error>

    init() {
        database = Result {
            let configuration: ModelConfiguration
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if let flag = args.firstIndex(of: "-ui-test-store"), args.indices.contains(flag + 1),
               let id = UUID(uuidString: args[flag + 1]) {
                let directory = URL.applicationSupportDirectory.appending(path: "DiaryUITests", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                configuration = ModelConfiguration(url: directory.appending(path: "\(id).store"), cloudKitDatabase: .none)
            } else {
                configuration = ModelConfiguration(cloudKitDatabase: .none)
            }
            #else
            configuration = ModelConfiguration(cloudKitDatabase: .none)
            #endif
            return try ModelContainer(for: Entry.self, WorkoutDraft.self, configurations: configuration)
        }
    }

    var body: some Scene {
        WindowGroup("定投日记") {
            switch database {
            case let .success(container):
                JournalView().modelContainer(container)
            case let .failure(error):
                ContentUnavailableView("无法打开本机日记", systemImage: "exclamationmark.triangle", description: Text(error.localizedDescription))
            }
        }
        #if os(macOS)
        .defaultSize(width: 980, height: 670)
        .commands { CommandGroup(replacing: .newItem) {} }
        #endif
    }
}
