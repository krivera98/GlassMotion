import SwiftUI
import WidgetKit

/// Sky tab > Map Widget: pick the widget's style and labels with a live preview, save them
/// for the Sky Above You widget, and see how to put it on the Home Screen (iOS doesn't let
/// apps add widgets themselves).
struct SkyWidgetDesigner: View {
    let observer: Observer
    let satellites: [TLE]

    enum Size: String, CaseIterable, Identifiable {
        case small = "Small", medium = "Medium", large = "Large"
        var id: String { rawValue }

        /// Widget size in points on a typical iPhone.
        var dimensions: CGSize {
            switch self {
            case .small: return CGSize(width: 170, height: 170)
            case .medium: return CGSize(width: 364, height: 170)
            case .large: return CGSize(width: 364, height: 382)
            }
        }
    }

    @State private var settings = SkyWidgetSettings.load()
    @State private var size: Size = .large
    @State private var saved = false
    @State private var scene: SkyScene?

    var body: some View {
        Form {
            Section {
                preview
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                Picker("Size", selection: $size) {
                    ForEach(Size.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(settings.glass
                     ? "Glass shows on a Clear or Tinted Home Screen (Edit > Customize), tinted to match it. On the Default Home Screen it shows on soft gray."
                     : "Color keeps the map's colors, also on a Clear or Tinted Home Screen.")
            }

            Section("Look") {
                Picker("Style", selection: $settings.glass) {
                    Text("Color").tag(false)
                    Text("Glass").tag(true)
                }
                .pickerStyle(.segmented)
                Toggle("Labels", isOn: $settings.showLabels)
            }

            Section {
                Button {
                    settings.save()
                    WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget")
                    withAnimation { saved = true }
                } label: {
                    Label(saved ? "Saved" : "Save for the Widget",
                          systemImage: saved ? "checkmark.circle.fill" : "square.and.arrow.down")
                }
            } footer: {
                Text("Widgets already on your Home Screen update right away, unless you picked a different style for them in Edit Widget.")
            }

            Section("Add it to your Home Screen") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("1. Touch and hold an empty spot on the Home Screen until the apps jiggle.")
                    Text("2. Tap Edit, then Add Widget.")
                    Text("3. Search for GlassMotion.")
                    Text("4. Pick the size you previewed and tap Add Widget. Then touch and hold it, choose Edit Widget and set Show to Sky Map.")
                    Text("Not listed? Restart your iPhone once. iOS keeps an old list of an app's widgets after a sideloaded update.")
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
                .font(.subheadline)
            }
        }
        .navigationTitle("Map Widget")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: settings) { _, _ in saved = false }
        .task {
            scene = SkyScene.make(date: Date(), observer: observer, satellites: satellites)
        }
    }

    /// The widget as it would look, on a stand-in wallpaper.
    private var preview: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.95, green: 0.42, blue: 0.25),
                                    Color(red: 0.25, green: 0.10, blue: 0.20),
                                    Color(red: 0.05, green: 0.05, blue: 0.10)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            if let scene {
                let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                ZStack {
                    if settings.glass {
                        shape.fill(.ultraThinMaterial)
                        SkyMapImage(scene: scene, showLabels: settings.showLabels && size != .small, glass: true)
                            .grayscale(1)
                            .brightness(0.25)
                            .opacity(0.9)
                    } else {
                        SkyMapImage(scene: scene, showLabels: settings.showLabels && size != .small)
                    }
                }
                .frame(width: size.dimensions.width * scale, height: size.dimensions.height * scale)
                .clipShape(shape)
                .overlay(shape.stroke(.white.opacity(0.25), lineWidth: 0.8))
                .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            } else {
                ProgressView()
            }
        }
        .frame(height: 300)
        .animation(.easeInOut(duration: 0.25), value: size)
    }

    /// Shrinks the large and medium sizes to fit the preview area.
    private var scale: CGFloat {
        min(1, 270 / size.dimensions.height, 330 / size.dimensions.width)
    }
}
