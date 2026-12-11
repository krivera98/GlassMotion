import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

/// The Pass tab: a movie ticket from your last logged film, a library card for what you're
/// reading, and a boarding pass for your next flight. Each can also go on the Home Screen
/// with the Pass widget.
struct PassView: View {
    @State private var passes = PassStore.load()
    @State private var poster = PassStore.poster()
    @State private var editing: Editing?
    @State private var styling: Editing?
    @State private var refreshing = false
    @AppStorage("passPreviewSize") private var previewSize: PassSize = .medium

    enum Editing: String, Identifiable {
        case movie, library, flight
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Picker("Size", selection: $previewSize) {
                        ForEach(PassSize.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    passSection("Movie Ticket", subtitle: source(for: .movie), kind: .movie) {
                        card(.movie, style: passes.movieStyle)
                    }
                    passSection("Library Card", subtitle: source(for: .library), kind: .library) {
                        card(.library, style: passes.libraryStyle)
                    }
                    passSection("Boarding Pass", subtitle: source(for: .flight), kind: .flight) {
                        card(.flight, style: passes.flightStyle)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("On the Home Screen").font(.headline)
                        Text("Add the Pass widget in any size (each has its own layout), then touch and hold it, choose Edit Widget and pick which pass it shows. On the boarding pass, the plane moves along the route as departure gets closer.")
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
            .sheet(item: $editing) { kind in
                NavigationStack {
                    switch kind {
                    case .movie: MovieEditor(ticket: passes.movie, poster: poster) { ticket, image in
                        passes.movie = ticket
                        poster = image
                        PassStore.savePoster(image)
                        save()
                    }
                    case .library: LibraryEditor(card: passes.library) { passes.library = $0; save() }
                    case .flight: FlightEditor(pass: passes.flight) { passes.flight = $0; save() }
                    }
                }
            }
            .sheet(item: $styling) { kind in
                NavigationStack {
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
            }
        }
    }

    private func passSection<Card: View>(_ title: String, subtitle: String, kind: Editing,
                                         @ViewBuilder card: () -> Card) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.bold())
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { styling = kind } label: { Image(systemName: "paintpalette") }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Style")
                Button("Edit") { editing = kind }
                    .buttonStyle(.bordered)
            }
            ScaledPass(size: previewSize.size) { card() }
                .aspectRatio(previewSize.size.width / previewSize.size.height, contentMode: .fit)
                .frame(maxWidth: previewSize == .small ? 220 : .infinity)
                .frame(maxWidth: .infinity)
                .onTapGesture { editing = kind }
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
            passes.movie.letterboxdUser.isEmpty ? "Type in a film, or connect Letterboxd" : "From Letterboxd · \(passes.movie.letterboxdUser)"
        case .library:
            passes.library.fableReading.isEmpty ? "Your reading record · type in a book, or connect Fable" : "From Fable · \(passes.library.progressText())"
        case .flight:
            passes.flight.flight.isEmpty ? "Import your boarding pass, or find your flight in Calendar"
                : ["Flight \(passes.flight.flight)", passes.flight.travelClass].filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    private func save() {
        PassStore.save(passes)
        WidgetCenter.shared.reloadTimelines(ofKind: "PassWidget")
    }

    /// Picks up a newly logged film or book when the tab opens or is pulled down.
    private func refreshFeeds() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        var changed = false
        if !passes.movie.letterboxdUser.isEmpty,
           let found = try? await PassFeeds.letterboxd(passes.movie.letterboxdUser),
           found.0.link != passes.movie.link || found.0.rating != passes.movie.rating {
            passes.movie = found.0
            poster = found.1
            PassStore.savePoster(found.1)
            changed = true
        }
        if !passes.library.fableReading.isEmpty || !passes.library.fableFinished.isEmpty,
           let card = try? await PassFeeds.fable(passes.library), card != passes.library {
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
            Section {
                TextField("Letterboxd username", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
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
                TextField("Currently Reading list link", text: $card.fableReading)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                TextField("Finished list link (optional)", text: $card.fableFinished)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button {
                    Task { await load() }
                } label: {
                    HStack {
                        Text("Get My Books")
                        if loading { Spacer(); ProgressView() }
                    }
                }
                .disabled((card.fableReading.isEmpty && card.fableFinished.isEmpty) || loading)
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("From Fable")
            } footer: {
                Text("In Fable, open a list, set who can see it to Everyone, then Share and copy the link. Fable has no official way for other apps to read lists, so this uses the one its website uses and may stop working if Fable changes it. Fable doesn't share page progress publicly, so log your page below.")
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
            card = try await PassFeeds.fable(card)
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
    @State private var photoItem: PhotosPickerItem?
    @State private var pickingPhoto = false
    @State private var pickingFile = false
    @State private var scanning = false

    var body: some View {
        Form {
            Section {
                Menu {
                    Button { pickingPhoto = true } label: { Label("Screenshot or Photo", systemImage: "photo") }
                    Button { pickingFile = true } label: { Label("Wallet Pass or PDF", systemImage: "doc") }
                    if BoardingPassScanner.isAvailable {
                        Button { scanning = true } label: { Label("Scan the Barcode", systemImage: "barcode.viewfinder") }
                    }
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
                Text("Import reads your real boarding pass: a screenshot from the airline's app, the Wallet pass (in Wallet, tap ··· > Share Pass, then Save to Files), the PDF from the airline's email, or the barcode itself. The barcode holds your name, flight, route, seat, class and booking code, but not the time or gate, so those come from the printed text when they're on it. You can also share a Wallet pass file straight to GlassMotion.")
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
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                await importing {
                    guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                        throw BoardingPassImport.ImportError.unreadable
                    }
                    return BoardingPassImport.combine(try await BoardingPassImport.read(image: image))
                }
                photoItem = nil
            }
        }
        .fileImporter(isPresented: $pickingFile,
                      allowedContentTypes: [UTType("com.apple.pkpass") ?? .data, .pdf, .image]) { result in
            guard case .success(let url) = result else { return }
            Task { await importing { try await BoardingPassImport.read(file: url) } }
        }
        .sheet(isPresented: $scanning) {
            NavigationStack {
                BoardingPassScanner { found in
                    scanning = false
                    Task { await importing { found } }
                }
                .ignoresSafeArea()
                .navigationTitle("Scan the Barcode")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { scanning = false } } }
            }
        }
    }

    private func importing(_ read: () async throws -> BoardingPassImport.Found) async {
        loading = true
        defer { loading = false }
        do {
            let found = try await read()
            pass = found.apply(to: pass)
            var missing: [String] = []
            if found.departure == nil && found.boarding == nil { missing.append("departure time") }
            if found.gate == nil { missing.append("gate") }
            let flight = pass.flight.isEmpty ? "your flight" : pass.flight
            message = missing.isEmpty ? "Imported \(flight)."
                : "Imported \(flight). Check the \(missing.joined(separator: " and ")) below; the pass didn't show \(missing.count == 1 ? "it" : "them")."
        } catch {
            message = error.localizedDescription
        }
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
