import PencilKit
import SwiftUI

/// Draw on a square of note paper for the board, with a finger or an Apple Pencil. The
/// strokes are kept, so the drawing can be changed later; the board shows a picture of them.
struct DrawingEditorSheet: View {
    @Binding var item: BoardItem
    let boardID: UUID
    /// Called when the sheet closes: true if the drawing was saved.
    let onFinish: (Bool) -> Void

    @State private var drawing = PKDrawing()
    @State private var side: CGFloat = 300
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                GeometryReader { proxy in
                    let square = min(proxy.size.width, proxy.size.height)
                    DrawingCanvas(drawing: $drawing)
                        .background(item.paper.color)
                        .frame(width: square, height: square)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .onAppear { side = square }
                        .onChange(of: square) { _, value in side = value }
                }
                .padding(.horizontal)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(NotePaper.allCases) { paper in
                            Circle()
                                .fill(paper.color)
                                .overlay(Circle().stroke(item.paper == paper ? Color.accentColor : Color.black.opacity(0.15),
                                                         lineWidth: item.paper == paper ? 3 : 1))
                                .frame(width: 32, height: 32)
                                .onTapGesture { item.paper = paper }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 4)
                }

                Picker("Held By", selection: $item.attachment) {
                    ForEach(BoardAttachment.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
            }
            .padding(.vertical)
            .navigationTitle("Drawing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onFinish(false) }
                }
                ToolbarItem(placement: .principal) {
                    Button {
                        drawing = PKDrawing()
                    } label: {
                        Label("Clear", systemImage: "eraser")
                    }
                    .disabled(drawing.strokes.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save)
                }
            }
        }
        .interactiveDismissDisabled()
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let name = item.photos[safe: 1], let data = BoardStore.fileData(name, board: boardID),
           let saved = try? PKDrawing(data: data) {
            drawing = saved
        }
    }

    private func save() {
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        // Drawn light, so pencil colors stay as chosen whatever the phone's appearance.
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = drawing.image(from: bounds, scale: max(1, 600 / side))
        }
        var files: [String] = []
        if let picture = BoardStore.addCutout(image, to: boardID) { files.append(picture) }
        if let strokes = BoardStore.addFile(drawing.dataRepresentation(), extension: "drawing", to: boardID) {
            files.append(strokes)
        }
        item.photos = files
        item.shown = 0
        onFinish(true)
    }
}

/// PencilKit's canvas, with its tool picker, drawing with a finger too.
struct DrawingCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawing = drawing
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.tool = PKInkingTool(.pen, color: .black, width: 4)
        canvas.delegate = context.coordinator
        context.coordinator.picker.setVisible(true, forFirstResponder: canvas)
        context.coordinator.picker.addObserver(canvas)
        context.coordinator.picker.overrideUserInterfaceStyle = .light
        DispatchQueue.main.async { canvas.becomeFirstResponder() }
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        if canvas.drawing != drawing { canvas.drawing = drawing }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let parent: DrawingCanvas
        let picker = PKToolPicker()

        init(_ parent: DrawingCanvas) { self.parent = parent }

        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            if parent.drawing != canvas.drawing { parent.drawing = canvas.drawing }
        }
    }
}
