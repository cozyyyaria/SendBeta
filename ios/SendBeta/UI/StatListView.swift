import SwiftUI
import SwiftData

/// Which climbs are behind each Home stat tile.
enum StatKind: String, Hashable, CaseIterable {
    case sends, projects, topGrade, attempts

    var title: String {
        switch self {
        case .sends: "Your sends"
        case .projects: "Active projects"
        case .topGrade: "Sends by grade"
        case .attempts: "All attempts"
        }
    }
}

/// The list behind a Home stat tile: every send, every project, sent routes hardest first,
/// or every attempt. Rows open the attempt's video or the route.
struct StatListView: View {
    let kind: StatKind

    @Query(sort: \Attempt.createdAt, order: .reverse) private var attempts: [Attempt]
    @Query private var routes: [Route]

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                switch kind {
                case .sends: sends
                case .projects: projects
                case .topGrade: byGrade
                case .attempts: allAttempts
                }
            }
            .padding(16)
        }
        .background(Color.paper)
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Sends

    @ViewBuilder
    private var sends: some View {
        let sent = attempts.filter { $0.sent && $0.route != nil }
        if sent.isEmpty {
            empty("No sends yet", "figure.climbing", "When you log an attempt as sent, it shows up here.")
        } else {
            let routeCount = Set(sent.compactMap { $0.route?.persistentModelID }).count
            summary("\(sent.count) \(sent.count == 1 ? "send" : "sends") on \(routeCount) \(routeCount == 1 ? "route" : "routes")",
                    "Newest first. Tap a send to watch it.")
            ForEach(monthGroups(sent), id: \.month) { group in
                Eyebrow(group.month).padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(Array(group.items.enumerated()), id: \.element.persistentModelID) { index, attempt in
                        NavigationLink(value: AppRoute.analyzerSaved(attempt)) {
                            AttemptLine(attempt: attempt, tag: sendTag(attempt))
                        }
                        .buttonStyle(.plain)
                        if index < group.items.count - 1 { Divider() }
                    }
                }
                .card(padding: 12)
            }
        }
    }

    /// "Flash ⚡", "First send · 7 tries" or "Repeat".
    private func sendTag(_ attempt: Attempt) -> (String, Color) {
        guard let route = attempt.route else { return ("Sent", Color.sbGreen) }
        let stats = route.sendStats
        let firstSend = route.attempts.filter(\.sent).map(\.createdAt).min()
        if attempt.createdAt == firstSend {
            if stats.isFlash { return ("Flash ⚡", Color.gold) }
            if let n = stats.sentOnAttempt { return ("First send · \(n) tries", Color.sbGreen) }
        }
        return ("Repeat", Color.muted)
    }

    // MARK: Projects

    @ViewBuilder
    private var projects: some View {
        // Most recently tried first; never-tried routes last
        let open = routes.filter { !$0.isSent }.sorted { a, b in
            let la = a.attempts.map(\.createdAt).max(), lb = b.attempts.map(\.createdAt).max()
            switch (la, lb) {
            case let (x?, y?): return x > y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.createdAt > b.createdAt
            }
        }
        if open.isEmpty {
            empty("No open projects", "checkmark.seal", "Every route you've added is sent. Time to add a harder one!")
        } else {
            summary("\(open.count) \(open.count == 1 ? "route" : "routes") still to send",
                    "Most recently tried first. Tap one to see your attempts.")
            ForEach(open, id: \.persistentModelID) { route in
                NavigationLink(value: AppRoute.routeDetail(route)) {
                    VStack(alignment: .leading, spacing: 6) {
                        RouteRow(route: route)
                        Text(projectNote(route))
                            .font(.caption)
                            .foregroundStyle(Color.muted)
                            .padding(.horizontal, 4)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func projectNote(_ route: Route) -> String {
        guard let last = route.attempts.map(\.createdAt).max() else { return "Not tried yet" }
        let best = route.attempts.compactMap(\.highPoint).max()
        var parts = [route.sendStats.headline, "last tried \(Fmt.shortDate(last))"]
        if let best { parts.append("best high point \(Int(best * 100))%") }
        return parts.joined(separator: " · ")
    }

    // MARK: By grade

    @ViewBuilder
    private var byGrade: some View {
        let sentRoutes = routes.filter(\.isSent)
        if sentRoutes.isEmpty {
            empty("No sends yet", "chart.bar", "Your hardest sends will be listed here, grade by grade.")
        } else {
            let groups = Dictionary(grouping: sentRoutes) { $0.grade }
                .sorted { Grades.approxV($0.key) > Grades.approxV($1.key) }
            summary("Top grade: \(groups.first?.key ?? "—")",
                    "Every route you've sent, hardest first.")
            ForEach(Array(groups.enumerated()), id: \.element.key) { index, group in
                HStack(spacing: 8) {
                    GradeBadge(grade: group.key, color: Route.colorForGrade(group.key))
                    Text("\(group.value.count) \(group.value.count == 1 ? "route" : "routes")")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.ink)
                    if index == 0 {
                        Text("Personal best")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.coral.opacity(0.6), in: Capsule())
                            .foregroundStyle(Color.ink)
                    }
                }
                .padding(.top, 6)
                ForEach(group.value.sorted { ($0.firstSendDate ?? .distantPast) > ($1.firstSendDate ?? .distantPast) },
                        id: \.persistentModelID) { route in
                    NavigationLink(value: AppRoute.routeDetail(route)) {
                        VStack(alignment: .leading, spacing: 6) {
                            RouteRow(route: route)
                            if let date = route.firstSendDate {
                                Text("Sent \(Fmt.shortDate(date)) · \(route.sendStats.headline)")
                                    .font(.caption)
                                    .foregroundStyle(Color.muted)
                                    .padding(.horizontal, 4)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: All attempts

    @ViewBuilder
    private var allAttempts: some View {
        let logged = attempts.filter { $0.route != nil }
        if logged.isEmpty {
            empty("No attempts yet", "video", "Record, import or log an attempt to start.")
        } else {
            let sent = logged.filter(\.sent).count
            summary("\(logged.count) attempts · \(sent) sent · \(logged.count - sent) falls",
                    "Newest first. Tap one to open it.")
            ForEach(monthGroups(logged), id: \.month) { group in
                Eyebrow(group.month).padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(Array(group.items.enumerated()), id: \.element.persistentModelID) { index, attempt in
                        NavigationLink(value: AppRoute.analyzerSaved(attempt)) {
                            AttemptLine(attempt: attempt,
                                        tag: attempt.sent ? ("Sent", Color.sbGreen) : ("Fell", Color.coral))
                        }
                        .buttonStyle(.plain)
                        if index < group.items.count - 1 { Divider() }
                    }
                }
                .card(padding: 12)
            }
        }
    }

    // MARK: Helpers

    private func monthGroups(_ list: [Attempt]) -> [(month: String, items: [Attempt])] {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        var order: [String] = []
        var groups: [String: [Attempt]] = [:]
        for attempt in list {
            let key = formatter.string(from: attempt.createdAt)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(attempt)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    private func summary(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.title3.weight(.heavy)).foregroundStyle(Color.ink)
            Text(subtitle).font(.subheadline).foregroundStyle(Color.muted)
        }
    }

    private func empty(_ title: String, _ icon: String, _ text: String) -> some View {
        ContentUnavailableView(title, systemImage: icon, description: Text(text))
            .padding(.top, 40)
    }
}

/// One attempt in a list: thumbnail, route, grade, gym and date, and a coloured tag.
private struct AttemptLine: View {
    let attempt: Attempt
    let tag: (String, Color)

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Color.ink
                Image(systemName: attempt.videoFileName == nil ? "square.and.pencil" : "play.fill")
                    .foregroundStyle(Color.lime)
                VideoThumbnail(fileName: attempt.videoFileName)
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(attempt.route?.name ?? "Route")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                    if let grade = attempt.route?.grade {
                        GradeBadge(grade: grade, color: attempt.route?.color ?? "violet")
                    }
                }
                Text("\(Fmt.shortDate(attempt.createdAt)) · \(attempt.route?.gymLabel ?? "")")
                    .font(.caption)
                    .foregroundStyle(Color.muted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(tag.0)
                .font(.caption.weight(.bold))
                .foregroundStyle(tag.1)
                .lineLimit(1)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.muted)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

extension Route {
    /// When this route was first sent (nil = still a project).
    var firstSendDate: Date? { attempts.filter(\.sent).map(\.createdAt).min() }
}
