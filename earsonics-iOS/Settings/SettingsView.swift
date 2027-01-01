// earsonics-iOS/Settings/SettingsView.swift
import SwiftUI
#if os(iOS)
import Intents
#endif
import StoreKit
import EarsonicsCore

/// Settings as cards: each shows a one-line summary and opens to its
/// controls. Settings use the same keys as the Apple TV app, so the shared
/// player and core read them the same way.
struct SettingsView: View {
    @Environment(AppState.self) private var appState
    private let player = AudioPlayerService.shared

    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.defaultValue
    @AppStorage(StreamQuality.defaultsKey) private var quality = StreamQuality.original
    @AppStorage(VolumeNormalisation.modeKey) private var balance = VolumeNormalisation.Mode.track
    @AppStorage(PlaybackPreferences.afterAlbumKey) private var afterAlbum = QueueContinuation.defaultAfterAlbum
    @AppStorage(PlaybackPreferences.afterPlaylistKey) private var afterPlaylist = QueueContinuation.defaultAfterPlaylist
    @AppStorage(PlaybackPreferences.launchBehaviourKey) private var onLaunch = QueueLaunchBehaviour.restorePaused
    @AppStorage(PlaybackPreferences.syncQueueKey) private var syncQueue = true
    @AppStorage("audioCacheEnabled") private var cacheEnabled = true
    @AppStorage(AudioCache.limitKey) private var cacheLimitGB = 2
    /// A quality's raw value, or "same as Wi-Fi". Unset means MP3 320.
    @AppStorage(StreamQuality.cellularKey) private var cellularQuality = StreamQuality.mp3_320.rawValue
    @AppStorage(StreamQuality.downloadKey) private var downloadQuality = StreamQuality.mp3_320
    @AppStorage(DownloadStore.cellularDownloadsKey) private var downloadsOnCellular = false
    @State private var confirmsRemoveDownloads = false

    @State private var musicCacheSize: Int64 = 0
    @State private var artworkCacheSize: Int64 = 0
    @Environment(\.requestReview) private var requestReview
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    @AppStorage(MenuBarPlayer.settingKey) private var showsInMenuBar = false
    #else
    @State private var problemReport: ProblemReport?
    #endif

    var body: some View {
        @Bindable var appState = appState
        @Bindable var player = player
        ScrollView {
            VStack(spacing: 16) {
                serverCard

                SettingsCard(title: "Playback", subtitle: "Quality, transitions and volume",
                             summary: "\(quality.displayName) · Crossfade \(Int(appState.crossfadeDuration))s · \(player.normalizeVolume ? "Even volume" : "Volume as recorded")") {
                    #if os(macOS)
                    Picker("Quality", selection: $quality) {
                        ForEach(StreamQuality.allCases) { Text($0.displayName).tag($0) }
                    }
                    .settingsPicker("Quality")
                    #else
                    Picker("Quality on Wi-Fi", selection: $quality) {
                        ForEach(StreamQuality.allCases) { Text($0.displayName).tag($0) }
                    }
                    .settingsPicker("Quality on Wi-Fi")
                    Picker("Quality on mobile data", selection: $cellularQuality) {
                        Text("Same as Wi-Fi").tag(StreamQuality.sameAsWiFiValue)
                        ForEach(StreamQuality.allCases) { Text($0.displayName).tag($0.rawValue) }
                    }
                    .settingsPicker("Quality on mobile data")
                    note("Mobile data quality is also used in Low Data Mode. Songs already cached or downloaded play from this device instead.")
                    #endif
                    Stepper("Crossfade: \(Int(appState.crossfadeDuration))s", value: $appState.crossfadeDuration, in: 0...12, step: 1)
                    Toggle("Normalise volume", isOn: $player.normalizeVolume)
                    if player.normalizeVolume {
                        Picker("Balance volume", selection: $balance) {
                            ForEach(VolumeNormalisation.Mode.allCases) { Text($0.displayName).tag($0) }
                        }
                        .settingsPicker("Balance volume")
                        .onChange(of: balance) { player.refreshVolume() }
                        note("Uses Replay Gain tags where songs have them. Other songs are measured on this device, the next one while the current one plays, so each starts at its level.")
                    }
                }

                SettingsCard(title: "Queue", subtitle: "What plays next and what’s kept",
                             summary: "Albums: \(afterAlbum.displayName) · Mixes: \(afterPlaylist.displayName)") {
                    Picker("When an album ends", selection: $afterAlbum) {
                        ForEach(QueueContinuation.allCases) { Text($0.displayName).tag($0) }
                    }
                    .settingsPicker("When an album ends")
                    Picker("When a playlist or mix ends", selection: $afterPlaylist) {
                        ForEach(QueueContinuation.allCases) { Text($0.displayName).tag($0) }
                    }
                    .settingsPicker("When a playlist or mix ends")
                    Picker("On launch", selection: $onLaunch) {
                        ForEach(QueueLaunchBehaviour.allCases) { Text($0.displayName).tag($0) }
                    }
                    .settingsPicker("On launch")
                    Toggle("Sync queue with server", isOn: $syncQueue)
                    note(syncQueue ? "Your queue and position are saved on the server, so you can carry on in other Subsonic apps or on your Apple TV."
                                   : "Your queue is only saved on this device.")
                }

                SettingsCard(title: "Appearance", subtitle: "Theme and highlight colour",
                             summary: "\(appearance.displayName) · \(appState.accentChoice.displayName)") {
                    Picker("Theme", selection: $appearance) {
                        ForEach(AppearanceChoice.allCases) { Text($0.displayName).tag($0) }
                    }
                    .settingsPicker("Theme")
                    .pickerStyle(.segmented)
                    HStack(spacing: 12) {
                        ForEach(AccentColorChoice.allCases) { choice in
                            Button {
                                appState.accentChoice = choice
                            } label: {
                                Circle()
                                    .fill(choice.color)
                                    .frame(width: 32, height: 32)
                                    .overlay {
                                        if appState.accentChoice == choice {
                                            Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.black.opacity(0.7))
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(choice.displayName)
                            .accessibilityAddTraits(appState.accentChoice == choice ? .isSelected : [])
                        }
                    }
                }

                SettingsCard(title: "Downloads", subtitle: "Music kept for offline listening",
                             summary: "\(downloadSummary) · \(downloadQuality.displayName)") {
                    Picker("Download quality", selection: $downloadQuality) {
                        ForEach(StreamQuality.allCases) { Text($0.displayName).tag($0) }
                    }
                    .settingsPicker("Download quality")
                    #if os(macOS)
                    note("Changes apply to new downloads.")
                    #else
                    Toggle("Download over mobile data", isOn: $downloadsOnCellular)
                        .onChange(of: downloadsOnCellular) {
                            if let server = appState.serverStore.activeServer { DownloadStore.shared.restartPending(server: server) }
                        }
                    note("Changes apply to new downloads. Without mobile data, downloads wait for Wi-Fi.")
                    #endif
                    if let server = appState.serverStore.activeServer,
                       !DownloadStore.shared.index(for: server.id).entries.isEmpty {
                        Button("Remove All Downloads", role: .destructive) { confirmsRemoveDownloads = true }
                            .confirmationDialog("Remove all downloads?", isPresented: $confirmsRemoveDownloads,
                                                titleVisibility: .visible) {
                                Button("Remove All", role: .destructive) {
                                    DownloadStore.shared.removeAll(serverID: server.id)
                                    Messages.shared.showConfirmation("Removed all downloads")
                                }
                            } message: {
                                Text("Frees \(downloadSummary) on this device. Your library isn’t changed.")
                            }
                    }
                }

                SettingsCard(title: "Storage", subtitle: "Cached music and artwork",
                             summary: "Music \(bytes(musicCacheSize)) · Artwork \(bytes(artworkCacheSize))") {
                    Toggle("Cache played songs", isOn: $cacheEnabled)
                    if cacheEnabled {
                        Stepper("Music cache limit: \(cacheLimitGB) GB", value: $cacheLimitGB, in: 1...20)
                    }
                    Button("Clear Cache", role: .destructive) {
                        Task {
                            await ImageCache.shared.clear()
                            await AudioCache.shared.clear()
                            await refreshSizes()
                        }
                    }
                    note("Cached music and artwork are downloaded again when needed.")
                }

                #if os(iOS)
                SiriSettingsCard()
                #else
                SettingsCard(title: "Mini Player and Menu Bar", subtitle: "Control the music from other apps",
                             summary: showsInMenuBar ? "In the menu bar" : "Not in the menu bar") {
                    Toggle("Show earsonics in the menu bar", isOn: $showsInMenuBar)
                    Button("Open Mini Player") { openWindow(id: "mini") }
                    note("The mini player floats over your other apps in place of the main window. Shift-Command-M switches between them.")
                }
                #endif

                SettingsCard(title: "About", subtitle: "earsonics \(appVersion)", summary: nil) {
                    Button("Report a Problem") { reportProblem() }
                    Button("Rate earsonics") { requestReview() }
                    Link("Write a Review", destination: URL(string: "https://apps.apple.com/app/id6766037499?action=write-review")!)
                    Link("Buy Me a Coffee", destination: URL(string: "https://buymeacoffee.com/cbarrah")!)
                    Link("Privacy Policy", destination: URL(string: "https://github.com/chukwudibarrah/earsonics/blob/main/privacy-policy.md")!)
                    Link("Source Code on GitHub", destination: URL(string: "https://github.com/chukwudibarrah/earsonics")!)
                    Link("How earsonics Is Built", destination: URL(string: "https://github.com/chukwudibarrah/earsonics/blob/main/about.md#how-its-built")!)
                    Text("Planned, tested and released by Chukwudi Barrah. Most of the code is written by Claude, Anthropic’s AI model.")
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding()
        }
        .appBackground()
        .navigationTitle("Settings")
        .toolbarTitleDisplayMode(.inlineLarge)
        .task { await refreshSizes() }
        #if os(iOS)
        .sheet(isPresented: Binding { problemReport != nil } set: { if !$0 { problemReport = nil } }) {
            if let problemReport { NavigationStack { ProblemReportView(report: problemReport) } }
        }
        #endif
    }

    private func reportProblem() {
        #if os(macOS)
        openWindow(id: "report")
        #else
        problemReport = .current(isConnected: appState.isConnected)
        #endif
    }

    private var serverCard: some View {
        NavigationLink(value: Route.servers) {
            HStack(spacing: 14) {
                Circle()
                    .fill(appState.isConnected ? Color.green : Color.orange)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.serverStore.activeServer?.name ?? "No server").font(.headline)
                    Text(appState.isConnected ? "Connected" : (appState.connectionError ?? "Not connected"))
                        .font(.subheadline)
                        .foregroundStyle(Palette.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
                Text("Servers").font(.subheadline).foregroundStyle(Palette.secondaryText)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondaryText)
            }
            .card(cornerRadius: 24, padding: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Palette.secondaryText)
    }


    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
    }

    /// The active server's downloads, e.g. "1.2 GB".
    private var downloadSummary: String {
        guard let server = appState.serverStore.activeServer else { return bytes(0) }
        return bytes(DownloadStore.shared.index(for: server.id).totalBytes)
    }

    private func refreshSizes() async {
        musicCacheSize = await AudioCache.shared.diskUsage()
        artworkCacheSize = await ImageCache.shared.diskUsage()
    }
}

/// A settings card: title, description and a summary line; tapping opens
/// its controls.
struct SettingsCard<Content: View>: View {
    let title: String
    let subtitle: String
    let summary: String?
    @ViewBuilder let content: () -> Content
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button {
                withAnimation(.snappy) { isExpanded.toggle() }
            } label: {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.title3.bold())
                        Text(subtitle).font(.subheadline).foregroundStyle(Palette.secondaryText)
                        if let summary, !isExpanded {
                            Text(summary).font(.footnote.weight(.semibold)).foregroundStyle(Palette.secondaryText)
                                .padding(.top, 4)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .padding(8)
                        .background(Palette.raised, in: Circle())
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isExpanded ? "Hides these settings" : "Shows these settings")

            if isExpanded {
                VStack(alignment: .leading, spacing: 14) { content() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(cornerRadius: 24, padding: 18)
    }
}

/// Saved servers: pick the active one, add, edit or delete.
struct ServerListView: View {
    @Environment(AppState.self) private var appState
    @State private var editing: Server?
    @State private var isAdding = false
    /// A server with downloads, waiting for the user to confirm.
    @State private var deleting: Server?

    var body: some View {
        List {
            Section {
                ForEach(appState.serverStore.servers) { server in
                    let isActive = server.id == appState.serverStore.activeServer?.id
                    HStack(spacing: 12) {
                        Button {
                            appState.serverStore.activeServerID = server.id
                            appState.syncActiveServer()
                        } label: {
                            HStack {
                                Image(systemName: isActive ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(Palette.secondaryText))
                                VStack(alignment: .leading) {
                                    Text(server.name).font(.headline)
                                    Text("\(server.username) · \(isActive ? "In use" : "\(Wording.tap) to use")")
                                        .font(.subheadline).foregroundStyle(Palette.secondaryText)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                        Button("Edit \(server.name)", systemImage: "pencil") { editing = server }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.glass)
                    }
                    .swipeActions {
                        // Not "destructive" when it asks first: that role takes
                        // the row away before the answer.
                        Button("Delete", role: hasDownloads(server) ? nil : .destructive) { askToDelete(server) }
                            .tint(.red)
                        Button("Edit") { editing = server }
                    }
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { editing = server }
                        Button("Delete", systemImage: "trash", role: .destructive) { askToDelete(server) }
                    }
                    .listRowBackground(Palette.card)
                }
            } footer: {
                #if os(macOS)
                Text("Click a server to switch to it. Control-click to delete one.")
                #else
                Text("Tap a server to switch to it. Swipe left or touch and hold to delete one.")
                #endif
            }
            Section {
                Button("Add Server", systemImage: "plus.circle.fill") { isAdding = true }
                    .listRowBackground(Palette.card)
            }
        }
        .scrollContentBackground(.hidden)
        .appBackground()
        .navigationTitle("Servers")
        .sheet(isPresented: $isAdding) { NavigationStack { ServerEditView() } }
        .sheet(item: $editing) { server in NavigationStack { ServerEditView(editing: server) } }
        .alert("Delete “\(deleting?.name ?? "")”?",
               isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } },
               presenting: deleting) { server in
            Button("Delete Server and Downloads", role: .destructive) { delete(server) }
            Button("Cancel", role: .cancel) {}
        } message: { server in
            Text(downloadsWarning(server))
        }
    }

    private func hasDownloads(_ server: Server) -> Bool {
        !DownloadStore.shared.index(for: server.id).entries.isEmpty
    }

    /// Deletes a server, asking first if music would go with it.
    private func askToDelete(_ server: Server) {
        if hasDownloads(server) { deleting = server } else { delete(server) }
    }

    private func delete(_ server: Server) {
        appState.serverStore.delete(server)
        appState.syncActiveServer()
    }

    private func downloadsWarning(_ server: Server) -> String {
        let index = DownloadStore.shared.index(for: server.id)
        let count = index.entries.values.filter(\.isDownloaded).count
        let music = count > 0 ? "This also deletes \(count.counted("downloaded song")) (\(bytes(index.totalBytes))) from this device."
                              : "This also cancels its unfinished downloads."
        return music + " The music on your server isn’t changed."
    }
}

/// Add or edit a server. Same address checks as the Apple TV editor; the
/// password is kept in the Keychain by ServerStore.
struct ServerEditView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    var editing: Server? = nil
    /// First run: there's nothing to cancel back to.
    var isFirstRun = false

    @State private var name = ""
    @State private var url = "https://"
    @State private var username = ""
    @State private var password = ""
    @State private var testResult: String?
    @State private var isTesting = false

    private var urlCheck: Server.URLCheck { Server.check(url: url) }
    private var isValid: Bool { !name.isEmpty && urlCheck != .invalid && !username.isEmpty && !password.isEmpty }

    var body: some View {
        Form {
            if isFirstRun {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Welcome to earsonics").font(.title2.bold())
                        Text("Connect to your Navidrome or other Subsonic server to start listening.")
                            .foregroundStyle(Palette.secondaryText)
                    }
                    .listRowBackground(Color.clear)
                }
            }
            Section("Server") {
                TextField("Name", text: $name)
                TextField("Address", text: $url)
                    .exactTextEntry(isURL: true)
                if urlCheck == .unencryptedPublic {
                    Text("This connection isn’t encrypted. Use https:// if your server supports it.").font(.footnote).foregroundStyle(.orange)
                } else if urlCheck == .blockedHTTPDomain {
                    Text("Unencrypted (http://) connections only work to local addresses such as 192.168.1.20. Use https://.").font(.footnote).foregroundStyle(.red)
                }
            }
            Section("Account") {
                TextField("Username", text: $username)
                    .exactTextEntry()
                SecureField("Password", text: $password)
            }
            Section {
                Button(isTesting ? "Testing…" : "Test connection") { Task { await test() } }
                    .disabled(!isValid || isTesting)
                if let testResult { Text(testResult).font(.footnote).foregroundStyle(Palette.secondaryText) }
                Button("Save") { save() }.disabled(!isValid)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(editing == nil ? "Add a server" : "Edit server")
        .toolbar {
            if !isFirstRun {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .onAppear {
            guard let editing else { return }
            name = editing.name; url = editing.url; username = editing.username; password = editing.password
        }
    }

    private func makeServer() -> Server {
        if var server = editing {
            server.name = name; server.url = url; server.username = username; server.password = password
            return server
        }
        return Server(name: name, url: url, username: username, password: password)
    }

    private func test() async {
        isTesting = true
        defer { isTesting = false }
        do {
            testResult = try await SubsonicClient.shared.ping(server: makeServer()) ? "Connected successfully" : "The server didn’t respond as expected"
        } catch {
            testResult = error.localizedDescription
        }
    }

    private func save() {
        let server = makeServer()
        if editing == nil { appState.serverStore.add(server) } else { appState.serverStore.update(server) }
        appState.serverStore.activeServerID = server.id
        appState.syncActiveServer()
        dismiss()
    }
}

extension View {
    /// A Settings picker: its title on the left, the choice on the right
    /// (a bare menu picker shows only the choice).
    func settingsPicker(_ title: LocalizedStringKey) -> some View {
        LabeledContent(title) { labelsHidden() }
    }
}

#if os(iOS)
/// Siri: asks for permission once, then shows what to say.
private struct SiriSettingsCard: View {
    @State private var status = INPreferences.siriAuthorizationStatus()

    var body: some View {
        SettingsCard(title: "Siri", subtitle: "Ask Siri to play your music",
                     summary: status == .authorized ? "On" : "Off") {
            switch status {
            case .authorized:
                VStack(alignment: .leading, spacing: 6) {
                    Text("Try saying:").font(.subheadline.weight(.semibold))
                    ForEach(["“Play my favourites in earsonics”", "“Play Road Trip in earsonics”",
                             "“Play Blue Lines by Massive Attack in earsonics”", "“Shuffle my music in earsonics”"],
                            id: \.self) { Text($0).font(.subheadline).foregroundStyle(Palette.secondaryText) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .notDetermined:
                Button("Allow Siri", systemImage: "waveform") {
                    INPreferences.requestSiriAuthorization { newStatus in
                        Task { @MainActor in status = newStatus }
                    }
                }
                Text("Siri plays albums, artists, songs, playlists, genres, your favourites and your downloads.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
            default:
                Text("Siri is off for earsonics. Turn it on in the Settings app › Apps › earsonics › Siri.")
                    .font(.footnote).foregroundStyle(Palette.secondaryText)
            }
        }
    }
}
#endif
