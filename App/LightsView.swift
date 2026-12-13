import SwiftUI
import WidgetKit

/// The Lights tab: connect the Tuya cloud (which Merkury / Geeni / Smart Life bulbs use),
/// then line up the switches the widget shows and write their labels.
struct LightsView: View {
    @State private var panel = LightStore.load()
    @State private var secret = ""
    @State private var busy = false
    @State private var message: String?
    @State private var showSteps = false

    var body: some View {
        NavigationStack {
            Form {
                if !panel.switches.isEmpty || panel.isConnected {
                    Section {
                        LightPanelView(size: CGSize(width: 330, height: 154),
                                       switches: preview)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .frame(maxWidth: .infinity)
                            .listRowBackground(Color.clear)
                    }
                }
                if panel.isConnected {
                    switchesSection
                }
                connectSection
                if let message {
                    Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Lights")
            .disabled(busy)
            .overlay { if busy { ProgressView() } }
            .sheet(isPresented: $showSteps) { TuyaSteps() }
            .task {
                if panel.isConnected {
                    panel = await LightStore.refreshStates()
                }
            }
        }
    }

    private var preview: [(label: String, on: Bool)] {
        (0..<3).map { index in
            guard index < panel.switches.count else { return ("", false) }
            let item = panel.switches[index]
            return (item.label, item.deviceID.map { panel.states[$0] ?? false } ?? false)
        }
    }

    // MARK: Switches

    private var switchesSection: some View {
        Section {
            ForEach($panel.switches) { $item in
                SwitchRow(item: $item, panel: panel) {
                    toggle(item)
                }
            }
            .onDelete { panel.switches.remove(atOffsets: $0); save() }
            .onMove { panel.switches.move(fromOffsets: $0, toOffset: $1); save() }
            if panel.switches.count < 12 {
                Button {
                    let next = panel.devices.first { device in !panel.switches.contains { $0.deviceID == device.id } }
                    panel.switches.append(LightSwitch(deviceID: next?.id, label: next.map { Self.shortLabel($0.name) } ?? ""))
                    save()
                } label: {
                    Label("Add a Switch", systemImage: "plus")
                }
            }
            Button("Look for Bulbs Again") { Task { await fetchDevices() } }
        } header: {
            switchesHeader("Switches")
        } footer: {
            Text("The small widget shows the first switch, the medium three, the large six and the extra large nine. Pick another First Switch in Edit Widget to start further down the list. Drag to reorder.")
        }
        .onChange(of: panel.switches) { save() }
    }

    private func switchesHeader(_ text: String) -> some View {
        HStack {
            Text(text)
            Spacer()
            EditButton().font(.caption)
        }
    }

    /// Something short enough for a scrap of tape.
    static func shortLabel(_ name: String) -> String {
        String(name.prefix(14))
    }

    private func toggle(_ item: LightSwitch) {
        Task {
            await LightStore.toggle(item.id)
            panel = LightStore.load()
            message = panel.lastError
            WidgetCenter.shared.reloadTimelines(ofKind: "GlassMotionWidget")
        }
    }

    // MARK: Connecting

    private var connectSection: some View {
        Section {
            Button {
                showSteps = true
            } label: {
                Label("How to get these (5 minutes, once)", systemImage: "questionmark.circle")
            }
            TextField("Access ID / Client ID", text: $panel.accessID)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
            SecureField(panel.isConnected ? "Access Secret (saved)" : "Access Secret / Client Secret", text: $secret)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
            Picker("Data Center", selection: $panel.region) {
                ForEach(TuyaRegion.allCases) { Text($0.title).tag($0) }
            }
            Button(panel.isConnected ? "Reconnect" : "Connect") {
                Task { await connect() }
            }
            .disabled(panel.accessID.isEmpty || (secret.isEmpty && !panel.isConnected))
            if panel.isConnected {
                Button("Disconnect", role: .destructive) {
                    SharedSecrets.set(nil, for: LightStore.secretKey)
                    panel.devices = []
                    panel.states = [:]
                    save()
                    message = "Disconnected. The switches and their labels are kept."
                }
            }
        } header: {
            Text("Merkury bulbs (Geeni / Smart Life)")
        } footer: {
            Text("Merkury bulbs are run by Tuya's cloud. GlassMotion talks to it with your own free Tuya developer project. The secret is kept in the Keychain, shared only with the widget.")
        }
    }

    private func connect() async {
        busy = true
        defer { busy = false }
        if !secret.isEmpty {
            SharedSecrets.set(secret, for: LightStore.secretKey)
            secret = ""
        }
        save()
        await fetchDevices()
    }

    private func fetchDevices() async {
        busy = true
        defer { busy = false }
        do {
            let client = try TuyaClient(panel: panel)
            let devices = try await client.devices()
            panel.devices = devices
            if panel.switches.isEmpty {
                // Start with a switch for each light found.
                let lights = devices.filter { ["dj", "dd", "xdd", "fwd", "dc", "tgq", "tgkg", "kg", "cz", "pc"].contains($0.category) }
                panel.switches = (lights.isEmpty ? devices : lights).prefix(12).map {
                    LightSwitch(deviceID: $0.id, label: Self.shortLabel($0.name))
                }
            }
            panel.lastError = nil
            save()
            panel = await LightStore.refreshStates()
            message = devices.isEmpty
                ? "Connected, but no bulbs came back. Check that your Smart Life account is linked to the project (step 4) and the data center matches."
                : "Found \(devices.count) device\(devices.count == 1 ? "" : "s")."
        } catch {
            message = error.localizedDescription
        }
    }

    private func save() {
        var latest = LightStore.load()
        latest.accessID = panel.accessID
        latest.region = panel.region
        latest.switches = panel.switches
        latest.devices = panel.devices
        latest.states.merge(panel.states) { _, new in new }
        latest.codes.merge(panel.codes) { _, new in new }
        latest.lastError = panel.lastError
        LightStore.save(latest)
    }
}

/// One switch: its handwritten label, which bulb it works, and a test flip.
private struct SwitchRow: View {
    @Binding var item: LightSwitch
    let panel: LightPanel
    let flip: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Label", text: $item.label)
                    .font(NoteHand.marker.font(22))
                    .foregroundStyle(Color(red: 0.12, green: 0.12, blue: 0.2))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                    .background(Color(red: 0.95, green: 0.91, blue: 0.8), in: RoundedRectangle(cornerRadius: 2))
                    .rotationEffect(.degrees(-1))
                Spacer(minLength: 12)
                if let device = item.deviceID {
                    let on = panel.states[device] ?? false
                    Button(action: flip) {
                        Image(systemName: on ? "lightbulb.fill" : "lightbulb")
                            .font(.title2)
                            .foregroundStyle(on ? .yellow : .secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            Picker("Bulb", selection: $item.deviceID) {
                Text("None").tag(String?.none)
                ForEach(panel.devices) { device in
                    Text(device.online ? device.name : "\(device.name) (offline)").tag(Optional(device.id))
                }
            }
            .font(.subheadline)
        }
        .padding(.vertical, 4)
    }
}

/// Setting up the Tuya cloud project, which Merkury bulbs need.
private struct TuyaSteps: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                step(1, "Move your bulbs to Smart Life",
                     "Install the free Smart Life app and add your Merkury bulbs to it (they're Tuya bulbs, so they pair just like in Geeni). Geeni accounts can't be linked to Tuya's developer cloud; Smart Life accounts can.")
                step(2, "Make a Tuya developer account",
                     "On iot.tuya.com, sign up for free. Pick any country; it doesn't have to match.")
                step(3, "Create a cloud project",
                     "Cloud › Development › Create Cloud Project. Industry: Smart Home. Development Method: Smart Home. Data Center: the one for where you live (for the US, Western America). Keep the services it suggests.")
                step(4, "Link Smart Life",
                     "In the project, open Devices › Link App Account › Add App Account, and scan the QR code from Smart Life (Me › the scan button at the top). Your bulbs show up in the list.")
                step(5, "Copy the keys",
                     "On the project's Overview page, copy the Access ID/Client ID and Access Secret/Client Secret into GlassMotion, pick the same data center, and tap Connect.")
                Section {
                    Text("Tuya's free trial covers this for a month and can be extended from the console (Cloud › Cloud Services) for free, every six months. If the widget says the token or permission is wrong, the trial may have run out.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Connect Merkury Bulbs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func step(_ number: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .frame(width: 28, height: 28)
                .background(Color.accentColor.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
