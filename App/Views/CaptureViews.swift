import SwiftUI
import TrustKit

/// One capture in a list: a check circle for tasks, the text, and when it's due.
struct CaptureRow: View {
    let item: CaptureItem
    let onToggle: () -> Void
    let onOpen: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Button(action: { Haptics.tap(); onToggle() }) {
                Image(systemName: item.status == .done ? "checkmark.circle.fill" : "circle")
                    .font(.system(.title3, weight: .regular))
                    .foregroundColor(item.status == .done ? Palette.ok : Palette.textDim)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.status == .done ? "Mark not done" : "Mark done")

            Button(action: onOpen) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.text).font(TypeScale.body)
                            .foregroundColor(item.status == .done ? Palette.faint : Palette.text)
                            .strikethrough(item.status == .done)
                            .fixedSize(horizontal: false, vertical: true)
                        if let meta = CaptureRow.meta(item) {
                            Text(meta).font(TypeScale.caption).foregroundColor(item.isOverdue(asOf: Date()) ? Palette.gold : Palette.faint)
                        }
                    }
                    Spacer(minLength: 0)
                    if !item.attachments.isEmpty {
                        Image(systemName: "paperclip").font(.system(.caption)).foregroundColor(Palette.faint)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .row()
    }

    static func meta(_ item: CaptureItem) -> String? {
        var parts: [String] = []
        if let d = item.due {
            let cal = Calendar.current
            let day = cal.isDateInToday(d) ? "Today" : cal.isDateInTomorrow(d) ? "Tomorrow"
                : cal.isDateInYesterday(d) ? "Yesterday" : d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            parts.append(item.hasTime ? "\(day) \(d.formatted(date: .omitted, time: .shortened))" : day)
        }
        if let m = item.durationMinutes { parts.append(Fmt.duration(m * 60)) }
        if item.kind != .task && item.kind != .inbox { parts.append(item.kind.title) }
        if item.rolledOver > 1 { parts.append("moved \(item.rolledOver)×") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Edit one capture: wording, type, date, time and length, photos and recognized text.
struct CaptureDetailSheet: View {
    @ObservedObject var store: CaptureStore
    let id: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    private var item: CaptureItem? { store.items.first { $0.id == id } }

    var body: some View {
        NavigationStack {
            Group {
                if let item {
                    Form {
                        Section {
                            TextField("What is it?", text: bind(\.text, item.text), axis: .vertical)
                            Picker("Type", selection: bind(\.kind, item.kind)) {
                                ForEach(CaptureItem.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
                            }
                        }
                        Section {
                            Toggle("Date", isOn: Binding(get: { item.due != nil }, set: { on in
                                store.update(id) { $0.due = on ? Calendar.current.startOfDay(for: Date()) : nil; if !on { $0.hasTime = false } }
                            }))
                            if item.due != nil {
                                DatePicker("Day", selection: dueBinding(item), displayedComponents: .date)
                                Toggle("At a set time", isOn: bind(\.hasTime, item.hasTime))
                                if item.hasTime {
                                    DatePicker("Time", selection: dueBinding(item), displayedComponents: .hourAndMinute)
                                }
                            }
                            Stepper(value: Binding(get: { item.durationMinutes ?? 0 },
                                                   set: { v in store.update(id) { $0.durationMinutes = v > 0 ? v : nil } }),
                                    in: 0...600, step: 15) {
                                Text(item.durationMinutes.map { "Takes \(Fmt.duration($0 * 60))" } ?? "No length set")
                            }
                        } header: { Text("When") }

                        if !item.attachments.isEmpty {
                            Section("Photos") {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack {
                                        ForEach(item.attachments, id: \.self) { name in
                                            if let img = store.image(name) {
                                                Image(uiImage: img).resizable().scaledToFill()
                                                    .frame(width: 96, height: 96).clipShape(RoundedRectangle(cornerRadius: Radius.chip))
                                            }
                                        }
                                    }
                                }
                                .edgeFade()
                            }
                        }
                        if let detail = item.detail, !detail.isEmpty {
                            Section("Text from the photo") {
                                Text(detail).font(TypeScale.caption).foregroundColor(Palette.textDim).textSelection(.enabled)
                            }
                        }
                        Section {
                            Button(item.status == .done ? "Mark not done" : "Mark done") {
                                store.setDone(id, item.status != .done); dismiss()
                            }
                            if item.status == .parked || item.status == .dropped {
                                Button("Bring back to today") {
                                    store.update(id) { $0.status = .open; $0.due = Calendar.current.startOfDay(for: Date()); $0.hasTime = false }
                                }
                            } else if item.status == .open {
                                Button("Drop") { store.update(id) { $0.status = .dropped }; dismiss() }
                            }
                            Button("Delete", role: .destructive) { confirmDelete = true }
                        } footer: {
                            Text("Added \(Fmt.ago(item.createdAt)) by \(item.source). Kept only on this iPhone.")
                        }
                    }
                    .scrollContentBackground(.hidden)
                } else {
                    EmptyState(icon: Icon.checkCircle, title: "This item is gone")
                }
            }
            .background(Palette.shell.ignoresSafeArea())
            .navigationTitle(item?.kind.title ?? "Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Delete this item and its photos?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { store.delete(id); dismiss() }
            } message: { Text("This can't be undone. \"Drop\" hides it instead.") }
        }
        .tint(Palette.accent)
    }

    private func bind<V>(_ kp: WritableKeyPath<CaptureItem, V>, _ current: V) -> Binding<V> {
        Binding(get: { store.items.first { $0.id == id }?[keyPath: kp] ?? current },
                set: { v in store.update(id) { $0[keyPath: kp] = v } })
    }

    private func dueBinding(_ item: CaptureItem) -> Binding<Date> {
        Binding(get: { store.items.first { $0.id == id }?.due ?? Date() },
                set: { d in store.update(id) { $0.due = $0.hasTime ? d : Calendar.current.startOfDay(for: d) } })
    }
}

/// Sort the brain dump: one tap per line.
struct TriageSheet: View {
    @ObservedObject var store: CaptureStore
    @Environment(\.dismiss) private var dismiss
    @State private var open: UUID?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    if store.unsorted.isEmpty {
                        EmptyState(icon: Icon.checkCircle, title: "All sorted")
                    }
                    ForEach(store.unsorted) { item in
                        VStack(alignment: .leading, spacing: Space.s) {
                            Button { open = item.id } label: {
                                Text(item.text).font(TypeScale.body).foregroundColor(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            HStack(spacing: Space.s) {
                                chip("Today") { store.update(item.id) { $0.kind = .task; $0.due = Calendar.current.startOfDay(for: Date()) } }
                                chip("Task") { store.update(item.id) { $0.kind = .task } }
                                chip("Idea") { store.update(item.id) { $0.kind = .idea } }
                                chip("Note") { store.update(item.id) { $0.kind = .note } }
                                chip("Drop") { store.update(item.id) { $0.status = .dropped } }
                            }
                        }
                        .row()
                    }
                }
                .padding(Space.l)
            }
            .background(Palette.shell.ignoresSafeArea())
            .navigationTitle("Sort \(store.unsorted.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: Binding(get: { open.map(IDBox.init) }, set: { open = $0?.id })) {
                CaptureDetailSheet(store: store, id: $0.id)
            }
        }
        .tint(Palette.accent)
    }

    private func chip(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); withAnimation { action() } } label: {
            Text(title).font(TypeScale.caption).foregroundColor(Palette.text)
                .padding(.horizontal, Space.s).frame(minHeight: 32)
                .background(RoundedRectangle(cornerRadius: Radius.chip).fill(Palette.key))
        }
        .buttonStyle(.plain)
    }
}

struct IDBox: Identifiable { let id: UUID }

/// What fresh-start mode set aside. Bring things back one at a time, or let them go.
struct ParkedSheet: View {
    @ObservedObject var store: CaptureStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("These were overdue when you came back. They're out of Today so you can start clean. Bring back what still matters.")
                        .font(TypeScale.body).foregroundColor(Palette.textDim).fixedSize(horizontal: false, vertical: true)
                    if store.parked.isEmpty { EmptyState(icon: Icon.checkCircle, title: "Nothing parked") }
                    ForEach(store.parked) { item in
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.text).font(TypeScale.body).foregroundColor(Palette.text)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let m = CaptureRow.meta(item) { Text(m).font(TypeScale.caption).foregroundColor(Palette.faint) }
                            }
                            Spacer()
                            Button("Today") {
                                store.update(item.id) { $0.status = .open; $0.due = Calendar.current.startOfDay(for: Date()); $0.hasTime = false }
                            }
                            .font(TypeScale.title).foregroundColor(Palette.accent)
                            Button("Drop") { store.update(item.id) { $0.status = .dropped } }
                                .font(TypeScale.body).foregroundColor(Palette.faint)
                        }
                        .row()
                    }
                }
                .padding(Space.l)
            }
            .background(Palette.shell.ignoresSafeArea())
            .navigationTitle("Parked")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Palette.accent)
    }
}

/// Evening wrap-up: what got done, what moves, three good things, and tomorrow's first task.
struct WrapUpSheet: View {
    @ObservedObject var store: CaptureStore
    @Environment(\.dismiss) private var dismiss
    @State private var good: [String] = ["", "", ""]
    @State private var first: UUID?
    private let today = Date()

    private var done: [CaptureItem] { store.doneOn(today) }
    private var leftOver: [CaptureItem] {
        store.items.filter { $0.status == .open && $0.due.map { $0 < Calendar.current.startOfDay(for: today).addingTimeInterval(86_400) } == true }
    }
    private var candidates: [CaptureItem] {
        store.items.filter { $0.status == .open && $0.kind == .task }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if done.isEmpty { Text("Nothing done today.").foregroundColor(Palette.faint) }
                    ForEach(done) { Label($0.text, systemImage: "checkmark").foregroundColor(Palette.textDim) }
                } header: { Text("Done today") }

                if !leftOver.isEmpty {
                    Section {
                        ForEach(leftOver) { item in
                            VStack(alignment: .leading, spacing: Space.s) {
                                Text(item.text)
                                HStack(spacing: Space.s) {
                                    move("Tomorrow", item, days: 1)
                                    move("Next week", item, days: 7)
                                    Button("Drop") { store.update(item.id) { $0.status = .dropped } }
                                        .buttonStyle(.bordered).tint(Palette.faint)
                                    Button("Done") { store.setDone(item.id, true) }
                                        .buttonStyle(.bordered).tint(Palette.ok)
                                }
                                .font(TypeScale.caption)
                            }
                        }
                    } header: { Text("Still open") } footer: {
                        Text("Nothing moves unless you choose. Anything you leave stays on today and shows up as overdue tomorrow.")
                    }
                }

                Section {
                    ForEach(0..<3, id: \.self) { i in
                        TextField(i == 0 ? "Something that went well" : "Another", text: $good[i])
                            .accessibilityLabel("Good thing \(i + 1)")
                    }
                } header: { Text("Good things") }

                Section {
                    Picker("First task", selection: $first) {
                        Text("Decide in the morning").tag(UUID?.none)
                        ForEach(candidates) { Text($0.text).tag(UUID?.some($0.id)) }
                    }
                } header: { Text("Tomorrow starts with") } footer: {
                    Text("It shows first in tomorrow's brief.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.shell.ignoresSafeArea())
            .navigationTitle("Wrap up the day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Later") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Close the day", action: close).bold() }
            }
            .onAppear {
                let log = store.day(today)
                for (i, g) in log.goodThings.prefix(3).enumerated() { good[i] = g }
                first = log.firstTaskTomorrow
            }
        }
        .tint(Palette.accent)
    }

    private func move(_ title: String, _ item: CaptureItem, days: Int) -> some View {
        Button(title) {
            store.update(item.id) {
                let base = Calendar.current.startOfDay(for: today)
                let day = Calendar.current.date(byAdding: .day, value: days, to: base) ?? base
                if $0.hasTime, let d = $0.due {
                    let t = Calendar.current.dateComponents([.hour, .minute], from: d)
                    $0.due = Calendar.current.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: day)
                } else {
                    $0.due = day
                }
                $0.rolledOver += 1
            }
        }
        .buttonStyle(.bordered)
    }

    private func close() {
        store.updateDay(today) {
            $0.goodThings = good.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            $0.firstTaskTomorrow = first
            $0.closedAt = Date()
        }
        Haptics.success()
        dismiss()
    }
}
