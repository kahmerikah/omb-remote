import SwiftUI

// MARK: - Devices

struct DevicesScreen: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var link: Link
    let openRemote: (String) -> Void
    @State private var showNetwork = false
    @State private var scanResult: Bool?

    init(store: HomeStore, openRemote: @escaping (String) -> Void) {
        self.store = store
        self._link = ObservedObject(wrappedValue: store.link)
        self.openRemote = openRemote
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .top) {
                    ScreenHeadline(text: headline, detail: "\(store.onlineCount) of \(store.devices.count) devices online")
                    Button { Task { scanResult = await store.scan() } } label: {
                        Label(store.scanning ? "Scanning" : "Scan", systemImage: Icon.scan)
                            .font(TypeScale.caption)
                    }
                    .buttonStyle(.borderless).tint(Palette.accent).disabled(store.scanning)
                    .accessibilityHint("Looks for new devices on your home network")
                }

                if let e = link.error, store.devices.isEmpty {
                    EmptyState(icon: "wifi.exclamationmark", title: "Can't load your devices", message: e.message,
                               actionTitle: "Try again") { Task { await store.refresh() } }
                } else if store.devices.isEmpty && (link.isLoading || link.updatedAt == nil) {
                    SkeletonRows()
                } else if store.devices.isEmpty {
                    EmptyState(icon: Icon.devices, title: "No devices yet",
                               message: "Scan your network to find lights and TVs.",
                               actionTitle: "Scan now") { Task { scanResult = await store.scan() } }
                } else {
                    if !store.climates.isEmpty {
                        group("Climate") {
                            ForEach(store.climates) { d in ThermostatRow(store: store, device: d) }
                        }
                    }
                    if !store.lights.isEmpty {
                        group("Lights") {
                            ForEach(Array(store.lights.enumerated()), id: \.element.id) { i, d in LightRow(store: store, device: d).stagger(i) }
                        }
                    }
                    if !store.screens.isEmpty {
                        group("TVs") {
                            ForEach(store.screens) { d in ScreenRow(store: store, device: d, open: { openRemote(d.id) }) }
                        }
                    }
                    if !store.others.isEmpty {
                        DisclosureGroup(isExpanded: $showNetwork.animation(Motion.enter)) {
                            VStack(spacing: Space.s) {
                                ForEach(store.others) { d in NetworkRow(store: store, device: d) }
                            }
                            .padding(.top, Space.s)
                        } label: {
                            Text(store.others.count == 1 ? "1 other device on the network" : "\(store.others.count) other devices on the network")
                                .font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
                        }
                        .tint(Palette.faint)
                    }
                }
            }
        }
        .refreshable { await store.refresh() }
    }

    private var headline: String {
        let on = store.lightsOn
        if store.lights.isEmpty { return "\(store.screens.count) TVs ready" }
        return on == 0 ? "All lights off" : "\(on) light\(on == 1 ? "" : "s") on"
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).font(TypeScale.caption).foregroundColor(Palette.faint)
            content()
        }
    }
}

/// Reports a command's result on the row itself: spinner while sending, a red edge on failure.
struct CommandFeedback: ViewModifier {
    let pending: Bool
    let failed: Bool
    let shake: CGFloat
    func body(content: Content) -> some View {
        content
            .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                .stroke(failed ? Palette.danger : Color.clear, lineWidth: 1.5))
            .modifier(Shake(animatableData: shake))
    }
}

/// Press and hold a device to rename it.
struct Renamable: ViewModifier {
    @ObservedObject var store: HomeStore
    let device: Device
    @State private var asking = false
    @State private var name = ""
    @State private var failed = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button { name = device.name; asking = true } label: { Label("Rename", systemImage: "pencil") }
            }
            .accessibilityAction(named: "Rename") { name = device.name; asking = true }
            .alert("Rename device", isPresented: $asking) {
                TextField(device.name, text: $name)
                Button("Save") { Task { failed = !(await store.rename(device, to: name)) } }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Couldn't save that name", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }
}

/// A thermostat: the room temperature large, the set point with − and +, and its modes.
struct ThermostatRow: View {
    @ObservedObject var store: HomeStore
    let device: Device
    @State private var failed = false
    @State private var shake: CGFloat = 0
    @State private var note: String?

    private var st: DeviceState { device.state }
    private var fahrenheit: Bool { (st.units ?? "F").uppercased() != "C" }
    private func value(_ t: DeviceState.Temp?) -> Double? { fahrenheit ? t?.f : t?.c }
    private var unit: String { fahrenheit ? "°F" : "°C" }

    var body: some View {
        let pending = store.pending.contains(device.id)
        let mode = st.mode ?? "off"
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name).font(TypeScale.title).foregroundColor(Palette.text).lineLimit(1)
                    Text(statusLine).font(TypeScale.caption).foregroundColor(actionColor).monospacedDigit()
                }
                Spacer()
                if pending { ProgressView().tint(Palette.textDim).scaleEffect(0.8) }
                Text(value(st.temperature).map { "\(Int($0.rounded()))°" } ?? "--")
                    .font(.system(size: 44, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundColor(Palette.text)
                    .accessibilityLabel(value(st.temperature).map { "Room \(Int($0.rounded())) degrees" } ?? "Room temperature unknown")
            }

            HStack(spacing: Space.m) {
                stepButton("minus", "Lower the set point", -1)
                VStack(spacing: 0) {
                    Text("Set to").font(.system(.caption2, weight: .semibold)).foregroundColor(Palette.faint)
                    Text(mode == "off" ? "Off" : (value(st.target).map { "\(Int($0.rounded()))\(unit)" } ?? "--"))
                        .font(.system(.title2, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundColor(mode == "heat" ? Palette.now : mode == "cool" ? Palette.Block.calendar : Palette.textDim)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                stepButton("plus", "Raise the set point", 1)
            }
            .disabled(!device.online || pending || mode == "off")

            HStack(spacing: Space.s) {
                ForEach(st.modes ?? ["off", "heat", "cool"], id: \.self) { m in
                    Button { setMode(m) } label: {
                        Label(m.capitalized, systemImage: m == "heat" ? "flame" : m == "cool" ? "snowflake" : m == "off" ? Icon.power : "thermometer")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundColor(m == mode ? Palette.shell : Palette.text)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(m == mode ? modeColor(m) : Palette.key))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(m == mode ? .isSelected : [])
                }
            }
            .disabled(!device.online || pending)

            if let note { Text(note).font(TypeScale.caption).foregroundColor(Palette.gold).fixedSize(horizontal: false, vertical: true) }
        }
        .row(highlighted: true)
        .modifier(CommandFeedback(pending: pending, failed: failed, shake: shake))
        .modifier(Renamable(store: store, device: device))
        .contextMenu {
            Button { Task { _ = await store.climate(device, "refresh", "") } } label: { Label("Read it again", systemImage: Icon.sync) }
        }
    }

    private var statusLine: String {
        var parts: [String] = []
        if !device.online { parts.append("Offline") }
        switch st.action { case "heating": parts.append("Heating"); case "cooling": parts.append("Cooling"); default: parts.append("Idle") }
        if let h = st.humidity { parts.append("\(h)% humidity") }
        return parts.joined(separator: " · ")
    }

    private var actionColor: Color {
        switch st.action { case "heating": return Palette.now; case "cooling": return Palette.Block.calendar; default: return Palette.faint }
    }

    private func modeColor(_ m: String) -> Color {
        m == "heat" ? Palette.now : m == "cool" ? Palette.Block.calendar : Palette.accent
    }

    private func stepButton(_ icon: String, _ label: String, _ by: Double) -> some View {
        Button { step(by) } label: {
            Image(systemName: icon).font(.system(.title3, weight: .bold)).foregroundColor(Palette.text)
                .frame(width: 52, height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.key))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private func step(_ by: Double) {
        guard let cur = value(st.target) else { return }
        var next = fahrenheit ? cur.rounded() + by : (cur * 2).rounded() / 2 + by * 0.5
        if let lo = value(st.range?.min) { next = max(next, lo.rounded(.up)) }
        if let hi = value(st.range?.max) { next = min(next, hi.rounded(.down)) }
        run("target", fahrenheit ? String(Int(next)) : String(next))
    }

    private func setMode(_ m: String) {
        guard m != st.mode else { return }
        run("mode", m)
    }

    private func run(_ what: String, _ value: String) {
        Haptics.tap()
        failed = false; note = nil
        Task {
            let r = await store.climate(device, what, value)
            if !r.ok { failed = true; note = r.error ?? "The thermostat didn't take that. Try again." }
        }
    }
}

struct LightRow: View {
    @ObservedObject var store: HomeStore
    let device: Device
    @State private var failed = false
    @State private var shake: CGFloat = 0

    var body: some View {
        let pending = store.pending.contains(device.id)
        HStack(spacing: Space.m) {
            Image(systemName: device.isOn ? "lightbulb.fill" : Icon.light)
                .font(.system(.body, weight: .medium))
                .foregroundColor(device.isOn ? Palette.gold : Palette.faint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name).font(TypeScale.title).foregroundColor(Palette.text).lineLimit(1)
                if !device.online { Text("Offline").font(TypeScale.caption).foregroundColor(Palette.faint) }
            }
            Spacer()
            if pending { ProgressView().tint(Palette.textDim).scaleEffect(0.8) }
            Toggle("", isOn: Binding(get: { device.isOn }, set: { on in send(on) }))
                .labelsHidden().tint(Palette.accent)
                .disabled(!device.online || pending)
                .accessibilityLabel(device.name)
        }
        .row(highlighted: device.isOn)
        .modifier(CommandFeedback(pending: pending, failed: failed, shake: shake))
        .modifier(Renamable(store: store, device: device))
    }

    private func send(_ on: Bool) {
        Haptics.tap()
        failed = false
        Task {
            let ok = await store.setPower(device, on: on)
            if !ok {
                failed = true
            }
        }
    }
}

struct ScreenRow: View {
    @ObservedObject var store: HomeStore
    let device: Device
    let open: () -> Void
    @State private var failed = false
    @State private var shake: CGFloat = 0

    var body: some View {
        let pending = store.pending.contains(device.id)
        HStack(spacing: Space.m) {
            Button(action: open) {
                HStack(spacing: Space.m) {
                    Image(systemName: Icon.tv).font(.system(.body, weight: .medium))
                        .foregroundColor(device.isOn ? Palette.accent : Palette.faint).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(device.name).font(TypeScale.title).foregroundColor(Palette.text).lineLimit(1)
                        Text(device.online ? (device.isOn ? "On" : "Standby") : "Offline")
                            .font(TypeScale.caption).foregroundColor(Palette.faint)
                    }
                    Spacer()
                    Image(systemName: Icon.right).font(.system(.footnote, weight: .semibold)).foregroundColor(Palette.faint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the remote")

            Button {
                Haptics.tap()
                failed = false
                Task {
                    if !(await store.setPower(device, on: !device.isOn)) {
                        failed = true
                    }
                }
            } label: {
                Group {
                    if pending { ProgressView().tint(Palette.text) } else {
                        Image(systemName: Icon.power).font(.system(.callout, weight: .semibold))
                    }
                }
                .foregroundColor(device.isOn ? Palette.shell : Palette.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(device.isOn ? Palette.accent : Palette.key))
            }
            .buttonStyle(.plain)
            .disabled(pending)
            .accessibilityLabel(device.isOn ? "Turn off \(device.name)" : "Turn on \(device.name)")
        }
        .row(highlighted: device.isOn)
        .modifier(CommandFeedback(pending: pending, failed: failed, shake: shake))
        .modifier(Renamable(store: store, device: device))
    }
}

struct NetworkRow: View {
    @ObservedObject var store: HomeStore
    let device: Device
    var body: some View {
        HStack(spacing: Space.m) {
            Circle().fill(device.online ? Palette.ok : Palette.faint).frame(width: 7, height: 7)
            Text(device.name).font(TypeScale.body).foregroundColor(Palette.textDim).lineLimit(1)
            Spacer()
            Text(device.online ? device.kind.capitalized : "\(device.kind.capitalized) · Offline")
                .font(TypeScale.caption).foregroundColor(Palette.faint)
        }
        .row()
        .accessibilityElement(children: .combine)
        .accessibilityValue(device.online ? "Online" : "Offline")
        .modifier(Renamable(store: store, device: device))
    }
}

// MARK: - Remote

/// TV remote: a big D-pad that you can use without looking.
struct RemoteScreen: View {
    @ObservedObject var store: HomeStore
    @Binding var selectedID: String

    private var device: Device? {
        store.screens.first { $0.id == selectedID } ?? store.screens.first
    }

    var body: some View {
        if let device {
            VStack(spacing: Space.l) {
                if store.screens.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: Space.s) {
                            ForEach(store.screens) { d in
                                Button { Haptics.tap(); selectedID = d.id } label: {
                                    Text(d.name).font(TypeScale.caption)
                                        .foregroundColor(d.id == device.id ? Palette.shell : Palette.text)
                                        .padding(.horizontal, Space.m).frame(height: 32)
                                        .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                                            .fill(d.id == device.id ? Palette.accent : Palette.panel))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .edgeFade()
                }
                HStack {
                    ScreenHeadline(text: device.name, detail: device.online ? (device.isOn ? "On" : "Standby") : "Offline")
                    RemoteKey(store: store, device: device, icon: Icon.power, label: "Power", size: 52,
                              tint: device.isOn ? Palette.accent : nil) { d in
                        await store.setPower(d, on: !d.isOn)
                    }
                }
                Spacer(minLength: 0)
                DPad(store: store, device: device)
                Spacer(minLength: 0)
                HStack(spacing: Space.m) {
                    RemoteKey(store: store, device: device, icon: Icon.back, label: "Back") { await store.press($0, "back") }
                    RemoteKey(store: store, device: device, icon: Icon.menuHome, label: "Home") { await store.press($0, "home") }
                    RemoteKey(store: store, device: device, icon: Icon.play, label: "Play") { await store.press($0, "play") }
                }
                HStack(spacing: Space.m) {
                    RemoteKey(store: store, device: device, icon: Icon.volDown, label: "Volume down") { await store.press($0, "volume_down") }
                    RemoteKey(store: store, device: device, icon: Icon.mute, label: "Mute") {
                        await store.press($0, $0.service == "roku" ? "volume_mute" : "mute")
                    }
                    RemoteKey(store: store, device: device, icon: Icon.volUp, label: "Volume up") { await store.press($0, "volume_up") }
                }
            }
        } else {
            EmptyState(icon: Icon.tv, title: "No TVs on your hub",
                       message: "Roku and Sony BRAVIA TVs show up here after a scan on the Devices screen.")
        }
    }
}

struct DPad: View {
    @ObservedObject var store: HomeStore
    let device: Device
    var body: some View {
        let k: CGFloat = 64
        VStack(spacing: Space.s) {
            RemoteKey(store: store, device: device, icon: Icon.up, label: "Up", size: k) { await store.press($0, "up") }
            HStack(spacing: Space.s) {
                RemoteKey(store: store, device: device, icon: Icon.left, label: "Left", size: k) { await store.press($0, "left") }
                RemoteKey(store: store, device: device, icon: Icon.ok, label: "OK", size: k, tint: Palette.accent) {
                    await store.press($0, "select")
                }
                RemoteKey(store: store, device: device, icon: Icon.right, label: "Right", size: k) { await store.press($0, "right") }
            }
            RemoteKey(store: store, device: device, icon: Icon.down, label: "Down", size: k) { await store.press($0, "down") }
        }
    }
}

/// One remote button. Flashes green when the hub confirms, red when it doesn't.
struct RemoteKey: View {
    @ObservedObject var store: HomeStore
    let device: Device
    let icon: String
    let label: String
    var size: CGFloat? = nil
    var tint: Color? = nil
    let send: (Device) async -> Bool

    @State private var flash: Color?
    @State private var busy = false
    @State private var shake: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            Haptics.tap()
            busy = true
            Task {
                let ok = await send(device)
                busy = false
                withAnimation(.easeOut(duration: 0.12)) { flash = ok ? Palette.ok : Palette.danger }
                try? await Task.sleep(nanoseconds: 350_000_000)
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { flash = nil }
            }
        } label: {
            Image(systemName: icon)
                .font(.system(size: size == nil ? 17 : min(22, (size ?? 44) / 3), weight: .semibold))
                .foregroundColor(tint == nil ? Palette.text : Palette.shell)
                .frame(width: size, height: size ?? 50)
                .frame(maxWidth: size == nil ? .infinity : nil)
                .background(RoundedRectangle(cornerRadius: Radius.key, style: .continuous).fill(tint ?? Color.clear))
                .overlay(RoundedRectangle(cornerRadius: Radius.key, style: .continuous)
                    .stroke(flash ?? Color.clear, lineWidth: 2))
                .opacity(busy ? 0.7 : 1)
        }
        .buttonStyle(KeyPressStyle())
        .modifier(Shake(animatableData: shake))
        .disabled(!device.online)
        .accessibilityLabel(label)
    }
}

// MARK: - Shopping list

struct ListScreen: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var link: Link
    @SceneStorage("draft.shopping") private var draft = ""    // kept if a call or app switch interrupts you
    @State private var adding = false
    @State private var failed = false
    @State private var shake: CGFloat = 0
    @FocusState private var focused: Bool

    init(store: HomeStore) {
        self.store = store
        self._link = ObservedObject(wrappedValue: store.link)
    }

    private var open: [ShoppingItem] { store.shopping.filter { !$0.done } }
    private var done: [ShoppingItem] { store.shopping.filter(\.done) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ScreenHeadline(text: open.isEmpty ? "Nothing to buy" : "\(open.count) to buy",
                           detail: done.isEmpty ? nil : "\(done.count) checked off")

            HStack(spacing: Space.s) {
                TextField("Add an item", text: $draft)
                    .focused($focused)
                    .font(TypeScale.body).foregroundColor(Palette.text)
                    .submitLabel(.done).onSubmit(add)
                    .padding(.horizontal, Space.m).frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.panel))
                    .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        .stroke(failed ? Palette.danger : (focused ? Palette.accent.opacity(0.7) : Palette.line)))
                Button(action: add) {
                    Group {
                        if adding { ProgressView().tint(Palette.shell) } else { Image(systemName: Icon.add) }
                    }
                    .font(.system(.body, weight: .bold)).foregroundColor(Palette.shell)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.accent))
                }
                .buttonStyle(.plain)
                .disabled(adding || draft.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel("Add item")
            }
            .modifier(Shake(animatableData: shake))

            if store.shopping.isEmpty && link.updatedAt == nil {
                SkeletonRows(count: 3)
            }
            List {
                ForEach(open + done) { item in
                    ItemRow(store: store, item: item)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: Space.xs, leading: 0, bottom: Space.xs, trailing: 0))
                        .swipeActions {
                            Button(role: .destructive) { Task { _ = await store.remove(item) } } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await store.refresh() }
            .animation(.easeOut(duration: 0.2), value: store.shopping)
        }
    }

    private func add() {
        let name = draft
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty, !adding else { return }
        adding = true
        failed = false
        Task {
            if await store.addItem(name) {
                Haptics.success()
                if draft == name { draft = "" }
            } else {
                failed = true
            }
            adding = false
        }
    }
}

struct ItemRow: View {
    @ObservedObject var store: HomeStore
    let item: ShoppingItem
    var body: some View {
        Button {
            Haptics.tap()
            Task { _ = await store.setDone(item, !item.done) }
        } label: {
            HStack(spacing: Space.m) {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(.title3, weight: .medium))
                    .foregroundColor(item.done ? Palette.ok : Palette.faint)
                Text(item.name).font(TypeScale.body)
                    .foregroundColor(item.done ? Palette.faint : Palette.text)
                    .strikethrough(item.done, color: Palette.faint)
                Spacer()
                if let q = item.qty, !q.isEmpty {
                    Text(q).font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
                }
            }
            .row()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(item.done ? "Checked off" : "Not checked off")
    }
}

// MARK: - Agenda

struct AgendaScreen: View {
    @ObservedObject var store: HomeStore

    private struct DayGroup: Identifiable {
        let day: Date
        let events: [HomeEvent]
        var id: Date { day }
    }

    private var upcoming: [DayGroup] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let dated = store.events.compactMap { e -> (Date, HomeEvent)? in
            guard let d = e.date, d >= start else { return nil }
            return (d, e)
        }.sorted { $0.0 < $1.0 }
        let groups = Dictionary(grouping: dated) { cal.startOfDay(for: $0.0) }
        return groups.keys.sorted().map { day in DayGroup(day: day, events: (groups[day] ?? []).map { $0.1 }) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                let next = upcoming.first?.events.first
                ScreenHeadline(text: next.map { "Next: \($0.title)" } ?? "Nothing scheduled",
                               detail: next?.date.map { $0.formatted(date: .abbreviated, time: .shortened) })
                ForEach(upcoming) { group in
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(dayTitle(group.day)).font(TypeScale.caption).foregroundColor(Palette.faint)
                        ForEach(group.events) { e in
                            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                                Text(e.allDay == true ? "All day" : e.date?.formatted(date: .omitted, time: .shortened) ?? "")
                                    .font(TypeScale.body).monospacedDigit().foregroundColor(Palette.accent)
                                    .frame(width: 72, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.title).font(TypeScale.title).foregroundColor(Palette.text)
                                    if let loc = e.location, !loc.isEmpty {
                                        Text(loc).font(TypeScale.caption).foregroundColor(Palette.faint)
                                    }
                                }
                            }
                            .row()
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .refreshable { await store.refresh() }
    }

    private func dayTitle(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "Today" }
        if cal.isDateInTomorrow(d) { return "Tomorrow" }
        return d.formatted(.dateTime.weekday(.wide).month().day())
    }
}
