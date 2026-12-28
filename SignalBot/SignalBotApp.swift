import SwiftUI

/// Runs in the menu bar from login on. The window is only for settings; closing it changes nothing.
@main
struct SignalBotApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            BarMenu().environment(delegate.model)
        } label: {
            BarIcon(opensWindow: !delegate.launchedAtLogin && AppFiles.opensWindow).environment(delegate.model)
        }

        Window("Signal Bot", id: "main") {
            MainView()
                .environment(delegate.model)
                .onAppear { NSApp.setActivationPolicy(.regular); NSApp.activate() }
                .onDisappear { NSApp.setActivationPolicy(.accessory) }
        }
        .defaultSize(width: 860, height: 640)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private(set) var launchedAtLogin = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        signal(SIGPIPE, SIG_IGN)        // writing to a stopped signal-cli must not end the app
        let event = NSAppleEventManager.shared().currentAppleEvent
        launchedAtLogin = event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await model.start() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wokeUp), name: NSWorkspace.didWakeNotification, object: nil)
    }

    @objc private func wokeUp() { Task { await model.wokeUp() } }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { model.shutDown() }
}

private struct BarIcon: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    let opensWindow: Bool

    var body: some View {
        Image(systemName: icon)
            .accessibilityLabel("Signal Bot")
            .task { if opensWindow { openWindow(id: "main") } }
    }
    private var icon: String {
        if model.searching != nil || model.answering { return "ellipsis.bubble.fill" }
        return switch model.state {
        case .on: "bubble.left.and.bubble.right.fill"
        case .off, .connecting: "bubble.left.and.bubble.right"
        case .failed: "exclamationmark.bubble"
        }
    }
}

private struct BarMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text(model.statusText)
        if let id = model.searching, let channel = model.channel(id) { Text("Searching for \(channel.name)…") }
        if model.answering { Text("Answering in a group…") }
        if let next = model.nextRun { Text("Next: \(next.name), \(next.date.formatted(.relative(presentation: .named)))") }
        Divider()
        Button("Open Signal Bot…") { openWindow(id: "main"); NSApp.activate() }
        if model.state == .off || model.isFailed {
            Button("Connect") { Task { await model.connect() } }.disabled(!model.canConnect)
        } else {
            Button("Disconnect") { model.disconnect() }
        }
        Divider()
        Button("Quit Signal Bot") { NSApp.terminate(nil) }
    }
}

extension AppModel {
    var isFailed: Bool { if case .failed = state { true } else { false } }

    var statusText: String {
        switch state {
        case .off: "Not connected"
        case .connecting: "Connecting…"
        case .on: "Connected"
        case .failed: "Connection lost, retrying"
        }
    }

    var nextRun: (name: String, date: Date)? {
        guard state == .on else { return nil }
        return settings.channels.filter { $0.active && $0.isReady }
            .compactMap { channel in channel.schedule.next(after: Date()).map { (channel.name, $0) } }
            .min { $0.1 < $1.1 }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case overview = "Overview", account = "Signal Account", access = "Who Can Use It", assistant = "Private Assistant", records = "Notes and Tracker", startup = "My Startup", briefing = "Daily Briefing", channels = "Topic Groups", answers = "Answers in Groups"
    case ai = "AI", voice = "Voice", advanced = "signal-cli Options", general = "General"
    var id: Self { self }
    var icon: String {
        switch self {
        case .overview: "checklist"
        case .account: "qrcode"
        case .access: "person.badge.shield.checkmark"
        case .assistant: "person.bubble"
        case .startup: "building.2"
        case .briefing: "sun.horizon"
        case .channels: "dot.radiowaves.left.and.right"
        case .answers: "at"
        case .ai: "sparkles"
        case .voice: "waveform"
        case .records: "tray.full"
        case .advanced: "slider.horizontal.3"
        case .general: "gearshape"
        }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var page: Page? = .overview

    var body: some View {
        NavigationSplitView {
            List(Page.allCases, selection: $page) { Label($0.rawValue, systemImage: $0.icon) }
                .navigationSplitViewColumnWidth(210)
                .safeAreaInset(edge: .bottom) { StatusLabel().padding(12).frame(maxWidth: .infinity, alignment: .leading) }
        } detail: {
            Group {
                switch page ?? .overview {
                case .overview: OverviewPage(page: $page)
                case .account: AccountPage()
                case .access: AccessPage()
                case .assistant: AssistantPage()
                case .startup: StartupPage()
                case .briefing: BriefingPage()
                case .channels: ChannelsPage()
                case .answers: AnswersPage()
                case .ai: AIPage()
                case .voice: VoicePage()
                case .records: RecordsPage()
                case .advanced: AdvancedPage()
                case .general: GeneralPage()
                }
            }
            .formStyle(.grouped)
            .navigationTitle((page ?? .overview).rawValue)
            .safeAreaInset(edge: .top) {
                VStack(spacing: 0) {
                    if let error = model.saveError { Banner(text: error, color: .red) }
                    if model.needsReconnect {
                        Banner(text: "Reconnect to use your new settings.", color: .orange) {
                            Button("Reconnect") { Task { await model.reconnect() } }
                        }
                    }
                }
            }
        }
    }
}

struct StatusLabel: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(model.statusText).font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
    private var color: Color {
        switch model.state {
        case .off: .gray
        case .connecting: .orange
        case .on: .green
        case .failed: .red
        }
    }
}

struct Banner<Action: View>: View {
    let text: String
    let color: Color
    @ViewBuilder var action: Action
    var body: some View {
        HStack { Text(text); Spacer(); action }
            .padding(.horizontal, 20).padding(.vertical, 10)
            .background(color.opacity(0.18)).background(.background)
    }
}
extension Banner where Action == EmptyView {
    init(text: String, color: Color) { self.init(text: text, color: color) { EmptyView() } }
}

/// Small text under a setting that says what it does.
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct ErrorText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
}
