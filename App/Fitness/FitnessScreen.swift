import SwiftUI

/// Today's meals and workout, and a place to log your weight. Planning a week and the health questions are on the
/// hub's Fitness page; you can also just ask Noda.
struct FitnessScreen: View {
    @ObservedObject var store: FitnessStore
    @State private var expanded: String?
    @State private var other: FitnessMeal?
    @State private var kcal = ""

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) { content(now: ctx.date) }
                    .padding(.bottom, 72)          // room above the + button
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await store.refresh(force: true) }
        .task { await store.refresh(force: true) }
        .onDisappear { store.persist(); store.note = nil; store.listNote = nil }
        .alert("What did you have?", isPresented: Binding(get: { other != nil }, set: { if !$0 { other = nil } })) {
            TextField("Calories, if you know", text: $kcal).keyboardType(.numberPad)
            Button("Log it") {
                if let m = other { let k = Int(kcal); Task { await store.log(m, "other", kcal: k) } }
                kcal = ""
            }
            Button("Cancel", role: .cancel) { kcal = "" }
        } message: { Text("Leave it blank if you're not sure.") }
        .alert("Stop here", isPresented: Binding(get: { store.stop != nil }, set: { if !$0 { store.stop = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.stop ?? "") }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if store.feed == nil {
            switch store.phase {
            case .idle, .loading:
                ProgressView().tint(Palette.accent).frame(maxWidth: .infinity).padding(.top, Space.xl)
            case .notOnHub:
                EmptyState(icon: Icon.fitness, title: "Your hub doesn't have Fitness yet",
                           message: "Update the hub, then pull down to check again.")
            case .signedOut:
                EmptyState(icon: Icon.fitness, title: "Sign in to Home first")
            case .failed(let why):
                EmptyState(icon: Icon.warning, title: "Couldn't load your plan", message: why, actionTitle: "Try again") {
                    Task { await store.refresh(force: true) }
                }
            case .ok: EmptyView()
            }
        } else if !store.isSetUp {
            EmptyState(icon: Icon.fitness, title: "Set up your plan on the hub",
                       message: "Open Fitness in $ØMB Home on your computer and answer the questions once. Your meals and workouts show up here.")
        } else {
            if let note = store.note {
                Text(note).font(TypeScale.body).foregroundColor(Palette.textDim).fixedSize(horizontal: false, vertical: true)
            }
            if let day = store.today(now: now) {
                headline(day, now: now)
                meals(day, now: now)
                if let h = day.habits, !h.isEmpty { HabitsCard(store: store, habits: h) }
                if let w = day.workout { WorkoutCard(store: store, workout: w, unit: day.unit) }
            } else {
                EmptyState(icon: Icon.fitness, title: "No plan for today",
                           message: "Ask Noda to “plan my fitness week”, or draft one on the hub's Fitness page. If you already have one, pull down to refresh.")
            }
            ShoppingCard(store: store)
            MeasureCard(store: store, unit: store.feed?.today?.unit ?? "lb")
            GlassStack(padding: Space.m) {
                Toggle("Meal and workout alerts", isOn: $store.alertsOn)
                    .font(TypeScale.body).foregroundColor(Palette.text).tint(Palette.ok).frame(minHeight: 44)
                Text("Set on this iPhone up to a week ahead, so they go off even when the hub is off.")
                    .font(TypeScale.caption).foregroundColor(Palette.faint).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func headline(_ day: FitnessDay, now: Date) -> some View {
        let next = store.nextMeal(now: now)
        let title: String
        if let next, let at = next.date {
            title = at > now ? "\(next.label) \(Fmt.relative(start: at, end: nil, now: now))" : "Time for \(next.label.lowercased())"
        } else {
            title = "That's all the meals for today"
        }
        var detail: [String] = []
        if let c = Self.clock(day.closed) { detail.append("Kitchen closes at \(c)") }
        if day.flexible == true { detail.append("Weekends are flexible") }
        return ScreenHeadline(text: title, detail: detail.isEmpty ? nil : detail.joined(separator: " · "))
    }

    private func meals(_ day: FitnessDay, now: Date) -> some View {
        let next = store.nextMeal(now: now)?.slot
        return GlassStack(padding: Space.m) {
            Text("Meals").font(TypeScale.title).foregroundColor(Palette.textDim).accessibilityAddTraits(.isHeader)
            ForEach(day.meals) { m in
                MealRow(meal: m, isNext: m.slot == next, open: (expanded ?? next) == m.slot, busy: store.busy,
                        toggle: { expanded = (expanded ?? next) == m.slot ? "" : m.slot },
                        log: { how in
                            Haptics.tap()
                            if how == "other" { other = m } else { Task { await store.log(m, how); expanded = nil } }
                        })
            }
        }
    }

    /// "20:00" in the phone's own style.
    static func clock(_ s: String?) -> String? {
        let p = (s ?? "").split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, let d = Calendar.current.date(from: DateComponents(hour: p[0], minute: p[1])) else { return nil }
        return d.formatted(date: .omitted, time: .shortened)
    }
}

private struct MealRow: View {
    let meal: FitnessMeal
    let isNext: Bool
    let open: Bool
    let busy: Bool
    let toggle: () -> Void
    let log: (String) -> Void

    private var numbers: String {
        guard let k = meal.kcal, let p = meal.protein else { return meal.label }
        return "\(meal.label) · \(Int(k)) kcal · \(Int(p)) g protein"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Text(meal.date?.formatted(date: .omitted, time: .shortened) ?? "")
                        .font(TypeScale.body).monospacedDigit().foregroundColor(isNext ? Palette.now : Palette.accent)
                        .frame(width: 72, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.title).font(TypeScale.title).foregroundColor(meal.logged == nil ? Palette.text : Palette.faint)
                            .multilineTextAlignment(.leading)
                        Text(numbers).font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    if let l = meal.logged {
                        Label(l.how == "skipped" ? "Skipped" : "Logged", systemImage: Icon.checkCircle)
                            .font(TypeScale.caption).foregroundColor(l.how == "skipped" ? Palette.faint : Palette.ok)
                    } else {
                        Image(systemName: open ? Icon.up : Icon.down).font(.system(.caption)).foregroundColor(Palette.faint)
                    }
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? "Hides the meal" : "Shows the meal")
            if open { details }
        }
        .row()
    }

    @ViewBuilder private var details: some View {
        if meal.needsPortable == true {
            Text("Your calendar is full then, so take something you can carry.").font(TypeScale.body).foregroundColor(Palette.gold)
        } else if let m = meal.moved, m != 0 {
            Text("Moved \(abs(m)) minutes \(m > 0 ? "later" : "earlier") to miss a calendar event.")
                .font(TypeScale.body).foregroundColor(Palette.gold)
        }
        ForEach(meal.foods ?? [], id: \.name) { f in
            HStack(alignment: .firstTextBaseline) {
                Text(f.name).foregroundColor(Palette.textDim)
                Spacer()
                Text(f.amount).foregroundColor(Palette.text).monospacedDigit()
            }
            .font(TypeScale.body).accessibilityElement(children: .combine)
        }
        if let how = meal.how {
            Text(how).font(TypeScale.body).foregroundColor(Palette.textDim).fixedSize(horizontal: false, vertical: true)
        }
        Button("I ate this") { log("ate") }.buttonStyle(PrimaryButtonStyle(busy: busy)).disabled(busy)
        HStack(spacing: Space.s) {
            Button("Something else") { log("other") }.buttonStyle(SecondaryButtonStyle())
            Button("Skipped") { log("skipped") }.buttonStyle(SecondaryButtonStyle())
        }
        .disabled(busy)
    }
}

private struct HabitsCard: View {
    @ObservedObject var store: FitnessStore
    let habits: [FitnessHabit]

    var body: some View {
        GlassStack(padding: Space.m) {
            Text("Daily habits").font(TypeScale.title).foregroundColor(Palette.textDim).accessibilityAddTraits(.isHeader)
            ForEach(habits) { h in
                Button {
                    Haptics.tap()
                    Task { await store.tick(h) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Image(systemName: h.done ? Icon.checkCircle : "circle")
                            .foregroundColor(h.done ? Palette.ok : Palette.faint).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.name).font(TypeScale.title).foregroundColor(h.done ? Palette.faint : Palette.text)
                            Text(h.detail).font(TypeScale.caption).foregroundColor(Palette.textDim)
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(store.busy)
                .accessibilityAddTraits(h.done ? .isSelected : [])
                .accessibilityHint(h.done ? "Unticks it" : "Ticks it off")
                .row()
            }
        }
    }
}

private struct WorkoutCard: View {
    @ObservedObject var store: FitnessStore
    let workout: FitnessWorkout
    let unit: String
    @State private var short = false
    @State private var logging: String?

    private var exercises: [FitnessExercise] { (short ? workout.short?.exercises : nil) ?? workout.exercises ?? [] }
    private var warmup: [String] { (short ? workout.short?.warmup : nil) ?? workout.warmup ?? [] }
    private var minutes: Int? { (short ? workout.short?.minutes : nil) ?? workout.minutes }
    private var done: Bool { workout.done == true }

    var body: some View {
        GlassStack(padding: Space.m) {
            Text(workout.name).font(TypeScale.title).foregroundColor(Palette.textDim).accessibilityAddTraits(.isHeader)
            Text([workout.date?.formatted(date: .omitted, time: .shortened), minutes.map { "about \($0) minutes" }]
                    .compactMap { $0 }.joined(separator: ", "))
                .font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
            if done {
                Label("Logged for today", systemImage: Icon.checkCircle).font(TypeScale.body).foregroundColor(Palette.ok)
            } else if workout.short != nil {
                Toggle("Bad night, short version", isOn: $short)
                    .font(TypeScale.body).foregroundColor(Palette.text).tint(Palette.ok).frame(minHeight: 44)
            }
            if !warmup.isEmpty, !done {
                DisclosureGroup("Warm up first") {
                    ForEach(warmup, id: \.self) { w in
                        Text(w).font(TypeScale.body).foregroundColor(Palette.textDim)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2)
                    }
                }
                .font(TypeScale.body).foregroundColor(Palette.text).tint(Palette.accent)
            }
            if let how = workout.cardioHow {
                Text(how).font(TypeScale.body).foregroundColor(Palette.text).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(exercises) { e in exercise(e) }
            if !done {
                Button("Finish workout") { Haptics.tap(); Task { await store.finishWorkout() } }
                    .buttonStyle(PrimaryButtonStyle(busy: store.busy)).disabled(store.busy)
                Button("Chest pain, faint or sharp pain") { store.warningSign() }.buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private func exercise(_ e: FitnessExercise) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(e.name).font(TypeScale.title).foregroundColor(Palette.text)
                Spacer()
                Text("\(e.sets) × \(e.low)–\(e.high)\(e.timed ? " s" : "")").font(TypeScale.body)
                    .foregroundColor(Palette.textDim).monospacedDigit()
                    .accessibilityLabel("\(e.sets) sets of \(e.low) to \(e.high)\(e.timed ? " seconds" : "")")
            }
            if let how = e.how {
                Text(how + (e.rest.map { " Rest \($0) seconds." } ?? "")).font(TypeScale.caption).foregroundColor(Palette.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let n = e.next {
                Text(((n.weight ?? 0) > 0 ? "\(Self.plain(n.weight!)) \(unit). " : "") + n.why)
                    .font(TypeScale.caption).foregroundColor(Palette.gold).fixedSize(horizontal: false, vertical: true)
            }
            if !done {
                if logging == e.name {
                    ForEach(0..<e.sets, id: \.self) { i in setRow(e, i) }
                } else {
                    Button(filled(e) > 0 ? "\(filled(e)) of \(e.sets) sets logged" : "Log sets") { Haptics.tap(); logging = e.name }
                        .font(TypeScale.body).foregroundColor(Palette.accent).frame(minHeight: 44)
                }
            }
        }
        .row()
    }

    private func filled(_ e: FitnessExercise) -> Int { (store.drafts[e.name] ?? []).filter { !$0.reps.isEmpty }.count }

    private func setRow(_ e: FitnessExercise, _ i: Int) -> some View {
        HStack(spacing: Space.s) {
            Text("Set \(i + 1)").font(TypeScale.body).foregroundColor(Palette.textDim).frame(width: 52, alignment: .leading)
            if e.bodyweight != true {
                FitnessField(label: unit, text: field(e, i, \.weight), decimal: true)
                    .accessibilityLabel("\(e.name), set \(i + 1), weight in \(unit)")
            }
            FitnessField(label: e.timed ? "seconds" : "reps", text: field(e, i, \.reps), decimal: false)
                .accessibilityLabel("\(e.name), set \(i + 1), \(e.timed ? "seconds" : "reps")")
        }
    }

    private func field(_ e: FitnessExercise, _ i: Int, _ part: WritableKeyPath<SetDraft, String>) -> Binding<String> {
        Binding(get: {
            let rows = store.drafts[e.name] ?? []
            return i < rows.count ? rows[i][keyPath: part] : ""
        }, set: { v in
            var rows = store.drafts[e.name] ?? []
            while rows.count <= i { rows.append(SetDraft()) }
            rows[i][keyPath: part] = v
            store.drafts[e.name] = rows
        })
    }

    static func plain(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }
}

private struct ShoppingCard: View {
    @ObservedObject var store: FitnessStore

    var body: some View {
        GlassStack(padding: Space.m) {
            Text("Shopping").font(TypeScale.title).foregroundColor(Palette.textDim).accessibilityAddTraits(.isHeader)
            Text("Puts this week's food on Noda's shopping list. Things you've ticked off aren't added again.")
                .font(TypeScale.caption).foregroundColor(Palette.faint).fixedSize(horizontal: false, vertical: true)
            Button("Build shopping list") {
                Haptics.tap()
                Task { await store.buildList() }
            }
            .buttonStyle(SecondaryButtonStyle()).disabled(store.busy)
            if let said = store.listNote {
                Text(said).font(TypeScale.body).foregroundColor(Palette.textDim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct MeasureCard: View {
    @ObservedObject var store: FitnessStore
    let unit: String
    @State private var weight = ""
    @State private var waist = ""

    private var values: [String: Double] {
        var v: [String: Double] = [:]
        if let w = FitnessStore.number(weight), w > 0 { v["weight"] = w }
        if let w = FitnessStore.number(waist), w > 0 { v["waist"] = w }
        return v
    }

    var body: some View {
        GlassStack(padding: Space.m) {
            Text("Weigh in").font(TypeScale.title).foregroundColor(Palette.textDim).accessibilityAddTraits(.isHeader)
            HStack(spacing: Space.s) {
                FitnessField(label: "Weight, \(unit)", text: $weight, decimal: true).accessibilityLabel("Weight in \(unit)")
                FitnessField(label: unit == "kg" ? "Waist, cm" : "Waist, in", text: $waist, decimal: true)
                    .accessibilityLabel(unit == "kg" ? "Waist in centimeters" : "Waist in inches")
            }
            Text("In the morning, after the bathroom, before food.").font(TypeScale.caption).foregroundColor(Palette.faint)
            Button("Save") {
                Haptics.tap()
                let v = values
                Task { if await store.measure(v) { weight = ""; waist = "" } }
            }
            .buttonStyle(SecondaryButtonStyle()).disabled(values.isEmpty || store.busy)
        }
    }
}

private struct FitnessField: View {
    let label: String
    @Binding var text: String
    let decimal: Bool
    var body: some View {
        TextField(label, text: $text, prompt: Text(label).foregroundColor(Palette.faint))
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .font(TypeScale.body).foregroundColor(Palette.text).monospacedDigit()
            .padding(.horizontal, Space.m).frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.panel))
            .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).stroke(Palette.line))
    }
}

/// On Glance: the next meal, one tap to log it, and today's workout.
struct FitnessGlanceCard: View {
    @ObservedObject var store: FitnessStore
    let now: Date
    let open: () -> Void

    var body: some View {
        if let day = store.today(now: now) {
            let meal = store.nextMeal(now: now)
            GlassStack(padding: Space.m) {
                Button(action: open) {
                    HStack(alignment: .top, spacing: Space.m) {
                        Image(systemName: Icon.fitness).foregroundColor(Palette.now).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(meal?.title ?? "That's all the meals for today").font(TypeScale.title).foregroundColor(Palette.text)
                                .multilineTextAlignment(.leading)
                            if let meal, let at = meal.date {
                                Text("\(meal.label), \(at.formatted(date: .omitted, time: .shortened)) · "
                                     + (at > now ? Fmt.relative(start: at, end: nil, now: now) : "now"))
                                    .font(TypeScale.caption).foregroundColor(Palette.textDim).monospacedDigit()
                            }
                            if let w = day.workout, let at = w.date {
                                Text(w.done == true ? "\(w.name) done" : "\(w.name), \(at.formatted(date: .omitted, time: .shortened))")
                                    .font(TypeScale.caption).foregroundColor(Palette.faint).monospacedDigit()
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: Icon.right).font(.system(.caption)).foregroundColor(Palette.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint("Opens today's meals and workout")
                if let meal, let at = meal.date, at < now.addingTimeInterval(45 * 60) {
                    Button("I ate this") { Haptics.tap(); Task { await store.log(meal, "ate") } }
                        .buttonStyle(SecondaryButtonStyle()).disabled(store.busy)
                }
            }
        }
    }
}

struct FitnessSheet: View {
    @ObservedObject var store: FitnessStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            FitnessScreen(store: store).padding(.horizontal, Space.l).padding(.top, Space.s)
                .background(Backdrop())
                .navigationTitle("Fitness").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}
