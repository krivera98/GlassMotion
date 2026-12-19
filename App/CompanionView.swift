import AppIntents
import AuthenticationServices
import CoreLocation
import EventKit
import MediaPlayer
import SwiftUI
import WidgetKit

/// The Companion tab: talk to it (add events, reminders and to-dos), see what it knows,
/// and set it up.
struct CompanionView: View {
    /// Set by a link from the widget's + button: focus the text field.
    @Binding var askRequest: Bool

    @State private var state = CompanionStore.load()
    @State private var locationAccess = CompanionVisits.shared.authorization
    /// Dayboard: open on the TV (true), not open (false), or the helper can't be reached (nil).
    @State private var tvStatus: Bool?
    @State private var helperText = CompanionStore.load().dayboardURL ?? ""
    @State private var agenda = CompanionAgenda.cached()
    @State private var weather = CompanionWeather.cached()
    @State private var text = ""
    @State private var draft: CompanionCommand?
    @State private var reply: String?
    @State private var eventAccess = CompanionAgenda.canReadEvents
    @State private var reminderAccess = CompanionAgenda.canReadReminders
    @FocusState private var typing: Bool
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var spotifyID = CompanionStore.load().spotifyClientID ?? ""
    @State private var spotifyConnected = CompanionMusic.isConnected
    @State private var spotifyMessage: String?
    @State private var showSpotifySteps = false
    @State private var appleMusic = CompanionMusic.canSeeAppleMusic

    private var stay: CompanionSchedule.Stay {
        CompanionSchedule.stay(at: .now, rooms: state.rooms.isEmpty ? [.livingRoom] : state.rooms, state: state)
    }

    private var moment: CompanionBrain.Moment {
        CompanionBrain.moment(at: .now, state: state, agenda: agenda, weather: weather, stay: stay)
    }

    var body: some View {
        NavigationStack {
            List {
                Section { header }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                askSection
                agendaSection
                homeSection
                souvenirSection
                tvSection
                musicSection
                setupSection
            }
            .navigationTitle(state.name)
            .sheet(isPresented: $showSpotifySteps) { SpotifySteps() }
            .task { await refresh() }
            .refreshable { await refresh() }
            .onChange(of: askRequest, initial: true) { _, asked in
                if asked { typing = true; askRequest = false }
            }
        }
    }

    // MARK: The companion

    private var header: some View {
        ZStack(alignment: .topLeading) {
            CompanionRoomView(room: stay.room, night: CompanionSchedule.isNight(.now), decor: state.decor(in: stay.room))
            CompanionLive(animation: reply == nil ? moment.animation : .typing)
                .frame(width: 180, height: 180)
                .offset(x: 6, y: 60)
                .onTapGesture { act(.pet) }
            CompanionBubble(text: reply ?? moment.text, urgent: reply == nil && moment.urgent, fontSize: 15)
                .frame(maxWidth: 190, alignment: .leading)
                .offset(x: 160, y: 22)
                .onTapGesture { act(.next) }
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 10) {
                Button { act(.feed) } label: { Label("Feed", systemImage: "fork.knife") }
                Button { act(.pet) } label: { Label("Pet", systemImage: "hand.wave") }
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.42, green: 0.72, blue: 0.66))
            .font(.footnote.weight(.semibold))
            .padding(12)
        }
        .padding(.vertical, 4)
    }

    private func act(_ action: CompanionAction) {
        action.perform(room: nil)
        state = CompanionStore.load()
        reply = nil
    }

    // MARK: Its rooms

    /// Its personality, and what it has put up in each room (swipe to take something down).
    private var homeSection: some View {
        Section {
            Text(state.personality.words.joined(separator: " · "))
                .font(.subheadline)
            ForEach(CompanionRoom.allCases.filter { !state.decor(in: $0).isEmpty }) { room in
                VStack(alignment: .leading, spacing: 6) {
                    Text(room.title).font(.subheadline.weight(.semibold))
                    CompanionRoomView(room: room, decor: state.decor(in: room))
                        .frame(height: 120)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(state.decor(in: room)) { thing in
                                Button {
                                    takeDown(thing, from: room)
                                } label: {
                                    Label(thing.item.title, systemImage: "xmark.circle.fill")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("\(state.name)'s Home")
        } footer: {
            Text("\(state.name) wanders between your companion widgets, and decorates the rooms when the mood strikes. Tap something to take it down; it may put up something else later.")
        }
    }

    private func takeDown(_ thing: CompanionDecor, from room: CompanionRoom) {
        CompanionStore.update { state in
            var all = state.decor ?? [:]
            all[room.rawValue]?.removeAll { $0.slot == thing.slot }
            state.decor = all
        }
        state = CompanionStore.load()
    }

    // MARK: The TV

    /// Dayboard on the Roku TV, through its wake helper.
    private var tvSection: some View {
        Section {
            TextField("Wake helper, e.g. 192.168.50.10:8787", text: $helperText)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit {
                    let text = helperText.trimmingCharacters(in: .whitespaces)
                    CompanionStore.update { $0.dayboardURL = text.isEmpty ? nil : text }
                    state = CompanionStore.load()
                    Task { await syncTV() }
                }
            if CompanionTV.helper(state) != nil {
                switch tvStatus {
                case .some(true):
                    Label("Dayboard is open on the TV: \(state.name) can visit", systemImage: "tv")
                        .foregroundStyle(.green)
                case .some(false):
                    Label("Connected. \(state.name) visits while Dayboard is open on the TV.", systemImage: "tv")
                case .none:
                    Label("Can't reach the helper. Is the phone on your home Wi-Fi (or Tailscale)?", systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                }
            }
        } header: {
            Text("TV (Dayboard)")
        } footer: {
            Text("The address of Dayboard's wake helper on your home server (port 8787). While Dayboard is open on the TV, the TV is one of \(state.name)'s rooms: it walks onto the Home page now and then, and Dayboard shows where it is otherwise. The phone tells the TV what \(state.name) is up to whenever a companion widget updates or you open this tab.")
        }
    }

    // MARK: Souvenirs

    /// Things it brings back from places you go.
    private var souvenirSection: some View {
        Section {
            Toggle("Bring back souvenirs", isOn: Binding(
                get: { state.souvenirsOn == true },
                set: { on in on ? CompanionVisits.shared.enable() : CompanionVisits.shared.disable() }))
            if state.souvenirsOn == true && locationAccess != .authorizedAlways {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Needs location set to Always")
                        .font(.subheadline.weight(.semibold))
                    Text("iOS only tells the app about places you've been when it has Always access. Settings > GlassMotion > Location > Always.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
            ForEach((state.souvenirs ?? []).reversed()) { souvenir in
                HStack(spacing: 12) {
                    PixelArtView(art: souvenir.item.art, pixel: 2)
                        .frame(width: 34, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(souvenir.title).font(.subheadline.weight(.semibold))
                        Text("From \(souvenir.from) · \(souvenir.date.formatted(.dateTime.month().day()))"
                             + (souvenir.placed ? "" : " · on its way"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .swipeActions {
                    Button(role: .destructive) {
                        CompanionStore.update { CompanionSouvenirs.remove(souvenir.id, from: &$0) }
                        state = CompanionStore.load()
                    } label: { Label("Remove", systemImage: "trash") }
                }
            }
        } header: {
            Text("Souvenirs")
        } footer: {
            Text("When you've spent a while somewhere, like a café, a park, the beach or a museum, \(state.name) brings back something from it and puts it up in a room. A new city gets a postcard. On other days it still decorates on its own. Where you went never leaves your phone: only the kind of place, and the city for postcards, are kept. Swipe a souvenir to remove it.")
        }
        .onAppear {
            CompanionVisits.shared.onChange = {
                state = CompanionStore.load()
                locationAccess = CompanionVisits.shared.authorization
            }
        }
    }

    // MARK: Asking

    private var askSection: some View {
        Section {
            HStack {
                TextField("Remind me to call mom tomorrow at 5", text: $text, axis: .vertical)
                    .focused($typing)
                    .submitLabel(.send)
                    .onSubmit(understand)
                Button(action: understand) {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let draft {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Add as", selection: Binding(get: { draft.kind }, set: { self.draft?.kind = $0 })) {
                        ForEach(CompanionCommand.Kind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("Title", text: Binding(get: { draft.title }, set: { self.draft?.title = $0 }))
                        .font(.headline)
                    if draft.kind != .todo {
                        DatePicker(draft.kind == .event ? "Starts" : "Due",
                                   selection: Binding(get: { draft.date ?? .now.addingTimeInterval(3600) },
                                                      set: { self.draft?.date = $0; self.draft?.hasTime = true }),
                                   displayedComponents: [.date, .hourAndMinute])
                    }
                    HStack {
                        Button("Cancel", role: .cancel) { self.draft = nil }
                        Spacer()
                        Button("Add") { save() }.buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Ask \(state.name)")
        } footer: {
            Text("Say it like you would to a friend: \"dentist Friday at 3pm\", \"remind me to water the plants tonight\", \"add milk to my list\". You can also ask from Siri or Shortcuts: \"Ask GlassMotion's companion\".")
        }
    }

    private func understand() {
        guard let command = CompanionCommand.parse(text) else { return }
        draft = command
        typing = false
    }

    private func save() {
        guard var command = draft else { return }
        if command.kind == .event && command.date == nil { command.date = .now.addingTimeInterval(3600); command.hasTime = true }
        do {
            try command.save()
            reply = ["Got it! \(command.title) is on the list.", "Done! I'll remind you.", "Added! ✿"].randomElement()
            text = ""
            draft = nil
            CompanionStore.update { state in
                state.reaction = .typing
                state.reactionText = "Added \(command.title)!"
                state.reactionUntil = Date().addingTimeInterval(CompanionStore.reactionLength)
                state.lastInteraction = Date()
            }
            Task { await refresh() }
        } catch {
            reply = error.localizedDescription
        }
    }

    // MARK: What it knows

    @ViewBuilder
    private var agendaSection: some View {
        Section("Coming Up") {
            if !eventAccess && !reminderAccess {
                Text("Allow Calendar and Reminders below so \(state.name) can keep you on track.")
                    .foregroundStyle(.secondary)
            } else if agenda.events.isEmpty && agenda.reminders.isEmpty {
                Text("Nothing coming up. ✿").foregroundStyle(.secondary)
            }
            ForEach(agenda.events) { item in
                Label {
                    VStack(alignment: .leading) {
                        Text(item.title)
                        Text(CompanionBrain.when(item, from: .now)).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: "calendar") }
            }
            ForEach(agenda.reminders) { item in
                Button {
                    CompanionAgenda.complete(item.id)
                    Task { await refresh() }
                } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text(item.title).foregroundStyle(.primary)
                            if let date = item.date {
                                Text(date.formatted(.dateTime.weekday().hour().minute())).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: { Image(systemName: "circle") }
                }
            }
            if let weather {
                Label("\(weather.summary) · high \(Int(weather.high.rounded()))°, low \(Int(weather.low.rounded()))°",
                      systemImage: "cloud.sun")
            } else {
                Label("Open the Sky tab once so \(state.name) knows where you are for the weather.",
                      systemImage: "location").foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Setup

    private var setupSection: some View {
        Section {
            TextField("Name", text: $state.name)
                .onSubmit { CompanionStore.update { $0.name = state.name } }
            if !eventAccess {
                Button("Allow Calendar") { Task { await requestAccess(.event) } }
            }
            if !reminderAccess {
                Button("Allow Reminders") { Task { await requestAccess(.reminder) } }
            }
            LabeledContent("Rooms on your Home Screen",
                           value: state.rooms.isEmpty ? "None yet" : state.rooms.map(\.title).joined(separator: ", "))
        } header: {
            Text("Setup")
        } footer: {
            Text("Add the GlassMotion widget, choose Show › Companion, and pick a Room. With two or more companion widgets in different rooms, \(state.name) wanders between them (more when bored); tap \"Call here\" on an empty room to bring them over. Tap \(state.name) to pet, the bubble for the next thing, the fork to feed.")
        }
    }

    // MARK: Music

    private var musicSection: some View {
        Section {
            if let track = state.listening, track.until > .now {
                Label(track.line, systemImage: "headphones")
            }
            if appleMusic {
                Label("Listening along with Apple Music", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button {
                    Task {
                        appleMusic = await MPMediaLibrary.requestAuthorization() == .authorized
                        state = await CompanionMusic.refresh()
                        WidgetCenter.shared.reloadAllTimelines()
                    }
                } label: {
                    Label("Allow Apple Music", systemImage: "music.note")
                }
            }
            DisclosureGroup("Spotify instead") {
            Button {
                showSpotifySteps = true
            } label: {
                Label("Setting up Spotify", systemImage: "questionmark.circle")
            }
            TextField("Spotify Client ID", text: $spotifyID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
            Button(spotifyConnected ? "Reconnect Spotify" : "Connect Spotify") {
                Task { await connectSpotify() }
            }
            .disabled(spotifyID.trimmingCharacters(in: .whitespaces).isEmpty)
            if spotifyConnected {
                Button("Disconnect Spotify", role: .destructive) {
                    CompanionMusic.disconnect()
                    spotifyConnected = false
                    CompanionStore.update { $0.listening = nil }
                    state = CompanionStore.load()
                }
            }
            if let spotifyMessage {
                Text(spotifyMessage).font(.footnote).foregroundStyle(.secondary)
            }
            }
        } header: {
            Text("Music")
        } footer: {
            Text("When you're listening to music, \(state.name) puts headphones on and listens along. The widget looks every half hour (iOS limits how often it can); for it to notice right away, add a Shortcuts automation: When Music is opened → Companion Listens Along.")
        }
    }

    private func connectSpotify() async {
        let clientID = spotifyID.trimmingCharacters(in: .whitespacesAndNewlines)
        let pair = CompanionMusic.makeVerifier()
        guard let url = CompanionMusic.authorizeURL(clientID: clientID, challenge: pair.challenge) else { return }
        do {
            let callback = try await webAuthenticationSession.authenticate(using: url, callbackURLScheme: "glassmotion",
                                                                           preferredBrowserSession: .ephemeral)
            try await CompanionMusic.finishSignIn(callback: callback, verifier: pair.verifier, clientID: clientID)
            CompanionStore.update { $0.spotifyClientID = clientID }
            spotifyConnected = true
            state = await CompanionMusic.refresh()
            spotifyMessage = state.isListening(at: .now) ? "Connected! \(state.name) hears it." : "Connected! Play something and \(state.name) will listen along."
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            spotifyMessage = error.localizedDescription
        }
    }

    private func requestAccess(_ type: EKEntityType) async {
        let store = EKEventStore()
        if type == .event {
            eventAccess = (try? await store.requestFullAccessToEvents()) ?? false
        } else {
            reminderAccess = (try? await store.requestFullAccessToReminders()) ?? false
        }
        await refresh()
    }

    private func refresh() async {
        state = CompanionStore.load()
        eventAccess = CompanionAgenda.canReadEvents
        reminderAccess = CompanionAgenda.canReadReminders
        agenda = await CompanionAgenda.load()
        weather = await CompanionWeather.current()
        state = await CompanionMusic.refresh()
        await syncTV()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Asks the helper whether Dayboard is open, and sends it the plan.
    private func syncTV() async {
        guard CompanionTV.helper(state) != nil else { tvStatus = nil; return }
        let open = await CompanionTV.dayboardOpen(state)
        tvStatus = open
        state = await CompanionTV.check()
        var rooms = state.rooms.filter { $0 != .tv }
        if state.tvIsOpen(at: .now) { rooms.append(.tv) }
        await CompanionTV.send(state: state, rooms: rooms.isEmpty ? [.livingRoom] : rooms,
                               agenda: agenda, weather: weather)
    }
}

/// Making the Spotify app (free) that lets the companion see what's playing.
private struct SpotifySteps: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                step(1, "Open the Spotify developer dashboard",
                     "In Safari go to developer.spotify.com/dashboard and log in with your Spotify account.")
                step(2, "Create an app",
                     "Tap Create app. Name: GlassMotion. Description: anything. Redirect URI: glassmotion://spotify (tap Add). Under \"Which API/SDKs\", tick Web API. Agree and Save.")
                step(3, "Copy the Client ID",
                     "Open the app's Settings. Copy the Client ID (not the secret; it isn't needed) and paste it here.")
                step(4, "Connect",
                     "Tap Connect Spotify and allow it. From then on, the companion checks what's playing whenever the widget updates, and listens along.")
            }
            .navigationTitle("Spotify")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(number). \(title)").font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Siri and Shortcuts

/// "Ask GlassMotion's companion…": adds an event, reminder or to-do from a sentence.
struct AskCompanionIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask Companion"
    static let description = IntentDescription("Add an event, reminder or to-do by saying it, like \"dentist Friday at 3pm\".")

    @Parameter(title: "What to add", requestValueDialog: "What should I add?")
    var request: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let command = CompanionCommand.parse(request) else {
            return .result(dialog: "Sorry, I didn't catch that.")
        }
        var final = command
        if final.kind == .event && final.date == nil { final.kind = .todo }
        try final.save()
        CompanionStore.update { state in
            state.reaction = .typing
            state.reactionText = "Added \(final.title)!"
            state.reactionUntil = Date().addingTimeInterval(CompanionStore.reactionLength)
            state.lastInteraction = Date()
        }
        return .result(dialog: "Done: \(final.summary)")
    }
}

struct GlassMotionShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskCompanionIntent(),
                    phrases: ["Ask \(.applicationName) companion", "Tell \(.applicationName) companion",
                              "Add to \(.applicationName)"],
                    shortTitle: "Ask Companion",
                    systemImageName: "pawprint.fill")
    }
}
