import SwiftUI

/// Noda's crew on the hub, as renamed in December 2026. The hub reports which member is on the current job in
/// `job.step`; older hubs may still send the old role words, so both are matched.
struct CrewMember: Identifiable, Equatable {
    let id: String          // short key, also the letter shown in the roster
    let name: String
    let role: String
    let icon: String
    let hue: Double
    /// Words in `job.step` that mean this member (lower case, dots and spaces removed).
    let matches: [String]

    var color: Color { Color(l: 0.72, c: 0.13, h: hue) }

    static let all: [CrewMember] = [
        CrewMember(id: "noda", name: "Noda", role: "Coordinator", icon: "sparkles", hue: 58,
                   matches: ["noda", "lead", "coordinator", "planner"]),
        CrewMember(id: "hearth", name: "H.E.A.R.T.H.", role: "Home", icon: "house", hue: 305,
                   matches: ["hearth", "home", "smarthome", "devices"]),
        CrewMember(id: "call", name: "C.A.L.L.", role: "Social", icon: "bubble.left.and.bubble.right", hue: 200,
                   matches: ["call", "social", "mail", "email", "texts", "messages"]),
        CrewMember(id: "ward", name: "W.A.R.D.", role: "Security", icon: "shield.lefthalf.filled", hue: 25,
                   matches: ["ward", "security", "guard", "safety"]),
        CrewMember(id: "tinker", name: "T.I.N.K.E.R.", role: "Files", icon: "folder", hue: 85,
                   matches: ["tinker", "files", "file", "storage"]),
        CrewMember(id: "forge", name: "F.O.R.G.E.", role: "Coder", icon: "hammer", hue: 152,
                   matches: ["forge", "coder", "code", "developer", "builder"]),
        CrewMember(id: "scout", name: "S.C.O.U.T.", role: "Research", icon: "binoculars", hue: 258,
                   matches: ["scout", "research", "researcher", "search", "web"]),
        CrewMember(id: "erykah", name: "Erykah", role: "Money", icon: "dollarsign.circle", hue: 120,
                   matches: ["erykah", "money", "finance", "financial", "budget", "bank", "spending"]),
    ]

    /// The member a job step names, if any ("F.O.R.G.E. is writing tests" → F.O.R.G.E.).
    static func on(step: String?) -> CrewMember? {
        guard let step, !step.isEmpty else { return nil }
        let words = step.lowercased().replacingOccurrences(of: ".", with: "")
            .split(whereSeparator: { !$0.isLetter }).map(String.init)
        return all.first { m in words.contains { m.matches.contains($0) } }
    }
}

/// The crew in one row: a lettered disc per member, lit and labelled when it's on the current job.
struct CrewRoster: View {
    let job: NodaJob?
    var body: some View {
        let active = CrewMember.on(step: job?.step) ?? (job != nil ? CrewMember.all[0] : nil)
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 0) {
                ForEach(CrewMember.all) { m in
                    let on = m == active
                    VStack(spacing: 3) {
                        ZStack {
                            Circle().fill(on ? m.color.opacity(0.22) : Palette.screen)
                            Circle().stroke(on ? m.color : Palette.line, lineWidth: on ? 2 : 1)
                            Image(systemName: m.icon).font(.system(.footnote, weight: .semibold))
                                .foregroundColor(on ? m.color : Palette.faint)
                        }
                        .frame(width: 36, height: 36)
                        Text(m.name.replacingOccurrences(of: ".", with: ""))
                            .font(.system(size: 9, weight: .semibold)).kerning(0.4)
                            .foregroundColor(on ? Palette.text : Palette.faint)
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(m.name), \(m.role)\(on ? ", working" : "")")
                }
            }
            if let job, let active {
                (Text(active.name).foregroundColor(active.color).fontWeight(.semibold)
                 + Text(" is on “\(job.goal)”").foregroundColor(Palette.textDim)
                 + Text(job.step.map { ". Now: \($0)" } ?? "").foregroundColor(Palette.faint))
                    .font(TypeScale.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
