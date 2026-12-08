import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard
    /// The transaction list, shown as "Monitoring" (the web app renamed it; the case keeps its name).
    case transactions
    case accounts
    case budgets
    case goals
    /// Opened from Settings ▸ Exchange rates, not listed in the sidebar.
    case converter
    case settings

    var id: String { rawValue }

    /// The five sections in the sidebar, reachable with ⌘1–⌘5.
    static let navigation: [AppSection] = [.dashboard, .transactions, .accounts, .budgets, .goals]

    /// The section's name in the interface language.
    var title: String {
        switch self {
        case .dashboard: L("Dashboard")
        case .transactions: L("Monitoring")
        case .accounts: L("Accounts")
        case .budgets: L("Budgets")
        case .goals: L("Goals")
        case .converter: L("Converter")
        case .settings: L("Settings")
        }
    }

    var icon: String {
        switch self {
        case .dashboard: "square.grid.2x2.fill"
        case .transactions: "list.bullet.rectangle.portrait.fill"
        case .accounts: "creditcard.fill"
        case .budgets: "chart.pie.fill"
        case .goals: "target"
        case .converter: "arrow.left.arrow.right.circle.fill"
        case .settings: "gearshape.fill"
        }
    }

    /// The window title: just the app on the Dashboard, "Budgets · Fintrack" elsewhere (Window menu, Mission Control).
    var windowTitle: String {
        self == .dashboard ? "Fintrack" : "\(title) · Fintrack"
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            // Second mesh INSIDE the content view: with fullSizeContentView the
            // content extends under the title bar, so this fills the strip the
            // window background can't reach in full screen. Identical phase to
            // the window-level mesh (time-derived points), so they overlay
            // seamlessly.
            FTBackground()
            navigationSplitView
        }
        // Full screen has no title bar and no toolbar (Tahoe would pin a glass
        // bar) — draw our own always-visible traffic lights, Telegram-style.
        .overlay(alignment: .topLeading) {
            if store.isFullscreen {
                FullscreenTrafficLights()
                    .padding(.leading, 10)
                    .padding(.top, 2)
            }
        }
        .background(WindowConfigurator(colorScheme: colorScheme))
    }

    private var navigationSplitView: some View {
        // Reading the language here re-renders the sidebar labels when it changes. Only the detail column is
        // re-created (below): re-creating the whole split view made AppKit lose the sidebar's title-bar inset.
        let language = LanguageSettings.shared.lang
        return NavigationSplitView {
            List(selection: sidebarSelection) {
                Section {
                    ForEach(AppSection.navigation) { s in
                        // Keyed on the language too: list rows otherwise keep their old text after a switch.
                        Label(s.title, systemImage: s.icon).tag(s).id("\(s.id)-\(language.rawValue)")
                    }
                } header: {
                    appMark
                        .padding(.bottom, 10)
                }

                Section {
                    Label(AppSection.settings.title, systemImage: AppSection.settings.icon)
                        .tag(AppSection.settings)
                        .id("settings-\(language.rawValue)")
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
            // The sidebar's scroll pocket also paints a darkened strip when
            // full screen removes the toolbar — hide it there too.
            .scrollEdgeEffectHidden(store.isFullscreen, for: .top)
        } detail: {
            // Minute-tick keeps "this month" totals, budget resets and
            // Today/Yesterday labels honest across midnight and month rollover.
            TimelineView(.everyMinute) { _ in
                detail
            }
            // A new language re-creates the screen, so every L() in it runs again.
            .id(language)
            .navigationTitle(store.activeSection.windowTitle)
            // The title names the window (Window menu, Mission Control) but stays out of the toolbar.
            .toolbar(removing: .title)
            // Let the toolbar's Liquid Glass float directly over the mesh —
            // no opaque title-bar strip.
            .toolbarBackground(.hidden, for: .windowToolbar)
            // Full screen: no window toolbar at all — Tahoe would pin it as a
            // permanent bar. FullscreenChrome adds always-visible traffic
            // lights instead (the Telegram look).
            .toolbar(store.isFullscreen ? .hidden : .automatic, for: .windowToolbar)
            // In full screen the detail scroll view projects its top scroll
            // pocket into the pinned toolbar overlay — a charcoal band AppKit
            // re-shows every frame, so it can only be disabled at the source.
            .scrollEdgeEffectHidden(store.isFullscreen, for: .top)
        }
        // One ambient mesh for the whole window — it runs edge to edge, so the
        // floating glass sidebar and toolbar refract it (Liquid Glass HIG).
        .containerBackground(for: .window) {
            FTBackground()
        }
        // Applied at the split-view level too: in full screen the title-bar
        // strip spans BOTH columns and would otherwise draw an opaque gray bar.
        .toolbarBackground(.hidden, for: .windowToolbar)
        // App-wide accent: mint in dark, brand green in light — sidebar
        // selection, buttons and pickers all follow (Assets.xcassets AccentColor matches).
        .tint(FT.accent)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            store.isFullscreen = true
            FullscreenChrome.start()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            store.isFullscreen = false
            FullscreenChrome.stop()
        }
        .alert(
            L("Couldn’t save your data"),
            isPresented: Binding(
                get: { store.saveError != nil },
                set: { if !$0 { store.clearSaveError() } }
            )
        ) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(store.saveError ?? "")
        }
        .alert(
            L("Problem reading your data"),
            isPresented: Binding(
                get: { store.loadError != nil },
                set: { if !$0 { store.clearLoadError() } }
            )
        ) {
            Button(L("OK"), role: .cancel) {}
        } message: {
            Text(store.loadError ?? "")
        }
    }

    private var appMark: some View {
        HStack(spacing: 10) {
            BrandMark(size: 32)
            Text("Fintrack")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
        }
        // Constant clearance for the traffic lights over the sidebar's
        // top-left corner: windowed they're always there, full screen they
        // slide into this same gap on reveal — so they never cross the mark
        // (matches Notes / To Do).
        .padding(.top, 34)
    }

    /// The Converter opens from Settings, so Settings stays highlighted while it shows.
    private var sidebarSelection: Binding<AppSection?> {
        Binding(
            get: { store.activeSection == .converter ? .settings : store.activeSection },
            set: { if let new = $0 { store.activeSection = new } }
        )
    }

    @ViewBuilder
    private var detail: some View {
        switch store.activeSection {
        case .dashboard: DashboardView()
        case .transactions: TransactionsView()
        case .accounts: AccountsView()
        case .budgets: BudgetsView()
        case .goals: GoalsView()
        case .converter: ConverterView()
        case .settings: SettingsView()
        }
    }
}

/// Working traffic lights for full screen, drawn by us: the system's own are
/// tied to chrome that Tahoe either pins as a glass bar or hides entirely.
/// Red closes, green exits full screen; minimize is disabled in full screen,
/// so its light is shown dimmed — exactly like the native reveal bar does.
private struct FullscreenTrafficLights: View {
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            light(.init(red: 1.00, green: 0.37, blue: 0.34), symbol: "xmark", label: L("Close window")) {
                NSApp.windows.first { $0.styleMask.contains(.fullScreen) }?.performClose(nil)
            }
            light(Color(white: 0.42), symbol: nil, label: L("Minimize, unavailable in full screen"), action: nil)
            light(.init(red: 0.20, green: 0.78, blue: 0.35), symbol: "arrow.down.right.and.arrow.up.left", label: L("Exit full screen")) {
                NSApp.windows.first { $0.styleMask.contains(.fullScreen) }?.toggleFullScreen(nil)
            }
        }
        .onHover { hovering = $0 }
    }

    private func light(_ color: Color, symbol: String?, label: String, action: (() -> Void)? = nil) -> some View {
        Button { action?() } label: {
            ZStack {
                Circle()
                    .fill(color)
                    .overlay(Circle().strokeBorder(.black.opacity(0.2), lineWidth: 0.5))
                    .frame(width: 12, height: 12)
                if hovering, let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 6, weight: .black))
                        .foregroundStyle(.black.opacity(0.55))
                }
            }
            .frame(width: 16, height: 16)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .accessibilityLabel(label)
    }
}
