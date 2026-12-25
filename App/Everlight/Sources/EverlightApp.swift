import SwiftUI

/// Holds app-wide state. In Phase 0 that is only the startup diagnostics report.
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

    init() {
        Log.info(.startup, "app_launch", [
            ("configuration", .identifier(BuildInfo.current.configuration.rawValue))
        ])
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.runStartupDiagnostics() }
        }
    }
}
