import PhotosUI
import SwiftUI
import WidgetKit

/// Board photos loaded once at a size the editor needs.
final class BoardPhotoCache {
    private var images: [String: UIImage] = [:]

    func images(for item: BoardItem, board: UUID) -> [UIImage] {
        item.photos.compactMap { name in
            if let image = images[name] { return image }
            let image = BoardStore.photo(name, board: board, maxPixels: 900)
            images[name] = image
            return image
        }
    }
}

// MARK: - Boards

/// A board to open, and what a widget link asked for when it opened it.
struct BoardRoute: Hashable {
    let id: UUID
    var request: BoardLink.Request?
    var token = UUID()
}

struct BoardsView: View {
    @Binding var request: BoardLink.Request?
    @State private var boards: [Board] = []
    @State private var cache = BoardPhotoCache()
    @State private var path: [BoardRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            list
                .navigationDestination(for: BoardRoute.self) { route in
                    if let board = BoardStore.load(route.id) {
                        BoardEditor(board: board, request: route.request)
                    } else {
                        ContentUnavailableView("Board not found", systemImage: "pin.slash")
                    }
                }
        }
        .onAppear(perform: openRequest)
        .onChange(of: request) { _, _ in openRequest() }
    }

    private func openRequest() {
        guard let request else { return }
        path = [BoardRoute(id: request.board, request: request)]
        self.request = nil
    }

    private var list: some View {
        List {
            Section {
                ForEach(boards) { board in
                    NavigationLink(value: BoardRoute(id: board.id)) {
                        HStack(spacing: 14) {
                            BoardView(board: board, shape: .large, photos: { cache.images(for: $0, board: board.id) })
                                .frame(width: 364, height: 382)
                                .scaleEffect(0.2, anchor: .topLeading)
                                .frame(width: 72.8, height: 76.4, alignment: .topLeading)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(board.name).font(.headline)
                                Text("\(board.items.count) things pinned").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets { BoardStore.delete(boards[index].id) }
                    boards.remove(atOffsets: offsets)
                }
                Button {
                    let board = Board.starter(named: boards.isEmpty ? "My Board" : "Board \(boards.count + 1)")
                    BoardStore.save(board)
                    boards.append(board)
                } label: {
                    Label("New Board", systemImage: "plus")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Put one on your Home Screen: add the GlassMotion widget in any size, touch and hold it, tap Edit Widget and set Show to Bulletin Board.")
                    Text("In the widget, tap an empty spot on the board to add a note, a drawing or a decoration there. Tap something on the board to move it, spin it, bring it to the front, edit it or take it off. Tap a line on a checklist note to tick it off, and the frame to send the top thing to the back.")
                }
            }
        }
        .navigationTitle("Bulletin Boards")
        .onAppear { boards = BoardStore.all() }
    }
}

// MARK: - Editor

struct BoardEditor: View {
    @State var board: Board
    /// What the widget link that opened this asked for.
    var request: BoardLink.Request?
    @State private var handledRequest = false
    /// The drawing being drawn, and whether it was just added (so Cancel takes it off again).
    @State private var drawing: UUID?
    @State private var drawingIsNew = false
    @State private var shape: BoardShape = .large
    @State private var selected: UUID?
    @State private var start: BoardPlacement?
    @State private var cache = BoardPhotoCache()
    @State private var editing: UUID?
    @State private var showSettings = false
    @State private var picking: Picking?
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showPicker = false

    /// What the photo picker is for.
    enum Picking: Equatable {
        case new(BoardItem.Kind)
        case cutout
        case replace(UUID)

        var isCutout: Bool { self == .cutout }

        var limit: Int {
            switch self {
            case .new(.strip): 4
            case .new(.print), .new(.instant): 5
            case .replace: 5
            default: 1
            }
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            Picker("Size", selection: $shape) {
                ForEach(BoardShape.allCases) { shape in
                    Text(shape.shortTitle).tag(shape)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            GeometryReader { proxy in
                let fit = min(proxy.size.width / shape.canvas.width, proxy.size.height / shape.canvas.height)
                let size = CGSize(width: shape.canvas.width * fit, height: shape.canvas.height * fit)
                canvas(size: size)
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 22 * fit, style: .continuous))
                    .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal)

            Text(selected == nil
                 ? "Drag things around. Pinch or twist with two fingers to size and tilt the one you picked."
                 : "Drag to move. Pinch to resize, twist to tilt.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            toolbar
        }
        .padding(.vertical, 8)
        .navigationTitle(board.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                addMenu
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
            }
        }
        .onAppear {
            guard !handledRequest else { return }
            handledRequest = true
            // The widget may have changed the board since the list loaded it.
            if let fresh = BoardStore.load(board.id) { board = fresh }
            board.interaction = nil
            if let request { handle(request) }
        }
        .sheet(item: Binding(get: { drawing.map(EditTarget.init) }, set: { drawing = $0?.id })) { target in
            if let index = board.items.firstIndex(where: { $0.id == target.id }) {
                DrawingEditorSheet(item: $board.items[index], boardID: board.id) { saved in
                    if !saved && drawingIsNew { board.remove(target.id) }
                    drawingIsNew = false
                    drawing = nil
                }
            }
        }
        // Saved a moment after the last change, so dragging doesn't write on every frame.
        .task(id: board) {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            BoardStore.save(board)
        }
        .sheet(isPresented: $showSettings) {
            BoardSettingsSheet(board: $board, shape: shape)
        }
        .sheet(item: Binding(get: { editing.map(EditTarget.init) }, set: { editing = $0?.id })) { target in
            if let index = board.items.firstIndex(where: { $0.id == target.id }) {
                ItemEditorSheet(item: $board.items[index], placement: placementBinding(target.id),
                                shape: shape, onReplacePhotos: {
                                    editing = nil
                                    picking = .replace(target.id)
                                    showPicker = true
                                }, onDelete: {
                                    editing = nil
                                    selected = nil
                                    board.remove(target.id)
                                })
            }
        }
        .photosPicker(isPresented: $showPicker, selection: $pickerItems,
                      maxSelectionCount: picking?.limit ?? 1, matching: .images)
        .onChange(of: pickerItems) { _, selection in
            guard !selection.isEmpty, let picking else { return }
            Task {
                await addPhotos(selection, for: picking)
                pickerItems = []
                self.picking = nil
            }
        }
    }

    private struct EditTarget: Identifiable { let id: UUID }

    // MARK: Canvas

    private func canvas(size: CGSize) -> some View {
        let geometry = BoardGeometry(size: size, frame: board.frame)
        return ZStack(alignment: .topLeading) {
            BoardView(board: board, shape: shape, photos: { cache.images(for: $0, board: board.id) })
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
            // An empty spot clears the selection.
            Color.white.opacity(0.001)
                .onTapGesture { selected = nil }
            ForEach(board.stacked(on: shape), id: \.item.id) { entry in
                let frame = geometry.frame(of: entry.item, entry.placement)
                let isSelected = selected == entry.item.id
                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .overlay {
                        if isSelected {
                            Rectangle()
                                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                                .padding(-4)
                        }
                    }
                    .frame(width: frame.size.width, height: frame.size.height)
                    .rotationEffect(.degrees(frame.angle))
                    .position(frame.center)
                    .onTapGesture(count: 2) {
                        selected = entry.item.id
                        open(entry.item.id)
                    }
                    .onTapGesture {
                        selected = entry.item.id
                    }
                    .gesture(DragGesture(minimumDistance: 2)
                        .onChanged { value in
                            if start == nil {
                                start = entry.placement
                                selected = entry.item.id
                            }
                            guard let start else { return }
                            var placement = start
                            placement.x = (start.x + value.translation.width / geometry.inner.width).clamped(-0.05, 1.05)
                            placement.y = (start.y + value.translation.height / geometry.inner.height).clamped(-0.05, 1.05)
                            board.setPlacement(placement, of: entry.item.id, on: shape)
                        }
                        .onEnded { _ in start = nil })
            }
        }
        .frame(width: size.width, height: size.height)
        .simultaneousGesture(MagnifyGesture()
            .onChanged { value in
                guard let id = selected, let item = board.item(id) else { return }
                if start == nil { start = board.placement(of: item, on: shape) }
                guard let start else { return }
                var placement = start
                placement.scale = (start.scale * value.magnification).clamped(0.35, 2.6)
                board.setPlacement(placement, of: id, on: shape)
            }
            .onEnded { _ in start = nil })
        .simultaneousGesture(RotateGesture()
            .onChanged { value in
                guard let id = selected, let item = board.item(id) else { return }
                if start == nil { start = board.placement(of: item, on: shape) }
                guard let start else { return }
                var placement = start
                placement.angle = start.angle + value.rotation.degrees
                board.setPlacement(placement, of: id, on: shape)
            }
            .onEnded { _ in start = nil })
    }

    private func placementBinding(_ id: UUID) -> Binding<BoardPlacement> {
        Binding {
            board.item(id).map { board.placement(of: $0, on: shape) } ?? BoardPlacement(x: 0.5, y: 0.5, angle: 0, z: 0)
        } set: { placement in
            board.setPlacement(placement, of: id, on: shape)
        }
    }

    // MARK: Controls

    private var toolbar: some View {
        HStack(spacing: 0) {
            toolButton("Edit", "pencil") { if let selected { open(selected) } }
            toolButton("To Front", "square.3.layers.3d.top.filled") {
                if let selected { board.bringToFront(selected, on: shape) }
            }
            toolButton("To Back", "square.3.layers.3d.bottom.filled") {
                if let selected { board.sendToBack(selected, on: shape) }
            }
            Menu {
                ForEach(BoardAttachment.allCases) { attachment in
                    Button(attachment.title) {
                        if let selected, let index = board.items.firstIndex(where: { $0.id == selected }) {
                            board.items[index].attachment = attachment
                        }
                    }
                }
            } label: {
                toolLabel("Pin", "pin")
            }
            .disabled(selected == nil)
            toolButton("Remove", "trash") {
                if let selected { board.remove(selected) }
                selected = nil
            }
        }
        .disabled(selected == nil)
        .padding(.horizontal)
    }

    private func toolButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolLabel(title, symbol) }
            .disabled(selected == nil)
    }

    private func toolLabel(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.title3)
            Text(title).font(.caption2)
        }
        .frame(maxWidth: .infinity)
    }

    private var addMenu: some View {
        Menu {
            Section("Photos") {
                ForEach([BoardItem.Kind.instant, .print, .strip]) { kind in
                    Button {
                        picking = .new(kind)
                        showPicker = true
                    } label: {
                        Label(kind.title, systemImage: kind.symbol)
                    }
                }
            }
            Section("Paper") {
                ForEach([BoardItem.Kind.note, .drawing, .card, .swatch, .ticket]) { kind in
                    Button {
                        add(newPaper(kind))
                    } label: {
                        Label(kind.title, systemImage: kind.symbol)
                    }
                }
            }
            Menu {
                ForEach(BoardDecorations.all) { entry in
                    Button(entry.title) {
                        var item = BoardItem(kind: .decoration)
                        item.decoration = entry.id
                        add(item)
                    }
                }
                Button {
                    picking = .cutout
                    showPicker = true
                } label: {
                    Label("Your Own Sticker…", systemImage: "scissors")
                }
            } label: {
                Label("Decoration", systemImage: "sparkles")
            }
        } label: {
            Image(systemName: "plus")
        }
    }

    private func newPaper(_ kind: BoardItem.Kind) -> BoardItem {
        var item = BoardItem(kind: kind)
        switch kind {
        case .drawing:
            item.paper = .white
        case .note:
            item.text = "note to self"
            item.style = [PaperTemplate.sticky, .card, .kraft, .index].randomElement()?.rawValue
        case .card:
            item.text = "write something here"
            item.hand = .typewriter
        case .swatch:
            item.text = "New Arrival"
            item.rgb = [Double.random(in: 0.4...0.95), Double.random(in: 0.4...0.95), Double.random(in: 0.4...0.95)]
        case .ticket:
            item.text = "Live Show\nSat 8 PM\nRow F Seat 12"
        default:
            break
        }
        return item
    }

    private func add(_ item: BoardItem) {
        board.add(item)
        selected = item.id
        if item.kind == .drawing {
            drawingIsNew = true
            drawing = item.id
        } else if item.kind.takesText {
            editing = item.id
        }
    }

    /// Opens the editor that suits the item: the drawing canvas or the item's settings.
    private func open(_ id: UUID) {
        if board.item(id)?.kind == .drawing {
            drawingIsNew = false
            drawing = id
        } else {
            editing = id
        }
    }

    /// A link from the widget: add a note or drawing where the board was tapped, or edit
    /// something.
    private func handle(_ request: BoardLink.Request) {
        shape = request.shape
        if let kind = request.add {
            var item = newPaper(kind)
            if kind == .note { item.text = "" }
            board.add(item)
            var placement = board.placement(of: item, on: shape)
            placement.x = request.x
            placement.y = request.y
            board.setPlacement(placement, of: item.id, on: shape)
            board.bringToFront(item.id, on: shape)
            selected = item.id
            if kind == .drawing {
                drawingIsNew = true
                drawing = item.id
            } else {
                editing = item.id
            }
        } else if let id = request.item, board.item(id) != nil {
            selected = id
            open(id)
        }
    }

    private func addPhotos(_ selection: [PhotosPickerItem], for picking: Picking) async {
        var images: [UIImage] = []
        for item in selection {
            // Decoded straight to the size it's saved at (BoardStore.addPhoto keeps 1200 px),
            // so ten photos don't each take ~48 MB while they're added.
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = ImageLoading.decode(data, maxPixelSide: picking.isCutout ? 700 : 1200) {
                images.append(image)
            }
        }
        guard let first = images.first else { return }
        switch picking {
        case .new(let kind):
            var item = BoardItem(kind: kind)
            item.photos = images.compactMap { BoardStore.addPhoto($0, to: board.id) }
            item.portrait = first.size.height > first.size.width
            add(item)
        case .cutout:
            var item = BoardItem(kind: .decoration)
            item.decoration = BoardDecorations.cutout
            item.photos = [BoardStore.addCutout(first, to: board.id)].compactMap { $0 }
            add(item)
        case .replace(let id):
            guard let index = board.items.firstIndex(where: { $0.id == id }) else { return }
            board.items[index].photos = images.compactMap { BoardStore.addPhoto($0, to: board.id) }
            board.items[index].shown = 0
            if board.items[index].kind == .print { board.items[index].portrait = first.size.height > first.size.width }
        }
    }
}

// MARK: - Item editor

struct ItemEditorSheet: View {
    @Binding var item: BoardItem
    @Binding var placement: BoardPlacement
    let shape: BoardShape
    let onReplacePhotos: () -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                words
                if item.kind == .note {
                    Section {
                        Toggle("Checklist", isOn: $item.checklist)
                    } footer: {
                        Text("Each line gets a box. Tap a line in the widget to tick it off.")
                    }
                    Section("Paper") {
                        PaperPicker(item: $item)
                    }
                }
                if item.kind == .note || item.kind == .card {
                    Picker("Writing", selection: $item.hand) {
                        ForEach(NoteHand.allCases) { hand in
                            Text(hand.title).font(hand.font(17)).tag(hand)
                        }
                    }
                }
                if item.kind == .card {
                    Toggle("Ruled Lines", isOn: $item.lined)
                }
                if item.kind == .swatch {
                    ColorPicker("Color", selection: Binding(get: { item.swatchColor }, set: { color in
                        let resolved = UIColor(color)
                        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
                        item.rgb = [Double(r), Double(g), Double(b)]
                    }), supportsOpacity: false)
                }
                if item.kind.takesPhotos {
                    Section {
                        if item.kind == .strip {
                            Toggle("Black and White", isOn: $item.mono)
                        }
                        Button("Choose Different Photos", action: onReplacePhotos)
                    } footer: {
                        if item.kind != .strip && item.photos.count > 1 {
                            Text("This print holds \(item.photos.count) photos. Tap it in the widget when it's on top to see the next one.")
                        }
                    }
                }
                Picker("Held By", selection: $item.attachment) {
                    ForEach(BoardAttachment.allCases) { attachment in
                        Text(attachment.title).tag(attachment)
                    }
                }
                Section("On the \(shape.title) Board") {
                    LabeledContent("Size") {
                        Slider(value: $placement.scale, in: 0.35...2.6)
                    }
                    LabeledContent("Tilt") {
                        Slider(value: $placement.angle, in: -45...45)
                    }
                }
                Section {
                    Button("Remove from Board", role: .destructive, action: onDelete)
                }
            }
            .navigationTitle(item.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var words: some View {
        switch item.kind {
        case .note, .card:
            Section(item.kind == .note ? "Note" : "Words") {
                TextEditor(text: $item.text)
                    .font(item.hand.font(18))
                    .frame(minHeight: 110)
            }
        case .swatch:
            TextField("Color name", text: $item.text)
        case .instant:
            Section {
                TextField("Caption", text: $item.text)
            } footer: {
                Text("Written on the strip under the photo.")
            }
        case .ticket:
            Section("Ticket") {
                TextField("What", text: line(0))
                TextField("When", text: line(1))
                TextField("Where or seat", text: line(2))
            }
        default:
            EmptyView()
        }
    }

    private func line(_ index: Int) -> Binding<String> {
        Binding {
            item.lines[safe: index] ?? ""
        } set: { value in
            var lines = item.lines
            while lines.count <= index { lines.append("") }
            lines[index] = value.replacingOccurrences(of: "\n", with: " ")
            while let last = lines.last, last.isEmpty { lines.removeLast() }
            item.text = lines.joined(separator: "\n")
        }
    }
}

// MARK: - Board settings

struct BoardSettingsSheet: View {
    @Binding var board: Board
    let shape: BoardShape
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $board.name)
                Picker("Board", selection: $board.surface) {
                    ForEach(BoardSurface.allCases) { Text($0.title).tag($0) }
                }
                Picker("Frame", selection: $board.frame) {
                    ForEach(BoardFrame.allCases) { Text($0.title).tag($0) }
                }
                Section {
                    Button("Tidy Up the \(shape.title) Board") {
                        board.arrange(shape, seed: UInt64.random(in: 1...10_000))
                    }
                    Button("Copy This Arrangement to Every Size") {
                        if let layout = board.layouts[shape.rawValue] {
                            for other in BoardShape.allCases where other != shape {
                                board.layouts[other.rawValue] = layout
                            }
                        }
                    }
                } footer: {
                    Text("Each widget size keeps its own arrangement, since what fits a square board may not fit a wide one.")
                }
            }
            .navigationTitle("Board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Real papers (with their own pin or tape) and plain colors, for notes and drawings.
struct PaperPicker: View {
    @Binding var item: BoardItem

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(PaperTemplate.allCases) { template in
                    let chosen = item.style == template.rawValue
                    Group {
                        if let image = UIImage(named: template.imageName) {
                            Image(uiImage: image).resizable().scaledToFit()
                        }
                    }
                    .frame(width: 46, height: 46)
                    .padding(3)
                    .background(RoundedRectangle(cornerRadius: 10).fill(chosen ? Color.accentColor.opacity(0.18) : .clear))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(chosen ? Color.accentColor : .clear, lineWidth: 2))
                    .accessibilityLabel(template.title)
                    .onTapGesture {
                        item.style = template.rawValue
                        item.attachment = .none
                    }
                }
                ForEach(NotePaper.allCases) { paper in
                    let chosen = item.style == nil && item.paper == paper
                    Circle()
                        .fill(paper.color)
                        .overlay(Circle().stroke(chosen ? Color.accentColor : Color.black.opacity(0.15), lineWidth: chosen ? 3 : 1))
                        .frame(width: 34, height: 34)
                        .accessibilityLabel(paper.title)
                        .onTapGesture {
                            item.style = nil
                            item.paper = paper
                        }
                }
            }
            .padding(.vertical, 4)
        }
    }
}
