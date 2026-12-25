import SwiftUI

/// Holds app-wide state that isn't the journey: the startup diagnostics report.
@MainActor
@Observable
final class AppModel {
    var diagnostics: DiagnosticsReport?

    func runStartupDiagnostics() async {
        diagnostics = await StartupDiagnostics.run(environment: .live())
    }
}

@main
struct EverlightApp: App {
    @State private var model = AppModel()
    @State private var game: GameModel
    @State private var sync = SyncController()

    init() {
        Log.info(.startup, "app_launch", [
            ("configuration", .identifier(BuildInfo.current.configuration.rawValue))
        ])
        var store = LocalStore.live()
        #if DEBUG
        // Automated UI tests only: start from an empty journal, or a seeded
        // sample journey for screenshots. Not compiled into beta or release builds.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-EverlightUITestFreshStore") {
            store = LocalStore.temporary()
        }
        if let index = arguments.firstIndex(of: "-EverlightUITestScenario"), arguments.indices.contains(index + 1) {
            // A named store, so a test can relaunch and find its drafts again.
            let name = arguments[index + 1]
            store = LocalStore(directory: FileManager.default.temporaryDirectory
                .appendingPathComponent("Everlight-UITest-\(name)", isDirectory: true))
            if arguments.contains("-EverlightUITestReset") || store.loadJournal().events.isEmpty {
                try? FileManager.default.removeItem(at: store.directory)
                UITestScenario.seed(named: name, into: store)
            }
        }
        #endif
        _game = State(initialValue: GameModel(store: store, pack: AppContent.load()))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(game)
                .environment(sync)
                .task {
                    game.load()
                    sync.start(game: game)
                    await model.runStartupDiagnostics()
                }
                .onChange(of: game.journalGeneration) { _, _ in sync.enqueueNewRecords() }
        }
    }
}
