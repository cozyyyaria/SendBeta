import SwiftUI
import SwiftData
import Charts

extension Attempt {
    /// This attempt as a session item (gym from its route).
    var sessionItem: ClimbSession.Item? {
        guard let route else { return nil }
        let firstSendDate = route.attempts.filter(\.sent).map(\.createdAt).min()
        return ClimbSession.Item(
            date: createdAt,
            gymKey: route.gym.map { "\($0.persistentModelID.hashValue)|\($0.name)" } ?? "",
            gymName: route.gym?.label ?? "Other gym",
            routeKey: "\(route.persistentModelID.hashValue)",
            grade: route.grade,
            sent: sent,
            firstSend: sent && createdAt == firstSendDate
        )
    }
}

/// Every climbing session (one gym, one day), newest first, with the attempts in each.
struct SessionsView: View {
    @Query(sort: \Attempt.createdAt, order: .reverse) private var attempts: [Attempt]
    @State private var expanded: Set<String> = []

    var body: some View {
        let sessions = ClimbSession.group(attempts.compactMap(\.sessionItem))
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if sessions.isEmpty {
                    ContentUnavailableView("No sessions yet", systemImage: "calendar",
                                           description: Text("Log attempts and they'll be grouped by gym and day here."))
                }
                ForEach(sessions) { session in
                    SessionCard(session: session,
                                attempts: attemptsFor(session),
                                expanded: expanded.contains(session.id)) {
                        if expanded.contains(session.id) { expanded.remove(session.id) } else { expanded.insert(session.id) }
                    }
                }
            }
            .padding(16)
        }
        .background(Color.paper)
        .navigationTitle("Sessions")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func attemptsFor(_ session: ClimbSession) -> [Attempt] {
        let cal = Calendar.current
        return attempts.filter { a in
            guard let item = a.sessionItem else { return false }
            return item.gymKey == session.gymKey && cal.isDate(a.createdAt, inSameDayAs: session.day)
        }
        .sorted { $0.createdAt < $1.createdAt }
    }
}

private struct SessionCard: View {
    let session: ClimbSession
    let attempts: [Attempt]
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: toggle) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Eyebrow(Fmt.longDate(session.day))
                        Text(session.gymName).font(.headline).foregroundStyle(Color.ink).lineLimit(1)
                        Text(session.summary).font(.subheadline).foregroundStyle(Color.muted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 6) {
                        if session.newSends > 0 {
                            Text("+\(session.newSends) new")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.lime, in: Capsule())
                                .foregroundStyle(Color.ink)
                        }
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.caption).foregroundStyle(Color.muted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                Divider()
                ForEach(attempts, id: \.persistentModelID) { attempt in
                    NavigationLink(value: AppRoute.analyzerSaved(attempt)) {
                        HStack(spacing: 10) {
                            Text(Fmt.timeOfDay(attempt.createdAt))
                                .font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                                .frame(width: 64, alignment: .leading)
                            Text(attempt.route?.name ?? "Route").font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.ink).lineLimit(1)
                            if let grade = attempt.route?.grade {
                                GradeBadge(grade: grade, color: attempt.route?.color ?? "violet")
                            }
                            Spacer()
                            Text(attempt.sent ? "Sent" : "Fell")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(attempt.sent ? Color.sbGreen : Color.coral)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .card()
    }
}

/// Grade pyramid on Home: sends per grade as centred bars (projects in a lighter shade).
struct GradePyramidCard: View {
    let pyramid: GradePyramid

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("Grade pyramid")
            if pyramid.isEmpty {
                Text("Log attempts on routes to build your pyramid.").font(.subheadline).foregroundStyle(Color.muted)
            } else {
                Chart {
                    ForEach(pyramid.levels.reversed()) { level in
                        let half = Double(level.sent) / 2
                        BarMark(xStart: .value("Sends", -half), xEnd: .value("Sends", half),
                                y: .value("Grade", level.label))
                            .foregroundStyle(Color.ink)
                            .cornerRadius(4)
                            .annotation(position: .overlay) {
                                if level.sent > 0 {
                                    Text("\(level.sent)").font(.caption2.weight(.bold)).foregroundStyle(Color.lime)
                                }
                            }
                        if level.projects > 0 {
                            // Projects sit either side of the sends
                            let p = Double(level.projects) / 2
                            BarMark(xStart: .value("Projects", -half - p), xEnd: .value("Projects", -half),
                                    y: .value("Grade", level.label))
                                .foregroundStyle(Color.lime.opacity(0.7))
                            BarMark(xStart: .value("Projects", half), xEnd: .value("Projects", half + p),
                                    y: .value("Grade", level.label))
                                .foregroundStyle(Color.lime.opacity(0.7))
                        }
                    }
                }
                .chartXAxis(.hidden)
                .chartXScale(domain: -Double(max(pyramid.maxCount, 1)) / 2 - 0.3 ... Double(max(pyramid.maxCount, 1)) / 2 + 0.3)
                .frame(height: CGFloat(max(pyramid.levels.count, 2)) * 30)
                HStack(spacing: 14) {
                    legend(Color.ink, "Sent routes")
                    legend(Color.lime, "Projects")
                }
                Text(pyramid.advice).font(.subheadline).foregroundStyle(Color.ink)
            }
        }
        .card()
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 12, height: 8)
            Text(text).font(.caption2).foregroundStyle(Color.muted)
        }
    }
}
