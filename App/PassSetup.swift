import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Pieces shared by the setup screens

/// A big tappable choice: icon, title and one line saying what happens.
struct SetupChoice: View {
    let title: String
    let detail: String
    let systemImage: String
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: systemImage)
                    .font(.title2)
                    .foregroundStyle(tint)
                    .frame(width: 44, height: 44)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

/// Numbered steps, short enough to follow with the other app open.
struct SetupSteps: View {
    let steps: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(steps.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1)")
                        .font(.footnote.bold())
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.accentColor))
                    Text(LocalizedStringKey(steps[index]))
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// A link field with a Paste button next to it, so nobody has to fiddle with the text.
struct PasteLinkField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .textFieldStyle(.roundedBorder)
            PasteButton(payloadType: String.self) { strings in
                let pasted = strings.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                DispatchQueue.main.async { text = pasted }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.roundedRectangle)
        }
    }
}

/// The large button at the bottom of each setup screen.
struct SetupButton: View {
    let title: String
    var busy = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                if busy { ProgressView().tint(.white) }
                Text(title).bold()
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(disabled || busy)
    }
}

/// A done message with a check mark.
struct SetupResult: View {
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct SetupError: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct SetupPage<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.title2.bold())
                    Text(subtitle).foregroundStyle(.secondary)
                }
                content
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct CancelToolbar: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
    }
}

// MARK: - Library card

struct LibrarySetup: View {
    @State var card: LibraryCard
    let onSave: (LibraryCard) -> Void
    /// "I'll type it in": the full editor instead.
    let onManual: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var path: [ReadingSource] = []

    var body: some View {
        NavigationStack(path: $path) {
            SetupPage(title: "Your Reading Record",
                      subtitle: "The card shows the book you're reading, when you'll finish it at your pace, and crosses off the books you've finished. Where do you keep track of your books?") {
                SetupChoice(title: "Fable", detail: "Uses your Currently Reading and Finished lists.",
                            systemImage: "books.vertical.fill", tint: .orange) { path.append(.fable) }
                SetupChoice(title: "Goodreads", detail: "Uses your Currently Reading and Read shelves, and your page updates.",
                            systemImage: "book.fill", tint: .brown) { path.append(.goodreads) }
                SetupChoice(title: "I'll Type It In", detail: "Add the book yourself and log your page as you go.",
                            systemImage: "pencil", tint: .gray) {
                    dismiss()
                    onManual()
                }
            }
            .modifier(CancelToolbar())
            .navigationDestination(for: ReadingSource.self) { source in
                LibraryConnect(card: card, source: source) { connected in
                    onSave(connected)
                    dismiss()
                }
            }
        }
    }
}

/// Paste a link, tap Connect, see what was found.
private struct LibraryConnect: View {
    @State var card: LibraryCard
    let source: ReadingSource
    let onDone: (LibraryCard) -> Void

    @State private var reading = ""
    @State private var finished = ""
    @State private var showFinished = false
    @State private var loading = false
    @State private var error: String?
    @State private var found: LibraryCard?

    var body: some View {
        SetupPage(title: "Connect \(source.title)", subtitle: subtitle) {
            SetupSteps(steps: steps)
            VStack(alignment: .leading, spacing: 10) {
                if source == .fable {
                    Text("Currently Reading list link").font(.footnote.bold()).foregroundStyle(.secondary)
                    PasteLinkField(placeholder: "https://fable.co/…", text: $reading)
                    DisclosureGroup("Add your Finished list too", isExpanded: $showFinished) {
                        PasteLinkField(placeholder: "https://fable.co/…", text: $finished).padding(.top, 6)
                    }
                    .font(.subheadline)
                } else {
                    Text("Profile link").font(.footnote.bold()).foregroundStyle(.secondary)
                    PasteLinkField(placeholder: "https://www.goodreads.com/user/show/…", text: $reading)
                }
            }
            if let error { SetupError(message: error) }
            if let found {
                SetupResult(title: found.title.isEmpty ? "Connected" : "Reading \(found.title)",
                            detail: summary(found))
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your name for the card (optional)").font(.footnote.bold()).foregroundStyle(.secondary)
                    TextField("Name", text: Binding(get: { self.found?.borrower ?? "" },
                                                    set: { self.found?.borrower = $0 }))
                        .textFieldStyle(.roundedBorder)
                }
                SetupButton(title: "Done") { onDone(found) }
            } else {
                SetupButton(title: "Connect", busy: loading, disabled: reading.isEmpty && finished.isEmpty) {
                    Task { await connect() }
                }
            }
            Text(note).font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear {
            reading = source == .fable ? card.fableReading : card.goodreadsUser
            finished = card.fableFinished
            showFinished = !finished.isEmpty
        }
        .onChange(of: reading) { _, _ in found = nil; error = nil }
    }

    private var subtitle: String {
        source == .fable ? "Share your list from Fable, then paste its link here."
            : "Copy your Goodreads profile link, then paste it here."
    }

    private var steps: [String] {
        switch source {
        case .fable:
            ["In **Fable**, open **My Books** and tap your **Currently Reading** list.",
             "Set who can see the list to **Everyone**.",
             "Tap **Share** and choose **Copy Link**.",
             "Come back and tap **Paste** below."]
        default:
            ["In **Goodreads**, go to your **profile**.",
             "Make sure your profile is **public** (Settings > Privacy > who can view my profile: anyone).",
             "Tap **Share** and **Copy Link** (on the web, copy the address of your profile page).",
             "Come back and tap **Paste** below."]
        }
    }

    private var note: String {
        source == .fable
            ? "Fable has no official way for apps to read lists, so this uses the one its website uses and could stop working if Fable changes it. Fable doesn't share your page publicly, so tap Log Page on the card as you read."
            : "Your page comes from the progress updates you post in Goodreads. GlassMotion checks for new ones when you open the Pass tab."
    }

    private func summary(_ card: LibraryCard) -> String {
        var parts: [String] = []
        if !card.title.isEmpty {
            parts.append(card.totalPages > 0 ? "page \(card.pagesRead) of \(card.totalPages)" : "add the page count in Edit")
        }
        if !card.history.isEmpty { parts.append("\(card.history.count) finished \(card.history.count == 1 ? "book" : "books")") }
        return parts.isEmpty ? "No books on it yet." : parts.joined(separator: " · ").capitalizedFirst
    }

    private func connect() async {
        loading = true
        error = nil
        defer { loading = false }
        var updated = card
        updated.source = source
        if source == .fable {
            updated.fableReading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
            updated.fableFinished = finished.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            guard PassFeeds.goodreadsID(reading) != nil else {
                error = "That doesn't look like a Goodreads profile link. It has /user/show/ and a number in it."
                return
            }
            updated.goodreadsUser = reading
        }
        do {
            found = try await PassFeeds.library(updated)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

/// "What page are you on?": the one thing a reader updates often.
struct PageLogSheet: View {
    @State var card: LibraryCard
    let onSave: (LibraryCard) -> Void

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var page: Int?
    @State private var total: Int?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Text(card.title.isEmpty ? "Your book" : card.title)
                    .font(.headline)
                    .multilineTextAlignment(.center)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Page").foregroundStyle(.secondary)
                    TextField("0", value: $page, format: .number)
                        .keyboardType(.numberPad)
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .frame(width: 130)
                        .focused($focused)
                    Text("of").foregroundStyle(.secondary)
                    if card.totalPages > 0 {
                        Text("\(card.totalPages)").font(.title2.bold())
                    } else {
                        TextField("pages", value: $total, format: .number)
                            .keyboardType(.numberPad)
                            .font(.title2.bold())
                            .frame(width: 80)
                    }
                }
                Text(estimate).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .padding(20)
            .navigationTitle("Log Your Page")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(updated)
                        dismiss()
                    }
                    .bold()
                    .disabled(page == nil)
                }
            }
            .onAppear {
                page = card.pagesRead > 0 ? card.pagesRead : nil
                focused = true
            }
        }
        .presentationDetents([.medium])
    }

    private var updated: LibraryCard {
        var card = card
        if let total, total > 0 { card.totalPages = total }
        if let page {
            card.pagesRead = card.totalPages > 0 ? min(page, card.totalPages) : page
            card.logProgress()
        }
        return card
    }

    private var estimate: String {
        let card = updated
        guard card.totalPages > 0 else { return "Add the number of pages to see when you'll finish." }
        if card.pagesRead >= card.totalPages { return "That's the whole book. Nice! It'll be crossed off when you start the next one." }
        return "At your pace you'll finish around \(card.finishDate().formatted(date: .abbreviated, time: .omitted))."
    }
}

// MARK: - Movie ticket

struct MovieSetup: View {
    let onSave: (MovieTicket, UIImage?) -> Void
    let onManual: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showConnect = false
    @State private var username = ""
    @State private var loading = false
    @State private var error: String?
    @State private var found: (MovieTicket, UIImage?)?

    var body: some View {
        NavigationStack {
            SetupPage(title: "Your Movie Ticket", subtitle: "A ticket stub for the last film you watched.") {
                if !showConnect {
                    SetupChoice(title: "Letterboxd", detail: "Your latest diary entry, with its poster and your rating. It updates when you log a new film.",
                                systemImage: "film.stack.fill", tint: .green) { withAnimation { showConnect = true } }
                    SetupChoice(title: "I'll Type It In", detail: "Add the film, date and rating yourself.",
                                systemImage: "pencil", tint: .gray) {
                        dismiss()
                        onManual()
                    }
                } else {
                    SetupSteps(steps: ["Type your **Letterboxd username**, or paste your profile link.",
                                       "Tap **Connect**."])
                    PasteLinkField(placeholder: "Username or letterboxd.com/…", text: $username)
                    if let error { SetupError(message: error) }
                    if let found {
                        SetupResult(title: found.0.title, detail: "Watched \(found.0.watched.formatted(date: .abbreviated, time: .omitted))\(found.0.rating == nil ? "" : " · " + found.0.stars)")
                        SetupButton(title: "Done") {
                            onSave(found.0, found.1)
                            dismiss()
                        }
                    } else {
                        SetupButton(title: "Connect", busy: loading, disabled: username.isEmpty) { Task { await connect() } }
                    }
                }
            }
            .modifier(CancelToolbar())
            .onChange(of: username) { _, _ in found = nil; error = nil }
        }
    }

    private func connect() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            found = try await PassFeeds.letterboxd(username)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Boarding pass

enum PassImportSource: String, Identifiable {
    case scan, photo, file
    var id: String { rawValue }
}

/// The camera, photo picker and file picker for a boarding pass, whichever is asked for.
struct BoardingPassImporting: ViewModifier {
    @Binding var source: PassImportSource?
    @Binding var loading: Bool
    let onResult: (Result<BoardingPassImport.Found, Error>) -> Void

    @State private var photoItem: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: presented(.photo), selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                run {
                    guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else {
                        throw BoardingPassImport.ImportError.unreadable
                    }
                    return BoardingPassImport.combine(try await BoardingPassImport.read(image: image))
                }
            }
            .fileImporter(isPresented: presented(.file),
                          allowedContentTypes: [UTType("com.apple.pkpass") ?? .data, .pdf, .image]) { result in
                switch result {
                case .success(let url): run { try await BoardingPassImport.read(file: url) }
                case .failure(let error): onResult(.failure(error))
                }
            }
            .sheet(isPresented: presented(.scan)) {
                NavigationStack {
                    BoardingPassScanner { found in
                        source = nil
                        onResult(.success(found))
                    }
                    .ignoresSafeArea()
                    .navigationTitle("Point at the Barcode")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { source = nil } } }
                }
            }
    }

    private func presented(_ kind: PassImportSource) -> Binding<Bool> {
        Binding(get: { source == kind }, set: { if !$0 && source == kind { source = nil } })
    }

    private func run(_ read: @escaping () async throws -> BoardingPassImport.Found) {
        Task {
            loading = true
            defer { loading = false }
            do {
                onResult(.success(try await read()))
            } catch {
                onResult(.failure(error))
            }
        }
    }
}

struct FlightSetup: View {
    @State var pass: BoardingPass
    let style: PassStyle
    let onSave: (BoardingPass) -> Void
    let onManual: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var importing: PassImportSource?
    @State private var loading = false
    @State private var error: String?
    @State private var found: BoardingPassImport.Found?

    var body: some View {
        NavigationStack {
            Group {
                if let found {
                    review(found)
                } else {
                    choose
                }
            }
            .modifier(CancelToolbar())
            .modifier(BoardingPassImporting(source: $importing, loading: $loading) { result in
                switch result {
                case .success(let value):
                    pass = value.apply(to: pass)
                    withAnimation { found = value }
                case .failure(let failure):
                    error = failure.localizedDescription
                }
            })
        }
    }

    private var choose: some View {
        SetupPage(title: "Your Boarding Pass",
                  subtitle: "Bring in your real boarding pass and GlassMotion fills in the flight, seat and class for you.") {
            if BoardingPassScanner.isAvailable {
                SetupChoice(title: "Scan the Barcode", detail: "Point the camera at the barcode on a paper pass or the airline app on another screen.",
                            systemImage: "barcode.viewfinder", tint: .blue) { importing = .scan }
            }
            SetupChoice(title: "Screenshot", detail: "Take a screenshot of the pass in the airline's app, then pick it here.",
                        systemImage: "photo.on.rectangle", tint: .purple) { importing = .photo }
            SetupChoice(title: "Wallet Pass or PDF", detail: "In Wallet, tap ··· > Share Pass > Save to Files. Or the PDF from the airline's email.",
                        systemImage: "wallet.pass.fill", tint: .indigo) { importing = .file }
            SetupChoice(title: "Find It in My Calendar", detail: "Looks for an event like \"Flight to Austin (AA 1234)\".",
                        systemImage: "calendar", tint: .red) { Task { await findInCalendar() } }
            SetupChoice(title: "I'll Type It In", detail: "Fill in the flight yourself.", systemImage: "pencil", tint: .gray) {
                dismiss()
                onManual()
            }
            if loading { HStack { ProgressView(); Text("Reading your pass…").foregroundStyle(.secondary) } }
            if let error { SetupError(message: error) }
        }
    }

    private func review(_ found: BoardingPassImport.Found) -> some View {
        let missingTime = found.departure == nil && found.boarding == nil
        return SetupPage(title: "Check Your Flight", subtitle: "Here's what was on your pass.") {
            ScaledPass(size: PassSize.medium.size) {
                BoardingPassCard(pass: pass, style: style, size: .medium)
            }
            .aspectRatio(PassSize.medium.size.width / PassSize.medium.size.height, contentMode: .fit)
            VStack(spacing: 0) {
                reviewRow("Flight", pass.flight)
                reviewRow("Route", pass.from.isEmpty ? "" : "\(pass.from) → \(pass.to)")
                reviewRow("Seat", pass.seat)
                reviewRow("Class", pass.travelClass)
                reviewRow("Passenger", pass.passenger)
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 10) {
                if missingTime {
                    Label("Your pass doesn't show the departure time. Add it so the countdown is right.", systemImage: "clock.badge.exclamationmark")
                        .font(.subheadline).foregroundStyle(.orange)
                }
                DatePicker("Departs", selection: $pass.departure)
                HStack {
                    Text("Gate")
                    TextField(found.gate == nil ? "Add later if you don't know it" : "Gate", text: $pass.gate)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.characters)
                }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            SetupButton(title: "Done") {
                onSave(pass)
                dismiss()
            }
            Button("Use a Different Pass") { withAnimation { self.found = nil } }
                .frame(maxWidth: .infinity)
        }
    }

    private func reviewRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value.isEmpty ? "Not on the pass" : value)
                .foregroundStyle(value.isEmpty ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.primary)
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func findInCalendar() async {
        loading = true
        error = nil
        defer { loading = false }
        do {
            let event = try await PassFeeds.nextFlight(passenger: pass.passenger)
            var value = BoardingPassImport.Found()
            value.flight = event.flight.isEmpty ? nil : event.flight
            value.from = event.from.isEmpty ? nil : event.from
            value.fromCity = event.fromCity.isEmpty ? nil : event.fromCity
            value.to = event.to.isEmpty ? nil : event.to
            value.toCity = event.toCity.isEmpty ? nil : event.toCity
            value.departure = event.departure
            value.seat = event.seat.isEmpty ? nil : event.seat
            value.gate = event.gate.isEmpty ? nil : event.gate
            pass = value.apply(to: pass)
            withAnimation { found = value }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
