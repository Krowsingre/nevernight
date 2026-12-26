import Combine
import SwiftUI

/// The four permanent destinations, in Design III order.
enum Destination: Hashable, CaseIterable {
    case today, journal, calendar, restoration
}

/// Shared navigation state, so one screen can send the player to another
/// (for example "2 of 12 leads found" opens Restoration).
@MainActor
@Observable
final class Navigator {
    var selection: Destination = .today
    /// The game day the Calendar should show when it next appears.
    var calendarFocusDay: Int?
    var showingSettings = false
    var showingProgress = false

    func showCalendar(at day: Int) {
        calendarFocusDay = day
        selection = .calendar
    }
}

/// Chooses the screen for the journey's phase: welcome, the main tabs, or a
/// notice when no content pack is installed.
struct RootView: View {
    @Environment(GameModel.self) private var game
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch game.phase {
            case .loading:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).nightBackground()
            case .contentMissing:
                ContentMissingView()
            case .storageProblem(let problem):
                StorageProblemView(problem: problem)
            case .notStarted:
                WelcomeView()
            case .playing:
                MainTabs()
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                game.refresh()
                game.scheduleMidnightRefresh()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            Log.info(.calendar, "day_changed")
            game.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
            Log.info(.calendar, "time_zone_changed")
            game.refresh()
            game.scheduleMidnightRefresh()
        }
        .alert("Couldn't save", isPresented: Binding(get: { game.lastError != nil },
                                                    set: { if !$0 { game.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(game.lastError ?? "")
        }
    }
}

/// Bottom tabs on iPhone; an adaptive sidebar on iPad. Settings stays out of
/// the primary navigation and opens from the toolbar.
struct MainTabs: View {
    @State private var navigator = Navigator()

    var body: some View {
        @Bindable var navigator = navigator
        TabView(selection: $navigator.selection) {
            Tab("Today", systemImage: "sparkle", value: Destination.today) {
                NavigationStack { TodayView() }
            }
            Tab("Journal", systemImage: "book", value: Destination.journal) {
                NavigationStack { JournalView() }
            }
            Tab("Calendar", systemImage: "calendar", value: Destination.calendar) {
                NavigationStack { CalendarView() }
            }
            Tab("Restoration", systemImage: "diamond", value: Destination.restoration) {
                NavigationStack { RestorationView() }
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .sheet(isPresented: $navigator.showingSettings) { SettingsView() }
        .sheet(isPresented: $navigator.showingProgress) { ProgressSheet() }
        .environment(navigator)
    }
}

/// Progress and Settings, in the toolbar of every primary screen.
struct ScreenToolbar: ToolbarContent {
    @Environment(Navigator.self) private var navigator

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { navigator.showingProgress = true } label: {
                Label("Progress", systemImage: "sparkle").labelStyle(.titleAndIcon)
            }
            .tint(Theme.gold)
            .accessibilityIdentifier("open_progress")
            Button { navigator.showingSettings = true } label: {
                Label("Settings", systemImage: "slider.horizontal.3")
            }
            .accessibilityIdentifier("open_settings")
        }
    }
}

/// The first screen before a journey begins. It looks in iCloud for a journey
/// already begun on another device before offering a new one (SYNC_SPEC §7.1).
struct WelcomeView: View {
    @Environment(GameModel.self) private var game
    @Environment(SyncController.self) private var sync
    private let build = BuildInfo.current

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.l) {
                    SceneArt(seasonIndex: 0)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.hero))
                    Text("The Chronicles of Everlight")
                        .font(Theme.display())
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("app_title")
                    if build.configuration.showsBetaBadge {
                        Text("Beta")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().strokeBorder(Theme.gold))
                            .accessibilityIdentifier("beta_badge")
                    }
                    Text("A year of nights. One card each evening, and your journal of the road.")
                        .font(Theme.journal(.title3))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.mist)
                    if sync.initialCheckDone {
                        Button("Begin the journey") { game.startJourney() }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("begin_journey")
                            .padding(.top, Theme.Space.l)
                        if sync.status != .upToDate && sync.status != .off {
                            Text("iCloud: \(sync.statusText). If you began a journey on another device, it will appear once iCloud catches up.")
                                .font(.footnote)
                                .foregroundStyle(Theme.mist)
                                .multilineTextAlignment(.center)
                        }
                    } else {
                        HStack(spacing: Theme.Space.s) {
                            ProgressView()
                            Text("Checking iCloud for a journey you've already begun…")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.mist)
                        .padding(.top, Theme.Space.l)
                        .accessibilityIdentifier("initial_icloud_check")
                    }
                    Text("Day 1 is today. Each day ends at midnight where you are.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mist)
                        .multilineTextAlignment(.center)
                    Text("Version \(build.appVersion) (\(build.buildNumber)) · Krowsingre Publishing")
                        .font(.footnote)
                        .foregroundStyle(Theme.mist)
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                        .accessibilityIdentifier("open_diagnostics")
                        .frame(minHeight: Theme.minimumTarget)
                }
                .padding(Theme.Space.xl)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .nightBackground()
        }
    }
}

struct ContentMissingView: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.l) {
                Text("The story isn't installed").font(Theme.heading())
                Text("This build has no content pack. Install a build that includes one.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.mist)
                NavigationLink("Diagnostics") { DiagnosticsView() }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nightBackground()
        }
    }
}

/// Shown when the journal exists but can't be used. Nothing is written and no
/// new journey is offered until it is resolved (audit NN-03).
struct StorageProblemView: View {
    @Environment(GameModel.self) private var game
    let problem: StorageProblem

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Image(systemName: "book.closed").font(.largeTitle).foregroundStyle(Theme.gold).accessibilityHidden(true)
                    switch problem {
                    case .unavailable:
                        Text("Your journal can't be opened yet").font(Theme.heading())
                        Text("This usually means the device hasn't been unlocked since it restarted. Your writing is safe. Unlock the device, then try again.")
                    case .corrupted(let copy, let backup):
                        Text("Your journal needs repair").font(Theme.heading())
                        Text("The journal file on this device couldn't be read. Nothing has been changed or deleted, and a copy of the file has been kept\(copy == nil ? "" : " for recovery").")
                        if backup {
                            Text("A backup from before the last save is available.")
                            Button("Restore from backup") { _ = game.restoreBackup() }
                                .buttonStyle(PrimaryButtonStyle())
                                .accessibilityIdentifier("restore_backup")
                        }
                        if let copy {
                            ShareLink(item: copy) { Label("Send the damaged file for help", systemImage: "square.and.arrow.up") }
                                .buttonStyle(OutlineButtonStyle())
                        }
                        Text("If you use iCloud, your writing may also be safe there. Don't delete the app.")
                            .font(.footnote).foregroundStyle(Theme.mist)
                    case .unsupported(let version):
                        Text("Update Everlight to open your journal").font(Theme.heading())
                        Text("Your journal was saved by a newer version of the app (format \(version)). Update the app on this device to continue. Nothing has been changed.")
                    }
                    Button("Try again") { game.retryLoad() }
                        .buttonStyle(OutlineButtonStyle())
                        .accessibilityIdentifier("retry_load")
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                        .frame(minHeight: Theme.minimumTarget)
                }
                .padding(Theme.Space.xl)
                .frame(maxWidth: 600)
                .frame(maxWidth: .infinity)
            }
            .nightBackground()
            .accessibilityIdentifier("storage_problem")
        }
    }
}
