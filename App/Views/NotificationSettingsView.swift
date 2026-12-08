import SwiftUI
import TrustKit
import UserNotifications

/// Settings → Notifications & focus: digest times, the off-hours guard, focus blocks and automation health.
struct NotificationSettingsView: View {
    @ObservedObject private var n = Notifier.shared

    var body: some View {
        Form {
            Section {
                if n.authorized == .denied {
                    Button("Turn on notifications in iOS Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                } else if n.authorized == .notDetermined {
                    Button("Allow notifications") { Task { await n.requestAuthorization() } }
                }
                time("Morning brief", \.morning)
                Toggle("Midday check", isOn: binding(\.middayOn))
                if n.settings.middayOn { time("Midday at", \.midday) }
                Toggle("Evening wrap-up", isOn: binding(\.eveningOn))
                if n.settings.eveningOn { time("Wrap-up at", \.evening) }
            } header: { Text("Digests") } footer: {
                Text("Everything that isn't urgent waits for the next digest. Only safety alerts and time-critical items (a bill due today with low funds, leave now) notify you right away. The evening wrap-up also lists any automation that failed or went stale.")
            }

            Section {
                Toggle("Off-hours guard", isOn: binding(\.offHoursOn))
                if n.settings.offHoursOn {
                    time("Work starts", \.workStart)
                    time("Work ends", \.workEnd)
                    WorkDaysPicker(days: binding(\.workDays))
                }
            } header: { Text("Work hours") } footer: {
                Text("Outside these hours, work items wait for the next morning brief, and the evening wrap-up leaves work out unless it's urgent.")
            }

            Section {
                if n.focusActive {
                    Text(focusText).foregroundColor(Palette.textDim)
                    if n.stored.focusUntil != nil { Button("End focus block", role: .destructive) { n.endFocus() } }
                } else {
                    ForEach([25, 50, 90], id: \.self) { m in
                        Button("Start a \(m)-minute focus block") { n.startFocus(minutes: m) }
                    }
                }
            } header: { Text("Focus shield") } footer: {
                Text("During a focus block, or an iOS Focus with the NODA filter on (Settings → Focus → choose a Focus → Focus Filters → NODA), non-urgent items are held for the next digest and counted. Shortcuts can start a block too.")
            }

            Section {
                if n.runs.isEmpty {
                    Text("Nothing has run yet.").foregroundColor(Palette.faint)
                }
                ForEach(n.runs) { run in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Circle().fill(run.needsAttention() ? (run.ok ? Palette.gold : Palette.danger) : Palette.ok)
                                .frame(width: 7, height: 7)
                            Text(run.title)
                            Spacer()
                            Text(run.lastRan.map { Fmt.ago($0) } ?? "never").foregroundColor(Palette.faint).monospacedDigit()
                        }
                        if let note = run.note, run.needsAttention() {
                            Text(note).font(TypeScale.caption).foregroundColor(Palette.faint)
                        } else if run.isStale() {
                            Text("Last worked \(Fmt.ago(run.lastOK))").font(TypeScale.caption).foregroundColor(Palette.faint)
                        }
                    }
                }
            } header: { Text("Automations") } footer: {
                Text("Last run and result for everything NODA does on its own.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.shell)
        .navigationTitle("Notifications & focus")
        .navigationBarTitleDisplayMode(.inline)
        .task { await n.refreshAuthorization() }
    }

    private var focusText: String {
        if let until = n.stored.focusUntil {
            return "Focus block until \(until.formatted(date: .omitted, time: .shortened)). \(n.stored.heldThisFocus) held so far."
        }
        return "Your iOS Focus is holding NODA notifications. \(n.stored.heldThisFocus) held so far."
    }

    private func binding<V>(_ kp: WritableKeyPath<NotifySettings, V>) -> Binding<V> {
        Binding(get: { n.settings[keyPath: kp] }, set: { v in n.update { $0[keyPath: kp] = v } })
    }

    private func time(_ label: String, _ kp: WritableKeyPath<NotifySettings, ClockTime>) -> some View {
        DatePicker(label, selection: Binding(
            get: { Calendar.current.date(from: DateComponents(hour: n.settings[keyPath: kp].hour,
                                                              minute: n.settings[keyPath: kp].minute)) ?? Date() },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                n.update { $0[keyPath: kp] = ClockTime(c.hour ?? 0, c.minute ?? 0) }
            }), displayedComponents: .hourAndMinute)
    }
}

private struct WorkDaysPicker: View {
    @Binding var days: Set<Int>
    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(1...7, id: \.self) { d in
                let on = days.contains(d)
                Button {
                    if on { days.remove(d) } else { days.insert(d) }
                } label: {
                    Text(Calendar.current.veryShortWeekdaySymbols[d - 1])
                        .font(TypeScale.caption)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .foregroundColor(on ? Palette.shell : Palette.textDim)
                        .background(RoundedRectangle(cornerRadius: Radius.chip).fill(on ? Palette.accent : Palette.key))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[d - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
