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
                SetupChoice(title: "Fable", detail: "Sign in, or share your lists. Uses Currently Reading and Finished.",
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
    @State private var signIn = true
    @State private var email = ""
    @State private var password = ""
    @State private var loading = false
    @State private var error: String?
    @State private var found: LibraryCard?

    var body: some View {
        SetupPage(title: "Connect \(source.title)", subtitle: subtitle) {
            if source == .fable {
                Picker("How", selection: $signIn) {
                    Text("Sign In").tag(true)
                    Text("Share a List Link").tag(false)
                }
                .pickerStyle(.segmented)
            }
            if source == .fable && signIn {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Fable email", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                    SecureField("Fable password", text: $password)
                        .textContentType(.password)
                        .textFieldStyle(.roundedBorder)
                    Text("Your lists are found for you, nothing needs to be public, and pages you log here are sent to Fable too. The password goes only to Fable's sign-in and isn't saved.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else {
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
                SetupButton(title: source == .fable && signIn ? "Sign In" : "Connect", busy: loading,
                            disabled: source == .fable && signIn ? email.isEmpty || password.isEmpty : reading.isEmpty && finished.isEmpty) {
                    Task { await connect() }
                }
            }
            Text(note).font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear {
            reading = source == .fable ? card.fableReading : card.goodreadsUser
            finished = card.fableFinished
            showFinished = !finished.isEmpty
            email = card.fableAccount?.email ?? ""
            signIn = card.fableAccount != nil || card.fableReading.isEmpty
        }
        .onChange(of: reading) { _, _ in found = nil; error = nil }
        .onChange(of: email) { _, _ in found = nil; error = nil }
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
            ? "Fable has no official way for other apps to connect, so this works the way Fable's own app does and could stop working if Fable changes it. Fable doesn't hand out your page, so tap Log Page on the card as you read."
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
        if source == .fable && signIn {
            do {
                updated.fableAccount = try await FableAccountAPI.signIn(email: email.trimmingCharacters(in: .whitespaces),
                                                                        password: password)
                password = ""
                updated.fableReading = ""
                updated.fableFinished = ""
            } catch {
                self.error = error.localizedDescription
                return
            }
        } else if source == .fable {
            updated.fableAccount = nil
            FableAccountAPI.signOut()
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

    private enum Service: Hashable { case letterboxd, jellyfin }

    @Environment(\.dismiss) private var dismiss
    @State private var path: [Service] = []

    var body: some View {
        NavigationStack(path: $path) {
            SetupPage(title: "Your Movie Ticket", subtitle: "A ticket stub for the last film you watched. Where do you watch or log your films?") {
                SetupChoice(title: "Letterboxd", detail: "Your latest diary entry, with its poster and your rating.",
                            systemImage: "film.stack.fill", tint: .green) { path.append(.letterboxd) }
                SetupChoice(title: "Jellyfin", detail: "The last film you finished on your Jellyfin server.",
                            systemImage: "play.tv.fill", tint: .purple) { path.append(.jellyfin) }
                SetupChoice(title: "I'll Type It In", detail: "Add the film, date and rating yourself.",
                            systemImage: "pencil", tint: .gray) {
                    dismiss()
                    onManual()
                }
            }
            .modifier(CancelToolbar())
            .navigationDestination(for: Service.self) { service in
                switch service {
                case .letterboxd: LetterboxdConnect(onDone: done)
                case .jellyfin: JellyfinConnect(onDone: done)
                }
            }
        }
    }

    private func done(_ ticket: MovieTicket, _ poster: UIImage?) {
        onSave(ticket, poster)
        dismiss()
    }
}

private struct LetterboxdConnect: View {
    let onDone: (MovieTicket, UIImage?) -> Void

    @State private var username = ""
    @State private var loading = false
    @State private var error: String?
    @State private var found: (MovieTicket, UIImage?)?

    var body: some View {
        SetupPage(title: "Connect Letterboxd", subtitle: "The ticket updates whenever you log a new film.") {
            SetupSteps(steps: ["Type your **Letterboxd username**, or paste your profile link.", "Tap **Connect**."])
            PasteLinkField(placeholder: "Username or letterboxd.com/…", text: $username)
            if let error { SetupError(message: error) }
            if let found {
                SetupResult(title: found.0.title,
                            detail: "Watched \(found.0.watched.formatted(date: .abbreviated, time: .omitted))\(found.0.rating == nil ? "" : " · " + found.0.stars)")
                SetupButton(title: "Done") { onDone(found.0, found.1) }
            } else {
                SetupButton(title: "Connect", busy: loading, disabled: username.isEmpty) {
                    Task {
                        loading = true
                        error = nil
                        defer { loading = false }
                        do { found = try await PassFeeds.letterboxd(username) } catch { self.error = error.localizedDescription }
                    }
                }
            }
        }
        .onChange(of: username) { _, _ in found = nil; error = nil }
    }
}

/// Server address, then Quick Connect (a code approved from any Jellyfin app) or a
/// username and password.
private struct JellyfinConnect: View {
    let onDone: (MovieTicket, UIImage?) -> Void

    @AppStorage("jellyfin.lastServer") private var address = ""
    @State private var server: URL?
    @State private var serverName = ""
    @State private var usePassword = false
    @State private var username = ""
    @State private var password = ""
    @State private var quickCode: String?
    @State private var waiting: Task<Void, Never>?
    @State private var loading = false
    @State private var error: String?
    @State private var found: (MovieTicket, UIImage?)?

    var body: some View {
        SetupPage(title: "Connect Jellyfin", subtitle: "Works with Jellyfin's built-in sign-in, so there's nothing to install on your server.") {
            if let found {
                SetupResult(title: found.0.title,
                            detail: "Watched \(found.0.watched.formatted(date: .abbreviated, time: .omitted)) on \(serverName)")
                Text("Your rating isn't stored in Jellyfin, so add it in Edit Details if you'd like stars on the ticket.")
                    .font(.footnote).foregroundStyle(.secondary)
                SetupButton(title: "Done") { onDone(found.0, found.1) }
            } else if let server {
                SetupResult(title: serverName, detail: server.absoluteString)
                if let quickCode {
                    VStack(spacing: 10) {
                        Text(quickCode)
                            .font(.system(size: 44, weight: .bold, design: .monospaced))
                            .kerning(6)
                        SetupSteps(steps: ["Open Jellyfin on another device where you're signed in (TV, computer or the Jellyfin app).",
                                           "Go to your **profile** (or Settings) > **Quick Connect**.",
                                           "Type this code and tap **Authorize**. This screen continues by itself."])
                        HStack { ProgressView(); Text("Waiting for approval…").foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                } else if usePassword {
                    TextField("Username", text: $username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .textFieldStyle(.roundedBorder)
                    SetupButton(title: "Sign In", busy: loading, disabled: username.isEmpty) {
                        run { try await Jellyfin.signIn(server, username: username, password: password) }
                    }
                    Button("Use Quick Connect Instead") { usePassword = false }.frame(maxWidth: .infinity)
                } else {
                    SetupChoice(title: "Quick Connect", detail: "Get a code and approve it in Jellyfin on your TV or computer. No password to type.",
                                systemImage: "qrcode", tint: .purple) { startQuickConnect(server) }
                    SetupChoice(title: "Username and Password", detail: "Sign in with your Jellyfin account.",
                                systemImage: "person.badge.key.fill", tint: .blue) { usePassword = true }
                    if loading { ProgressView().frame(maxWidth: .infinity) }
                }
                if let error { SetupError(message: error) }
            } else {
                SetupSteps(steps: ["Type your **Jellyfin server's address**, the same one you use in the browser or the Jellyfin app.",
                                   "On your home network that's often like **192.168.1.20:8096**."])
                PasteLinkField(placeholder: "Server address", text: $address)
                if let error { SetupError(message: error) }
                SetupButton(title: "Continue", busy: loading, disabled: address.isEmpty) {
                    Task {
                        loading = true
                        error = nil
                        defer { loading = false }
                        guard let url = Jellyfin.normalize(address) else { error = Jellyfin.Failure.badAddress.localizedDescription; return }
                        do {
                            serverName = try await Jellyfin.serverName(url)
                            withAnimation { server = url }
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
        }
        .onDisappear { waiting?.cancel() }
    }

    private func startQuickConnect(_ server: URL) {
        error = nil
        loading = true
        waiting?.cancel()
        waiting = Task {
            do {
                let quick = try await Jellyfin.startQuickConnect(server)
                loading = false
                withAnimation { quickCode = quick.code }
                let account = try await Jellyfin.finishQuickConnect(server, quick)
                await finish(account)
            } catch is CancellationError {
            } catch {
                loading = false
                quickCode = nil
                self.error = error.localizedDescription
            }
        }
    }

    private func run(_ signIn: @escaping () async throws -> JellyfinAccount) {
        Task {
            loading = true
            error = nil
            defer { loading = false }
            do {
                await finish(try await signIn())
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func finish(_ account: JellyfinAccount) async {
        var account = account
        account.serverName = serverName
        password = ""
        do {
            let result = try await Jellyfin.lastFilm(account)
            withAnimation { found = result; quickCode = nil }
        } catch {
            quickCode = nil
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
