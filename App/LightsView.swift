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
    @State private var showHomeSteps = false
    @State private var token = ""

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
            .sheet(isPresented: $showHomeSteps) { HomeAssistantSteps() }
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
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: Connecting

    private var hubBinding: Binding<LightHub> {
        Binding {
            panel.activeHub
        } set: { hub in
            guard hub != panel.activeHub else { return }
            // The other hub's bulbs have other ids: keep the switches and labels, pick bulbs again.
            panel.hub = hub
            panel.devices = []
            panel.states = [:]
            panel.codes = [:]
            for index in panel.switches.indices { panel.switches[index].deviceID = nil }
            message = nil
            save()
        }
    }

    @ViewBuilder
    private var connectSection: some View {
        Section {
            Picker("Bulbs run by", selection: hubBinding) {
                ForEach(LightHub.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        } footer: {
            Text(panel.activeHub == .homeAssistant
                 ? "Your own Home Assistant server: bulbs flashed with OpenBeken or Tasmota, with no cloud or subscription."
                 : "Tuya's cloud, for bulbs still on their factory software.")
        }
        if panel.activeHub == .homeAssistant {
            homeAssistantSection
        } else {
            tuyaSection
        }
    }

    private var homeAssistantSection: some View {
        Section {
            Button {
                showHomeSteps = true
            } label: {
                Label("Setting up the server and bulbs", systemImage: "questionmark.circle")
            }
            TextField("Address, e.g. http://192.168.1.20:8123", text: Binding {
                panel.homeAssistantURL ?? ""
            } set: {
                panel.homeAssistantURL = $0
            })
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.body.monospaced())
            SecureField(panel.isConnected ? "Access token (saved)" : "Long-lived access token", text: $token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.body.monospaced())
            Button(panel.isConnected ? "Reconnect" : "Connect") {
                Task { await connect() }
            }
            .disabled((panel.homeAssistantURL ?? "").isEmpty || (token.isEmpty && !panel.isConnected))
            if panel.isConnected {
                Button("Disconnect", role: .destructive) {
                    SharedSecrets.set(nil, for: LightStore.homeAssistantKey)
                    panel.devices = []
                    panel.states = [:]
                    save()
                    message = "Disconnected. The switches and their labels are kept."
                }
            }
        } header: {
            Text("Home Assistant")
        } footer: {
            Text("Make the token in Home Assistant: your profile › Security › Long-lived access tokens. It's kept in the Keychain, shared only with the widget. Away from home, the widget reaches the server through Tailscale.")
        }
    }

    private var tuyaSection: some View {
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
        if panel.activeHub == .homeAssistant {
            if !token.isEmpty {
                SharedSecrets.set(token, for: LightStore.homeAssistantKey)
                token = ""
            }
        } else if !secret.isEmpty {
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
            let devices = try await panel.client().devices()
            panel.devices = devices
            if panel.switches.isEmpty {
                // Start with a switch for each light found.
                let lights = devices.filter { ["light", "dj", "dd", "xdd", "fwd", "dc", "tgq", "tgkg", "kg", "cz", "pc"].contains($0.category) }
                panel.switches = (lights.isEmpty ? devices : lights).prefix(12).map {
                    LightSwitch(deviceID: $0.id, label: Self.shortLabel($0.name))
                }
            }
            panel.lastError = nil
            save()
            panel = await LightStore.refreshStates()
            message = devices.isEmpty
                ? (panel.activeHub == .homeAssistant
                    ? "Connected, but Home Assistant has no lights or switches yet. Add the bulbs there first (see Setting up)."
                    : "Connected, but no bulbs came back. Check that your Smart Life account is linked to the project (step 4) and the data center matches.")
                : "Found \(devices.count) device\(devices.count == 1 ? "" : "s")."
        } catch {
            message = error.localizedDescription
        }
    }

    private func save() {
        var latest = LightStore.load()
        latest.hub = panel.hub
        latest.homeAssistantURL = panel.homeAssistantURL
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

/// The short version of docs/home-assistant.md in the GlassMotion repository.
private struct HomeAssistantSteps: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                step(1, "Run Home Assistant on your server",
                     "The homeserver folder in the GlassMotion repository has a Docker Compose file that runs Home Assistant and Mosquitto (the MQTT broker the bulbs talk to). Copy it to the server, make the MQTT user (see docs/home-assistant.md) and run docker compose up -d. Open http://your-server:8123 and make your account.")
                step(2, "Flash the bulbs",
                     "With tuya-cloudcutter on a Linux machine with Wi-Fi (the server works if it has Wi-Fi), put each bulb in pairing mode (switch it off and on 3 times) and flash OpenBeken. Check your bulb model in cloudcutter's device list first: newer firmware may need the bulb opened.")
                step(3, "Put the bulbs on your Wi-Fi",
                     "Each flashed bulb opens its own Wi-Fi network (OpenBeken_...). Join it, open 192.168.4.1, and enter your Wi-Fi. Then in its Config › MQTT, enter the server's address, port 1883 and the MQTT user, and turn on Home Assistant Discovery.")
                step(4, "Add MQTT in Home Assistant",
                     "Settings › Devices & Services › Add Integration › MQTT, broker: localhost, port 1883, with the same user. The bulbs appear as lights. Rename them there.")
                step(5, "Connect GlassMotion",
                     "In Home Assistant, open your profile › Security › Long-lived access tokens › Create. Paste it here with the server's address and tap Connect.")
                step(6, "Away from home (optional)",
                     "Install Tailscale on the server and the iPhone, and use the server's Tailscale address (100.x.x.x:8123) here instead. Free, and nothing is opened to the internet.")
            }
            .navigationTitle("Home Assistant")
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
