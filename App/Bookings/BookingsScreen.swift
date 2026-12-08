import SwiftUI
import TrustKit

/// Home → Book: photo sessions booked through the hub. Confirm, finish, move or cancel; set hours.
struct BookingsScreen: View {
    @ObservedObject var store: BookingStore
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var open: Booking?
    @State private var showHours = false
    @State private var showNew = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                switch store.state {
                case .notSetUp:
                    EmptyState(icon: Icon.bookings, title: "Bookings isn't on Home yet",
                               message: "Turn on the bookings module on $ØMB Home, then pull to refresh.")
                case .failed(let msg) where store.bookings.isEmpty:
                    EmptyState(icon: Icon.warning, title: "Couldn't load bookings", message: msg)
                case .unknown where store.bookings.isEmpty:
                    SkeletonRows()
                default:
                    content
                }
            }
        }
        .refreshable { await store.refresh() }
        .task { await store.refresh() }
        .sheet(item: $open) { BookingSheet(store: store, booking: $0) }
        .sheet(isPresented: $showHours) { HoursSheet(store: store) }
        .sheet(isPresented: $showNew) { NewBookingSheet(store: store) }
    }

    @ViewBuilder private var content: some View {
        ScreenHeadline(text: headline, detail: store.stats.map { "\(BookingStore.money($0.monthRevenueCents)) paid this month" })

        HStack(spacing: Space.s) {
            Button { showNew = true } label: { Label("Book a client", systemImage: Icon.add) }
                .buttonStyle(SecondaryButtonStyle())
            Button { showHours = true } label: { Label("Hours", systemImage: "clock") }
                .buttonStyle(SecondaryButtonStyle())
        }

        if !store.needsConfirming.isEmpty {
            section("To confirm") {
                ForEach(store.needsConfirming) { b in row(b, showDay: true) }
            }
        }

        DayStrip(day: $day, counts: { store.on($0).filter(\.isOpen).count })

        section(day.formatted(.dateTime.weekday(.wide).month(.wide).day())) {
            let list = store.on(day)
            if list.isEmpty {
                Text("No sessions.").font(TypeScale.body).foregroundColor(Palette.faint)
            }
            ForEach(list) { b in row(b, showDay: false) }
        }

        if let s = store.stats {
            section("This month") {
                HStack {
                    stat("\(s.confirmed)", "confirmed")
                    stat("\(s.completed)", "done")
                    stat("\(s.unpaid)", "unpaid")
                    stat("\(s.cancelled)", "cancelled")
                }
                if let top = s.popularSlots.first {
                    Text("Most booked time: \(top.time) (\(top.count))").font(TypeScale.caption).foregroundColor(Palette.faint)
                }
            }
        }
    }

    private var headline: String {
        let n = store.upcoming.count, p = store.needsConfirming.count
        let base = n == 1 ? "1 upcoming session" : "\(n) upcoming sessions"
        return p > 0 ? "\(base), \(p) to confirm" : base
    }

    private func row(_ b: Booking, showDay: Bool) -> some View {
        Button { open = b } label: { BookingRow(booking: b, showDay: showDay) }.buttonStyle(.plain)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(TypeScale.stat).foregroundColor(Palette.text)
            Text(label).font(TypeScale.caption).foregroundColor(Palette.faint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title.uppercased()).font(TypeScale.caption).foregroundColor(Palette.faint)
            content()
        }
    }
}

struct BookingRow: View {
    let booking: Booking
    var showDay = false

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Text(time).font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
                .frame(width: showDay ? 84 : 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(booking.name).font(TypeScale.title).foregroundColor(booking.isOpen ? Palette.text : Palette.faint)
                    .strikethrough(booking.status == "cancelled")
                Text(meta).font(TypeScale.caption).foregroundColor(Palette.faint)
            }
            Spacer(minLength: 0)
            StatusTag(booking: booking)
        }
        .row()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var time: String {
        guard let d = booking.startDate else { return "" }
        return showDay ? d.formatted(.dateTime.weekday(.abbreviated).hour().minute()) : d.formatted(date: .omitted, time: .shortened)
    }

    private var meta: String {
        [booking.title, booking.department, booking.ref].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// Status in words, never color alone.
struct StatusTag: View {
    let booking: Booking
    var body: some View {
        let (text, color): (String, Color) = {
            switch booking.status {
            case "pending": return ("To confirm", Palette.gold)
            case "confirmed": return (booking.paid ? "Paid" : "Unpaid", booking.paid ? Palette.ok : Palette.gold)
            case "completed": return ("Done", Palette.faint)
            default: return ("Cancelled", Palette.faint)
            }
        }()
        Text(text).font(TypeScale.caption).foregroundColor(color)
            .padding(.horizontal, Space.s).padding(.vertical, 2)
            .overlay(Capsule().stroke(color.opacity(0.6)))
    }
}

/// Seven days from today, with a count of open sessions on each.
struct DayStrip: View {
    @Binding var day: Date
    let counts: (Date) -> Int

    var body: some View {
        let start = Calendar.current.startOfDay(for: Date())
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
        HStack(spacing: Space.xs) {
            ForEach(days, id: \.self) { d in
                let on = Calendar.current.isDate(d, inSameDayAs: day)
                let n = counts(d)
                Button { Haptics.tap(); day = d } label: {
                    VStack(spacing: 2) {
                        Text(d.formatted(.dateTime.weekday(.narrow))).font(TypeScale.caption)
                        Text(d.formatted(.dateTime.day())).font(TypeScale.title).monospacedDigit()
                        Text(n > 0 ? "\(n)" : " ").font(TypeScale.key).monospacedDigit()
                    }
                    .foregroundColor(on ? Palette.shell : Palette.text)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(RoundedRectangle(cornerRadius: Radius.chip).fill(on ? Palette.accent : Palette.key))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(d.formatted(.dateTime.weekday(.wide).month().day())), \(n) sessions")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

// MARK: - one booking

struct BookingSheet: View {
    @ObservedObject var store: BookingStore
    let booking: Booking
    @Environment(\.dismiss) private var dismiss
    @State private var confirmCancel = false
    @State private var rescheduling = false
    @State private var working = false

    private var b: Booking { store.bookings.first { $0.id == booking.id } ?? booking }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Session", value: b.title)
                    if let d = b.startDate {
                        LabeledContent("When", value: d.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().hour().minute()))
                    }
                    LabeledContent("Status") { StatusTag(booking: b) }
                    if let price = b.price {
                        LabeledContent("Payment", value: "\(price), \(b.payment?.status ?? "")")
                    }
                    LabeledContent("Reference", value: b.ref)
                }
                Section("Client") {
                    Text(b.name)
                    if let e = b.email, !e.isEmpty, let url = URL(string: "mailto:\(e)") { SwiftUI.Link(e, destination: url) }
                    if let p = b.phone, !p.isEmpty, let url = URL(string: "tel:\(p.filter { $0.isNumber || $0 == "+" })") { SwiftUI.Link(p, destination: url) }
                    if let d = b.department, !d.isEmpty { Text(d).foregroundColor(Palette.textDim) }
                }
                if let n = b.notes, !n.isEmpty {
                    Section("Notes") { Text(n).foregroundColor(Palette.textDim) }
                }
                if b.isOpen {
                    Section {
                        if b.status == "pending" {
                            Button("Confirm and email \(firstName)") { run { await store.setStatus(b, "confirmed") } }
                        }
                        if b.status == "confirmed", (b.startDate ?? .distantFuture) <= Date() {
                            Button("Mark complete") { run { await store.setStatus(b, "completed") } }
                        }
                        Button("Move to another time") { rescheduling = true }
                        Button("Cancel session", role: .destructive) { confirmCancel = true }
                    } footer: {
                        Text("Each of these emails \(firstName) from $ØMB Home.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.shell.ignoresSafeArea())
            .disabled(working)
            .navigationTitle(b.ref)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .confirmationDialog("Cancel \(b.name)'s session?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Cancel session and email \(firstName)", role: .destructive) { run { await store.setStatus(b, "cancelled") } }
                Button("Keep it", role: .cancel) {}
            } message: { Text("The calendar event is removed. Any refund is handled in Stripe.") }
            .sheet(isPresented: $rescheduling) { RescheduleSheet(store: store, booking: b) }
        }
        .tint(Palette.accent)
    }

    private var firstName: String { b.name.split(separator: " ").first.map(String.init) ?? b.name }

    private func run(_ work: @escaping () async -> Bool) {
        working = true
        Task {
            let ok = await work()
            working = false
            if ok { Haptics.success() } else { Haptics.failure() }
        }
    }
}

struct RescheduleSheet: View {
    @ObservedObject var store: BookingStore
    let booking: Booking
    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()
    @State private var slot: BookingSlot?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SlotLoader(store: store, day: $day, slot: $slot, excluding: booking.id)
                } footer: { Text("\(booking.name) gets an email and a text with the new time.") }
                if let problem { Section { Text(problem).foregroundColor(Palette.gold) } }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.shell.ignoresSafeArea())
            .navigationTitle("Move session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Move") {
                        guard let slot else { return }
                        Task {
                            if await store.reschedule(booking, day: day, slot: slot) { Haptics.success(); dismiss() }
                            else { problem = "Couldn't move it. The time may have just been taken." }
                        }
                    }
                    .disabled(slot == nil)
                }
            }
            .onAppear { day = max(Calendar.current.startOfDay(for: Date()), booking.startDate ?? Date()) }
        }
        .tint(Palette.accent)
    }
}

/// Pick a day and one of the hub's open slots, reloaded whenever the day changes.
/// The hub checks the slot again before saving.
struct SlotLoader: View {
    @ObservedObject var store: BookingStore
    @Binding var day: Date
    @Binding var slot: BookingSlot?
    var excluding: Int?
    @State private var slots: [BookingSlot] = []
    @State private var loading = false

    var body: some View {
        Group {
            DatePicker("Day", selection: $day, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
            if loading {
                ProgressView()
            } else if slots.isEmpty {
                Text("No open times that day.").foregroundColor(Palette.faint)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: Space.s)], spacing: Space.s) {
                    ForEach(slots) { s in
                        let on = slot == s
                        Button { Haptics.tap(); slot = s } label: {
                            Text(s.label).font(TypeScale.caption).monospacedDigit()
                                .foregroundColor(on ? Palette.shell : Palette.text)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .background(RoundedRectangle(cornerRadius: Radius.chip).fill(on ? Palette.accent : Palette.key))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.vertical, Space.xs)
            }
        }
        .task(id: BookingStore.dayKey(day)) {
            loading = true
            slots = await store.slots(on: day, excluding: excluding)
            if let s = slot, !slots.contains(s) { slot = nil }
            loading = false
        }
    }
}

// MARK: - book for a client

struct NewBookingSheet: View {
    @ObservedObject var store: BookingStore
    @Environment(\.dismiss) private var dismiss
    @State private var n = BookingStore.NewBooking()
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Client") {
                    TextField("Name", text: $n.name).textContentType(.name)
                    TextField("Email", text: $n.email).textContentType(.emailAddress).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                    TextField("Phone", text: $n.phone).textContentType(.telephoneNumber).keyboardType(.phonePad)
                    TextField("Department", text: $n.department)
                }
                Section("Session") {
                    Picker("Type", selection: $n.service) {
                        Text("Professional Headshot").tag("headshot")
                        Text("Graduation Photos").tag("grad")
                    }
                    SlotLoader(store: store, day: $n.day, slot: $n.slot)
                    TextField("Notes", text: $n.notes, axis: .vertical)
                }
                Section {
                    Toggle("Email a payment link", isOn: $n.sendPaymentLink)
                } footer: {
                    Text(n.sendPaymentLink ? "The client pays through Stripe; the booking confirms when they do."
                                           : "Saved as unpaid. You can take payment another way.")
                }
                if let problem { Section { Text(problem).foregroundColor(Palette.gold) } }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.shell.ignoresSafeArea())
            .navigationTitle("Book a client")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Book") {
                        Task {
                            if await store.create(n) { Haptics.success(); dismiss() }
                            else { problem = "Couldn't book it. Check the details, or pick another time." }
                        }
                    }
                    .disabled(!valid)
                }
            }
        }
        .tint(Palette.accent)
    }

    private var valid: Bool {
        !n.name.trimmingCharacters(in: .whitespaces).isEmpty && n.email.contains("@") && n.slot != nil
    }
}

// MARK: - hours and blocked days

struct HoursSheet: View {
    @ObservedObject var store: BookingStore
    @Environment(\.dismiss) private var dismiss
    @State private var days: [BookingDay] = []
    @State private var blockDay = Date()
    @State private var blockReason = ""
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($days) { $d in
                        VStack(alignment: .leading) {
                            Toggle(d.name, isOn: $d.active)
                            if d.active {
                                HStack {
                                    DatePicker("From", selection: time($d.start), displayedComponents: .hourAndMinute)
                                        .labelsHidden()
                                    Text("to").foregroundColor(Palette.faint)
                                    DatePicker("Until", selection: time($d.end), displayedComponents: .hourAndMinute)
                                        .labelsHidden()
                                }
                            }
                        }
                    }
                } header: { Text("Open hours") } footer: {
                    Text(store.timezone.map { "Times are in \($0), the hub's time zone." } ?? "Times are in the hub's time zone.")
                }

                Section("Closed days") {
                    ForEach(store.blocked) { b in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(b.date).monospacedDigit()
                                if let r = b.reason, !r.isEmpty { Text(r).font(TypeScale.caption).foregroundColor(Palette.faint) }
                            }
                            Spacer()
                            Button("Reopen") { Task { _ = await store.unblock(b) } }.buttonStyle(.bordered)
                        }
                    }
                    DatePicker("Day", selection: $blockDay, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                    TextField("Reason (optional)", text: $blockReason)
                    Button("Close this day") {
                        Task { if await store.block(blockDay, reason: blockReason) { blockReason = "" } }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.shell.ignoresSafeArea())
            .navigationTitle("Hours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saving = true
                        Task {
                            let ok = await store.saveHours(days)
                            saving = false
                            if ok { Haptics.success(); dismiss() } else { Haptics.failure() }
                        }
                    }
                    .disabled(days.isEmpty || saving || days == store.days)
                }
            }
            .task {
                await store.loadSettings()
                days = store.days
            }
        }
        .tint(Palette.accent)
    }

    /// "09:00" ⇄ a Date for the time picker.
    private func time(_ s: Binding<String>) -> Binding<Date> {
        Binding(get: {
            let p = s.wrappedValue.split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(bySettingHour: p.first ?? 9, minute: p.count > 1 ? p[1] : 0, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            s.wrappedValue = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        })
    }
}
