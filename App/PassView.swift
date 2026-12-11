import PhotosUI
import SwiftUI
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
            passes.library.goodreadsUser.isEmpty ? "Type in a book, or connect Goodreads" : "From Goodreads"
        case .flight:
            passes.flight.flight.isEmpty ? "Find your next flight in Calendar, or type it in" : "Flight \(passes.flight.flight)"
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
        if !passes.library.goodreadsUser.isEmpty,
           let card = try? await PassFeeds.goodreads(passes.library.goodreadsUser, borrower: passes.library.borrower),
           card.title != passes.library.title || card.history != passes.library.history {
            var updated = card
            if card.title == passes.library.title { updated.dueDate = passes.library.dueDate }
            passes.library = updated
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

    @State private var profile = ""
    @State private var loading = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                TextField("Goodreads profile link or user number", text: $profile)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    Task { await load() }
                } label: {
                    HStack {
                        Text("Get My Books")
                        if loading { Spacer(); ProgressView() }
                    }
                }
                .disabled(profile.isEmpty || loading)
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("From Goodreads")
            } footer: {
                Text("Uses your public Currently Reading and Read shelves. Fable doesn't share reading lists outside its app, so for Fable books type them in below.")
            }

            Section("Card") {
                TextField("Title", text: $card.title)
                TextField("Author", text: $card.author)
                TextField("Borrower's name (you)", text: $card.borrower)
                DatePicker("Due date", selection: $card.dueDate, displayedComponents: .date)
            }

            Section {
                ForEach($card.history) { $entry in
                    VStack(alignment: .leading) {
                        TextField("Book", text: $entry.text)
                        DatePicker("Read", selection: $entry.date, displayedComponents: .date)
                    }
                }
                .onDelete { card.history.remove(atOffsets: $0) }
                if card.history.count < 3 {
                    Button("Add a Book") { card.history.append(LibraryCard.Entry()) }
                }
            } header: {
                Text("Read before")
            } footer: {
                Text("Up to three, stamped in the rows under yours.")
            }
        }
        .navigationTitle("Library Card")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(EditorButtons { onSave(card) })
        .onAppear { profile = card.goodreadsUser }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            card = try await PassFeeds.goodreads(profile, borrower: card.borrower)
            message = "Found \(card.title)."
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

    var body: some View {
        Form {
            Section {
                Button {
                    Task { await find() }
                } label: {
                    HStack {
                        Label("Find My Next Flight", systemImage: "calendar")
                        if loading { Spacer(); ProgressView() }
                    }
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } footer: {
                Text("Looks in your calendar for an event like \"Flight to Austin (AA 1234)\", the kind airline emails and Gmail add. Check the details below; anything missing you can type in.")
            }

            Section("Flight") {
                TextField("Passenger", text: $pass.passenger)
                TextField("Airline", text: $pass.airline)
                TextField("Flight number", text: $pass.flight).textInputAutocapitalization(.characters)
                DatePicker("Departs", selection: $pass.departure)
                TextField("Gate", text: $pass.gate).textInputAutocapitalization(.characters)
                TextField("Seat", text: $pass.seat).textInputAutocapitalization(.characters)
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
    }

    private func find() async {
        loading = true
        defer { loading = false }
        do {
            let found = try await PassFeeds.nextFlight(passenger: pass.passenger)
            var updated = found
            if updated.airline.isEmpty { updated.airline = pass.airline }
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
