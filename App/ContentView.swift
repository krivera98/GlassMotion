import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

/// A video picked in Photos, copied to a temporary file we own.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

struct ContentView: View {
    @State private var items: [MediaItem] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPhotoPicker = false
    @State private var showFileImporter = false
    @State private var widgetSeen: Date?
    @Environment(\.scenePhase) private var scenePhase
    @State private var isImporting = false
    @State private var errorMessage: String?
    @State private var renaming: MediaItem?
    @State private var newName = ""

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if !MediaStore.isAppGroupAvailable {
                        Label(
                            "The App Group isn't set up, so the widget can't see your media. Check APP_GROUP_ID and signing (see README).",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.footnote)
                        .foregroundStyle(.orange)
                    }

                    if items.isEmpty {
                        emptyLibrary
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(items) { item in
                                MediaTile(item: item)
                                    .contextMenu {
                                        Button {
                                            newName = item.name
                                            renaming = item
                                        } label: {
                                            Label("Rename", systemImage: "pencil")
                                        }
                                        Button(role: .destructive) {
                                            delete(item)
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }

                    NavigationLink {
                        FrameGallery(items: items)
                    } label: {
                        Label("Widget Frames", systemImage: "photo.artframe")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
                    }

                    howToAddWidget
                    widgetConnection
                }
                .padding()
            }
            .navigationTitle("GlassMotion")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // A PhotosPicker placed directly in a Menu doesn't open on iOS 26,
                        // so the menu item only flips a flag and .photosPicker presents it.
                        Button {
                            showPhotoPicker = true
                        } label: {
                            Label("From Photos", systemImage: "photo.on.rectangle")
                        }
                        Button {
                            showFileImporter = true
                        } label: {
                            Label("From Files", systemImage: "folder")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .disabled(isImporting)
                }
            }
            .overlay {
                if isImporting {
                    ProgressView("Importing…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                }
            }
            .photosPicker(
                isPresented: $showPhotoPicker,
                selection: $pickerItems,
                maxSelectionCount: 10,
                matching: .any(of: [.images, .videos])
            )
            .onChange(of: pickerItems) { _, selection in
                guard !selection.isEmpty else { return }
                Task {
                    await importFromPhotos(selection)
                    pickerItems = []
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.image, .movie],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls): Task { await importFromFiles(urls) }
                case .failure(let error): errorMessage = error.localizedDescription
                }
            }
            .alert("Couldn't import", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .alert("Rename", isPresented: Binding(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            )) {
                TextField("Name", text: $newName)
                Button("Save") { saveRename() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This name is what you pick when you edit the widget.")
            }
            .onAppear(perform: reload)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { reload() }
            }
        }
    }

    private var emptyLibrary: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.stack")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("Add a GIF, short video or photo")
                .font(.headline)
            Text("Tap + to pick from Photos or Files. Videos use their first \(Int(FrameExtractor.maxVideoSeconds)) seconds.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var howToAddWidget: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Put it on your Home Screen").font(.headline)
            Text("1. Touch and hold the Home Screen, tap Edit, then Add Widget.")
            Text("2. Search for GlassMotion and pick a size.")
            Text("3. Touch and hold the widget, tap Edit Widget, and choose the media.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }

    /// Shows whether the widget has reached the shared folder, with details to send back
    /// when it hasn't.
    private var widgetConnection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let widgetSeen {
                Label("Widget connected (last checked \(widgetSeen.formatted(.relative(presentation: .named))))",
                      systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Label("The widget hasn't reached this app's files yet. Add the widget to your Home Screen; if this stays, send a screenshot of this card and of the widget.",
                      systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
            }
            Text(AppGroup.report)
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: Actions

    private func reload() {
        if MediaStore.adoptMediaFromOtherGroups() > 0 {
            WidgetCenter.shared.reloadAllTimelines()
        }
        items = MediaStore.allItems()
        MediaStore.leaveNote(from: "app")
        widgetSeen = MediaStore.noteDate(from: "widget")
    }

    private func finishChanges() {
        reload()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func delete(_ item: MediaItem) {
        MediaStore.delete(item)
        finishChanges()
    }

    private func saveRename() {
        guard let item = renaming else { return }
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            try? MediaStore.rename(item, to: trimmed)
            finishChanges()
        }
        renaming = nil
    }

    private func defaultName(isVideo: Bool) -> String {
        let date = Date().formatted(date: .abbreviated, time: .shortened)
        return "\(isVideo ? "Video" : "Image") \(date)"
    }

    private func importFromPhotos(_ selection: [PhotosPickerItem]) async {
        isImporting = true
        var failures: [String] = []
        for pick in selection {
            do {
                let isVideo = pick.supportedContentTypes.contains { $0.conforms(to: .movie) }
                if isVideo {
                    guard let movie = try await pick.loadTransferable(type: PickedMovie.self) else {
                        throw ExtractError.unreadable
                    }
                    defer { try? FileManager.default.removeItem(at: movie.url) }
                    try await Importer.importVideo(at: movie.url, name: defaultName(isVideo: true))
                } else {
                    // Data keeps the original file, so a GIF stays animated.
                    guard let data = try await pick.loadTransferable(type: Data.self) else {
                        throw ExtractError.unreadable
                    }
                    try await Importer.importImage(data: data, name: defaultName(isVideo: false))
                }
            } catch {
                failures.append(error.localizedDescription)
            }
        }
        isImporting = false
        finishChanges()
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n") }
    }

    private func importFromFiles(_ urls: [URL]) async {
        isImporting = true
        var failures: [String] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name = url.deletingPathExtension().lastPathComponent
            do {
                let type = UTType(filenameExtension: url.pathExtension)
                if type?.conforms(to: .movie) == true {
                    try await Importer.importVideo(at: url, name: name)
                } else {
                    try await Importer.importImage(data: try Data(contentsOf: url), name: name)
                }
            } catch {
                failures.append("\(name): \(error.localizedDescription)")
            }
        }
        isImporting = false
        finishChanges()
        if !failures.isEmpty { errorMessage = failures.joined(separator: "\n") }
    }
}

struct MediaTile: View {
    let item: MediaItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FramePlayer(item: item)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text(item.name)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            Text(item.isAnimated
                 ? "\(item.frameCount) frames · \(item.duration.formatted(.number.precision(.fractionLength(1)))) s"
                 : "Still image")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// In-app preview that plays the stored frames.
struct FramePlayer: View {
    let item: MediaItem
    @State private var frames: [UIImage] = []

    var body: some View {
        Color.secondary.opacity(0.15)
            .overlay {
                if !frames.isEmpty {
                    // Redrawn at the clip's own frame rate (about 10 a second), not the
                    // screen's 60 or 120, and not at all for a still.
                    TimelineView(.animation(minimumInterval: frameTime, paused: !item.isAnimated || !isActive)) { context in
                        Image(uiImage: frames[frameIndex(at: context.date)])
                            .resizable()
                            .scaledToFill()
                    }
                }
            }
            .clipped()
            .task(id: item.id) {
                // Tiles are small: decode the frames at tile size, off the main thread.
                let item = item
                frames = await Task.detached(priority: .userInitiated) {
                    MediaStore.loadFrames(for: item, maxPixelSide: 480)
                }.value
            }
    }

    @Environment(\.scenePhase) private var scenePhase
    private var isActive: Bool { scenePhase == .active }

    private var frameTime: Double {
        item.isAnimated && item.frameCount > 0 ? max(1.0 / 30, item.duration / Double(item.frameCount)) : 1
    }

    private func frameIndex(at date: Date) -> Int {
        guard item.isAnimated, frames.count > 1 else { return 0 }
        return Int(date.timeIntervalSinceReferenceDate / frameTime) % frames.count
    }
}
