import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

/// The Pass tab: a movie ticket from your last logged film, a library card that keeps your
/// reading record, and a boarding pass for your next flight. Each can also go on the Home
/// Screen with the Pass widget.
struct PassView: View {
    @State private var passes = PassStore.load()
    @State private var poster = PassStore.poster()
    @State private var sheet: Sheet?
    @State private var refreshing = false
    @AppStorage("passPreviewSize") private var previewSize: PassSize = .medium

    enum Editing: String, Identifiable {
        case movie, library, flight
        var id: String { rawValue }
    }

    enum Sheet: Identifiable {
        case setup(Editing), edit(Editing), style(Editing), logPage
        var id: String {
            switch self {
            case .setup(let kind): "setup-\(kind.rawValue)"
            case .edit(let kind): "edit-\(kind.rawValue)"
            case .style(let kind): "style-\(kind.rawValue)"
            case .logPage: "log"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    Picker("Size", selection: $previewSize) {
                        ForEach(PassSize.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    passSection("Movie Ticket", kind: .movie)
                    passSection("Library Card", kind: .library)
                    passSection("Boarding Pass", kind: .flight)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("On the Home Screen").font(.headline)
                        Text("Touch and hold the Home Screen, tap Edit > Add Widget, find GlassMotion and add it in any size. Then touch and hold it, choose Edit Widget, set Show to Pass and pick which one. Colors and Font there restyle it just for that widget.")
                            .foregroundStyle(.secondary)
                    }
                    .font(.footnote)
                }
                .padding()
            }
            .navigationTitle("Pass")
            .refreshable { await refreshFeeds() }
            .task { await refreshFeeds() }
            .onReceive(NotificationCenter.default.publisher(for: .passesChanged)) { _ in passes = PassStore.load() }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .setup(let kind): setup(kind)
                case .edit(let kind): NavigationStack { editor(kind) }
                case .style(let kind): NavigationStack { styleEditor(kind) }
                case .logPage:
                    PageLogSheet(card: passes.library) { card in
                        passes.library = card
                        save()
                        Task { await FableAccountAPI.sendProgress(card) }
                    }
                }
            }
        }
    }

    private func isEmpty(_ kind: Editing) -> Bool {
        switch kind {
        case .movie: passes.movie.isEmpty
        case .library: passes.library.isEmpty
        case .flight: passes.flight.isEmpty
        }
    }

    private func passSection(_ title: String, kind: Editing) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.bold())
                    Text(source(for: kind)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !isEmpty(kind) {
                    Menu {
                        Button { sheet = .edit(kind) } label: { Label("Edit Details", systemImage: "pencil") }
                        Button { sheet = .setup(kind) } label: { Label(kind == .flight ? "New Boarding Pass" : "Change Where It Comes From", systemImage: "arrow.triangle.2.circlepath") }
                        Button { sheet = .style(kind) } label: { Label("Colors and Fonts", systemImage: "paintpalette") }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 30, height: 22)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Options")
                }
            }
            ScaledPass(size: previewSize.size) { card(kind, style: style(for: kind)) }
                .aspectRatio(previewSize.size.width / previewSize.size.height, contentMode: .fit)
                .frame(maxWidth: previewSize == .small ? 220 : .infinity)
                .frame(maxWidth: .infinity)
                .opacity(isEmpty(kind) ? 0.55 : 1)
                .onTapGesture { sheet = isEmpty(kind) ? .setup(kind) : .edit(kind) }
            actions(kind)
        }
    }

    /// The one or two things to do next, as plain buttons under the pass.
    @ViewBuilder
    private func actions(_ kind: Editing) -> some View {
        if isEmpty(kind) {
            Button { sheet = .setup(kind) } label: {
                Label(setupTitle(kind), systemImage: "plus.circle.fill").bold().frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        } else if kind == .library {
            HStack {
                if !passes.library.title.isEmpty {
                    Button { sheet = .logPage } label: {
                        Label("Log Page", systemImage: "bookmark.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        var card = passes.library
                        card.startBook(title: "", author: "", pages: 0)
                        passes.library = card
                        save()
                        sheet = .edit(.library)
                    } label: {
                        Label("Finished It", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button { sheet = .edit(.library) } label: {
                        Label("Add the Book You're Reading", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.large)
        } else if kind == .flight {
            Button { sheet = .setup(.flight) } label: {
                Label("Import a New Boarding Pass", systemImage: "airplane.departure").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }

    private func setupTitle(_ kind: Editing) -> String {
        switch kind {
        case .movie: "Set Up Your Movie Ticket"
        case .library: "Set Up Your Reading Record"
        case .flight: "Add Your Boarding Pass"
        }
    }

    @ViewBuilder
    private func setup(_ kind: Editing) -> some View {
        switch kind {
        case .movie:
            MovieSetup { ticket, image in
                passes.movie = ticket
                poster = image
                PassStore.savePoster(image)
                save()
            } onManual: { openLater(.edit(.movie)) }
        case .library:
            LibrarySetup(card: passes.library) { passes.library = $0; save() } onManual: { openLater(.edit(.library)) }
        case .flight:
            FlightSetup(pass: passes.flight, style: passes.flightStyle) { passes.flight = $0; save() } onManual: { openLater(.edit(.flight)) }
        }
    }

    /// Opens another sheet once the current one has gone.
    private func openLater(_ next: Sheet) {
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            sheet = next
        }
    }

    @ViewBuilder
    private func editor(_ kind: Editing) -> some View {
        switch kind {
        case .movie: MovieEditor(ticket: passes.movie, poster: poster) { ticket, image in
            passes.movie = ticket
            poster = image
            PassStore.savePoster(image)
            save()
        }
        case .library: LibraryEditor(card: passes.library) { card in
            let pageChanged = card.pagesRead != passes.library.pagesRead
            passes.library = card
            save()
            if pageChanged { Task { await FableAccountAPI.sendProgress(card) } }
        }
        case .flight: FlightEditor(pass: passes.flight) { passes.flight = $0; save() }
        }
    }

    private func styleEditor(_ kind: Editing) -> some View {
        PassStyleEditor(style: style(for: kind), original: defaultStyle(for: kind), size: previewSize.size,
                        preview: { AnyView(card(kind, style: $0)) }) { newStyle in
            switch kind {
            case .movie: passes.movieStyle = newStyle
            case .library: passes.libraryStyle = newStyle
            case .flight: passes.flightStyle = newStyle
            }
            save()
        }
    }

    @ViewBuilder
    private func card(_ kind: Editing, style: PassStyle) -> some View {
        switch kind {
        case .movie: MovieTicketCard(ticket: passes.movie, poster: poster, style: style, size: previewSize)
        case .library: LibraryCardView(card: passes.library, style: style, size: previewSize)
        case .flight:
            TimelineView(.periodic(from: .now, by: 30)) { context in
                BoardingPassCard(pass: passes.flight, style: style, now: context.date, size: previewSize)
            }
        }
    }

    private func style(for kind: Editing) -> PassStyle {
        switch kind {
        case .movie: passes.movieStyle
        case .library: passes.libraryStyle
        case .flight: passes.flightStyle
        }
    }

    private func defaultStyle(for kind: Editing) -> PassStyle {
        switch kind {
        case .movie: .movie
        case .library: .library
        case .flight: .flight
        }
    }

    private func source(for kind: Editing) -> String {
        switch kind {
        case .movie:
            if passes.movie.isEmpty { return "The last film you watched, as a ticket stub" }
            if let account = passes.movie.jellyfin { return "From Jellyfin · \(account.serverName.isEmpty ? "your server" : account.serverName)" }
            return passes.movie.letterboxdUser.isEmpty ? "Typed in" : "From Letterboxd · updates when you log a film"
        case .library:
            let card = passes.library
            if card.isEmpty { return "What you're reading and when you'll finish" }
            let from = card.isConnected ? "From \(card.source.title)\(card.fableAccount != nil ? " · signed in" : "")" : "Typed in"
            return card.title.isEmpty ? from : "\(from) · \(card.progressText())"
        case .flight:
            if passes.flight.isEmpty { return "From your real boarding pass" }
            return ["Flight \(passes.flight.flight)", passes.flight.travelClass,
                    passes.flight.departure.formatted(date: .abbreviated, time: .shortened)]
                .filter { !$0.isEmpty && $0 != "Flight " }.joined(separator: " · ")
        }
    }

    private func save() {
        PassStore.save(passes)
        WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget")
    }

    /// Picks up a newly logged film or book when the tab opens or is pulled down.
    private func refreshFeeds() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        var changed = false
        if let account = passes.movie.jellyfin {
            if let found = try? await Jellyfin.lastFilm(account), found.0.title != passes.movie.title {
                passes.movie = found.0
                if let image = found.1 { poster = image; PassStore.savePoster(image) }
                changed = true
            }
        } else if !passes.movie.letterboxdUser.isEmpty,
           let found = try? await PassFeeds.letterboxd(passes.movie.letterboxdUser),
           found.0.link != passes.movie.link || found.0.rating != passes.movie.rating {
            passes.movie = found.0
            poster = found.1
            PassStore.savePoster(found.1)
            changed = true
        }
        if passes.library.isConnected,
           let card = try? await PassFeeds.library(passes.library), card != passes.library {
            passes.library = card
            changed = true
        }
        if changed { save() }
    }
}

// MARK: - Editors

private struct EditorButtons: ViewModifier {
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(); dismiss() } }
        }
    }
}

struct MovieEditor: View {
    @State var ticket: MovieTicket
    @State var poster: UIImage?
    let onSave: (MovieTicket, UIImage?) -> Void

    @State private var username = ""
    @State private var posterItem: PhotosPickerItem?
    @State private var loading = false
    @State private var message: String?

    var body: some View {
        Form {
            if let account = ticket.jellyfin {
                Section {
                    LabeledContent("Server", value: account.serverName.isEmpty ? account.server : account.serverName)
                    LabeledContent("Account", value: account.userName)
                    Button("Disconnect Jellyfin", role: .destructive) {
                        ticket.jellyfin = nil
                        Keychain.set(nil, for: Jellyfin.tokenKey)
                    }
                } header: {
                    Text("From Jellyfin")
                } footer: {
                    Text("The ticket shows the last film you finished, and updates when you open the Pass tab.")
                }
            } else {
            Section {
                PasteLinkField(placeholder: "Letterboxd username or profile link", text: $username)
                Button {
                    Task { await load() }
                } label: {
                    HStack {
                        Text("Get My Last Film")
                        if loading { Spacer(); ProgressView() }
                    }
                }
                .disabled(username.isEmpty || loading)
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("From Letterboxd")
            } footer: {
                Text("Uses your profile's public diary feed. The ticket updates when you open this tab after logging a new film.")
            }
            }

            Section("Film") {
                TextField("Title", text: $ticket.title)
                TextField("Year", text: $ticket.year).keyboardType(.numberPad)
                TextField("Director", text: $ticket.director)
                DatePicker("Watched", selection: $ticket.watched, displayedComponents: .date)
                Stepper(value: Binding(get: { ticket.rating ?? 0 }, set: { ticket.rating = $0 == 0 ? nil : $0 }),
                        in: 0...5, step: 0.5) {
                    HStack {
                        Text("Rating")
                        Spacer()
                        Text(ticket.rating == nil ? "None" : ticket.stars).foregroundStyle(.orange)
                    }
                }
                TextField("Link for the QR code", text: $ticket.link)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                PhotosPicker(selection: $posterItem, matching: .images) {
                    Label(poster == nil ? "Choose a Poster" : "Change the Poster", systemImage: "photo")
                }
            }
        }
        .navigationTitle("Movie Ticket")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(EditorButtons {
            if ticket.ticketNumber.isEmpty { ticket.ticketNumber = String(format: "%07d", Int.random(in: 1...9_999_999)) }
            onSave(ticket, poster)
        })
        .onAppear { username = ticket.letterboxdUser }
        .onChange(of: posterItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    poster = image
                }
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            let (found, image) = try await PassFeeds.letterboxd(username)
            ticket = found
            if let image { poster = image }
            message = "Found \(found.title)."
        } catch {
            message = error.localizedDescription
        }
    }
}

struct LibraryEditor: View {
    @State var card: LibraryCard
    let onSave: (LibraryCard) -> Void

    @State private var loading = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Picker("Books from", selection: $card.source) {
                    ForEach(ReadingSource.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowSeparator(.hidden)
                switch card.source {
                case .fable:
                    if let account = card.fableAccount {
                        LabeledContent("Signed in", value: account.email)
                        Button("Sign Out of Fable", role: .destructive) {
                            card.fableAccount = nil
                            FableAccountAPI.signOut()
                        }
                    } else {
                        PasteLinkField(placeholder: "Currently Reading list link", text: $card.fableReading)
                        PasteLinkField(placeholder: "Finished list link (optional)", text: $card.fableFinished)
                        Text("Or sign in instead: tap ··· under the card > Change Where It Comes From.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                case .goodreads:
                    PasteLinkField(placeholder: "Goodreads profile link", text: $card.goodreadsUser)
                case .none:
                    EmptyView()
                }
                if card.source != .none {
                    Button {
                        Task { await load() }
                    } label: {
                        HStack {
                            Label("Update Now", systemImage: "arrow.clockwise")
                            if loading { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(!card.isConnected || loading)
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } footer: {
                switch card.source {
                case .fable: Text(card.fableAccount != nil
                    ? "Your lists come from your Fable account, and pages you log here are sent to Fable. Fable has no official way for other apps to connect, so this could stop working if Fable changes it."
                    : "Paste the share link of each Fable list (set to Everyone). Fable has no official way for other apps to connect, so this could stop working if Fable changes it.")
                case .goodreads: Text("Paste your public Goodreads profile link. Your page comes from the progress updates you post in Goodreads.")
                case .none: Text("Type the book in below and log your page as you read.")
                }
            }

            Section {
                TextField("Title", text: $card.title)
                TextField("Author", text: $card.author)
                Stepper(value: $card.pagesRead, in: 0...max(card.totalPages, card.pagesRead, 5000), step: 1) {
                    HStack {
                        Text("Page")
                        Spacer()
                        TextField("0", value: $card.pagesRead, format: .number)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 70)
                    }
                }
                HStack {
                    Text("Pages in the book")
                    Spacer()
                    TextField("0", value: $card.totalPages, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 70)
                }
                DatePicker("Started", selection: $card.started, displayedComponents: .date)
                Button("Log Today's Page") {
                    card.logProgress()
                    message = "Logged page \(card.pagesRead)."
                }
                .disabled(card.pagesRead == 0)
            } header: {
                Text("Reading now")
            } footer: {
                Text(estimate)
            }

            Section {
                DatePicker("Goal", selection: $card.dueDate, displayedComponents: .date)
                TextField("Reader's name (you)", text: $card.borrower)
            } footer: {
                Text("The goal is used as the due date until there's a reading pace to go by.")
            }

            Section {
                ForEach($card.history) { $entry in
                    VStack(alignment: .leading) {
                        TextField("Book", text: $entry.text)
                        DatePicker("Finished", selection: $entry.date, displayedComponents: .date)
                    }
                }
                .onDelete { card.history.remove(atOffsets: $0) }
                Button("Add a Finished Book") { card.history.insert(LibraryCard.Entry(), at: 0) }
                if !card.title.isEmpty {
                    Button("I Finished \(card.title)") {
                        card.startBook(title: "", author: "", pages: 0)
                    }
                }
            } header: {
                Text("Finished")
            } footer: {
                Text("Stamped in the rows under the book you're reading, newest first.")
            }
        }
        .navigationTitle("Library Card")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(EditorButtons { onSave(card) })
    }

    private var estimate: String {
        let date = card.finishDate().formatted(date: .abbreviated, time: .omitted)
        if let pace = card.pace, card.totalPages > card.pagesRead {
            return "At about \(Int(pace.rounded())) pages a day you'll finish around \(date). Log your page every day or two to keep the estimate close."
        }
        return "Due \(date). Log your page on a couple of days and the due date becomes an estimate from your pace."
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            card = try await PassFeeds.library(card)
            message = card.title.isEmpty ? "Got your finished books." : "Reading \(card.title)."
        } catch {
            message = error.localizedDescription
        }
    }
}

struct FlightEditor: View {
    @State var pass: BoardingPass
    let onSave: (BoardingPass) -> Void

    @State private var loading = false
    @State private var message: String?
    @State private var importSource: PassImportSource?

    var body: some View {
        Form {
            Section {
                Menu {
                    if BoardingPassScanner.isAvailable {
                        Button { importSource = .scan } label: { Label("Scan the Barcode", systemImage: "barcode.viewfinder") }
                    }
                    Button { importSource = .photo } label: { Label("Screenshot or Photo", systemImage: "photo") }
                    Button { importSource = .file } label: { Label("Wallet Pass or PDF", systemImage: "doc") }
                } label: {
                    HStack {
                        Label("Import My Boarding Pass", systemImage: "airplane.departure")
                        if loading { Spacer(); ProgressView() }
                    }
                }
                Button {
                    Task { await find() }
                } label: {
                    Label("Find My Next Flight in Calendar", systemImage: "calendar")
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } footer: {
                Text("The barcode on your pass has your name, flight, route, seat, class and booking code, but not the time or gate. Those are read from the printed text when they're on it; otherwise add them below.")
            }

            Section("Flight") {
                TextField("Passenger", text: $pass.passenger)
                TextField("Airline", text: $pass.airline)
                TextField("Flight number", text: $pass.flight).textInputAutocapitalization(.characters)
                DatePicker("Departs", selection: $pass.departure)
                TextField("Gate", text: $pass.gate).textInputAutocapitalization(.characters)
                TextField("Seat", text: $pass.seat).textInputAutocapitalization(.characters)
                Picker("Class", selection: $pass.travelClass) {
                    Text("None").tag("")
                    ForEach(["Economy", "Premium Economy", "Business", "First"], id: \.self) { Text($0).tag($0) }
                    if !["", "Economy", "Premium Economy", "Business", "First"].contains(pass.travelClass) {
                        Text(pass.travelClass).tag(pass.travelClass)
                    }
                }
                TextField("Boarding group", text: $pass.group).textInputAutocapitalization(.characters)
                TextField("Confirmation code", text: $pass.confirmation)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
            }
            Section("Route") {
                TextField("From (airport code)", text: $pass.from).textInputAutocapitalization(.characters)
                TextField("From city", text: $pass.fromCity)
                TextField("To (airport code)", text: $pass.to).textInputAutocapitalization(.characters)
                TextField("To city", text: $pass.toCity)
            }
            Section {
                Button("Start the Countdown Now") { pass.countdownStart = .now }
            } footer: {
                Text("The plane starts at \(pass.from.isEmpty ? "the origin" : pass.from) when the countdown starts (\(pass.countdownStart.formatted(date: .abbreviated, time: .shortened))) and reaches \(pass.to.isEmpty ? "the destination" : pass.to) at departure.")
            }
        }
        .navigationTitle("Boarding Pass")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(EditorButtons { onSave(pass) })
        .modifier(BoardingPassImporting(source: $importSource, loading: $loading) { result in
            switch result {
            case .success(let found): imported(found)
            case .failure(let error): message = error.localizedDescription
            }
        })
    }

    private func imported(_ found: BoardingPassImport.Found) {
        pass = found.apply(to: pass)
        var missing: [String] = []
        if found.departure == nil && found.boarding == nil { missing.append("departure time") }
        if found.gate == nil { missing.append("gate") }
        let flight = pass.flight.isEmpty ? "your flight" : pass.flight
        message = missing.isEmpty ? "Imported \(flight)."
            : "Imported \(flight). Check the \(missing.joined(separator: " and ")) below; the pass didn't show \(missing.count == 1 ? "it" : "them")."
    }

    private func find() async {
        loading = true
        defer { loading = false }
        do {
            let found = try await PassFeeds.nextFlight(passenger: pass.passenger)
            var updated = found
            if updated.airline.isEmpty { updated.airline = pass.airline }
            updated.travelClass = pass.travelClass
            updated.confirmation = pass.confirmation
            updated.group = pass.group
            pass = updated
            message = "Found \(found.flight.isEmpty ? "a flight" : found.flight) on \(found.departure.formatted(date: .abbreviated, time: .shortened))."
        } catch {
            message = error.localizedDescription
        }
    }
}

// MARK: - Style

/// Colors and fonts for one pass, mixed and matched, with a live preview.
struct PassStyleEditor: View {
    @State var style: PassStyle
    let original: PassStyle
    var size: CGSize = PassLayout.size
    let preview: (PassStyle) -> AnyView
    let onSave: (PassStyle) -> Void

    var body: some View {
        Form {
            Section {
                ScaledPass(size: size) { preview(style) }
                    .aspectRatio(size.width / size.height, contentMode: .fit)
                    .frame(maxHeight: 260)
                    .padding(.vertical, 10)
                    .listRowBackground(Color.clear)
            }
            Section("Colors") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58), spacing: 10)], spacing: 12) {
                    ForEach(PassPalette.allCases) { palette in
                        Button {
                            style.palette = palette
                            style.accentRGB = nil
                        } label: {
                            VStack(spacing: 4) {
                                ZStack(alignment: .bottomTrailing) {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(LinearGradient(colors: [palette.paper.0, palette.paper.1],
                                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                                    Circle().fill(palette.accent).frame(width: 14, height: 14).padding(5)
                                    Text("Aa").font(.system(size: 13, weight: .bold)).foregroundStyle(palette.ink)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                                .frame(height: 40)
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .stroke(style.palette == palette ? Color.accentColor : Color.secondary.opacity(0.3),
                                            lineWidth: style.palette == palette ? 2.5 : 0.5))
                                Text(palette.title).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
                ColorPicker("Accent color", selection: accent, supportsOpacity: false)
                if style.accentRGB != nil {
                    Button("Use the Palette's Accent") { style.accentRGB = nil }
                }
            }
            Section {
                fontPicker("Titles", selection: $style.titleFont)
                fontPicker("Text", selection: $style.textFont)
                fontPicker("Handwriting", selection: $style.handFont)
            } header: {
                Text("Fonts")
            } footer: {
                Text("Titles are the film, book and airports. Handwriting is the names on the library card.")
            }
            Section {
                Button("Back to the Original Look") { style = original }
            }
        }
        .navigationTitle("Style")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(EditorButtons { onSave(style) })
    }

    private func fontPicker(_ title: String, selection: Binding<PassFont>) -> some View {
        Picker(title, selection: selection) {
            ForEach(PassFont.allCases) { font in
                Text(font.title).font(font.font(17)).tag(font)
            }
        }
        .pickerStyle(.navigationLink)
    }

    private var accent: Binding<Color> {
        Binding {
            style.accent
        } set: { color in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
            style.accentRGB = [Double(r), Double(g), Double(b)]
        }
    }
}
