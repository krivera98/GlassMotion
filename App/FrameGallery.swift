import SwiftUI

/// Shows every widget frame with one of the user's pictures, at the small and medium
/// widget sizes, so they can pick one before editing the widget.
struct FrameGallery: View {
    let items: [MediaItem]
    @State private var selected: MediaItem?
    @State private var frames: [UIImage] = []
    @State private var backdrop: FrameBackdrop = .dark

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if items.count > 1 {
                    Picker("Picture", selection: $selected) {
                        ForEach(items) { item in
                            Text(item.name).tag(Optional(item))
                        }
                    }
                }
                Picker("Background", selection: $backdrop) {
                    Text("Dark").tag(FrameBackdrop.dark)
                    Text("Light").tag(FrameBackdrop.light)
                    Text("Cork").tag(FrameBackdrop.cork)
                }
                .pickerStyle(.segmented)

                ForEach(PhotoFrameStyle.allCases.filter { $0 != .plain }) { style in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(style.title).font(.headline)
                        HStack(alignment: .top, spacing: 12) {
                            preview(style, size: CGSize(width: 170, height: 170), scale: 0.62)
                            preview(style, size: CGSize(width: 364, height: 170), scale: 0.62)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("To use one").font(.headline)
                    Text("Touch and hold the GlassMotion widget, choose Edit Widget, then pick a Frame, Colors, Font and a Background. Frames with more than one photo can show a Second and Third Photo.")
                    Text("For a see-through background, use the Clear or Tinted Home Screen (touch and hold the Home Screen, Edit, Customize). iOS then removes the widget's background and the frame sits right on your wallpaper's glass.")
                        .foregroundStyle(.secondary)
                }
                .font(.footnote)
            }
            .padding()
        }
        .navigationTitle("Frames")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if selected == nil { selected = items.first } }
        .onChange(of: selected, initial: true) { _, item in
            frames = item.map { MediaStore.loadFrames(for: $0, maxPixelSide: 700) } ?? []
        }
    }

    private var aspect: CGFloat {
        guard let item = selected, item.pixelHeight > 0 else { return 1 }
        return CGFloat(item.pixelWidth) / CGFloat(item.pixelHeight)
    }

    private func preview(_ style: PhotoFrameStyle, size: CGSize, scale: CGFloat) -> some View {
        ZStack {
            backdrop.view
            PhotoFrameView(style: style, photoAspect: aspect, stills: frames) { cell in
                still(cell: cell, of: style.cellCount(for: size))
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
    }

    @ViewBuilder
    private func still(cell: Int, of count: Int) -> some View {
        if frames.isEmpty {
            LinearGradient(colors: [.purple, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Image(uiImage: frames[min(frames.count - 1, frames.count * cell / max(1, count))])
                .resizable()
                .scaledToFill()
        }
    }
}
