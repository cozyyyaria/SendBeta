import SwiftUI
import SwiftData
import AVFoundation

/// Two attempts of the same route next to each other: the videos side by side, started together
/// from each attempt's Start marker, or both hip paths drawn on top of each other.
struct CompareView: View {
    let route: Route

    @State private var model = CompareModel()
    @State private var aID: PersistentIdentifierBox?
    @State private var bID: PersistentIdentifierBox?
    @State private var mode: Mode = .videos

    enum Mode: String, CaseIterable, Identifiable {
        case videos = "Side by side", paths = "Hip paths"
        var id: String { rawValue }
    }

    /// Filmed attempts, oldest first, with their attempt number on the route.
    private var filmed: [(number: Int, attempt: Attempt)] {
        route.attempts.sorted { $0.createdAt < $1.createdAt }
            .enumerated()
            .map { (number: $0.offset + 1, attempt: $0.element) }
            .filter { $0.attempt.videoFileName != nil }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                pickers
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if let a = model.a, let b = model.b {
                    switch mode {
                    case .videos: videos(a, b)
                    case .paths: paths(a, b)
                    }
                    controls
                    benchmark(a, b)
                    Text(syncNote(a, b)).font(.caption).foregroundStyle(Color.muted)
                } else {
                    Text("Pick two filmed attempts.").foregroundStyle(Color.muted)
                }
            }
            .padding(16)
        }
        .background(Color.paper)
        .navigationTitle("Compare · \(route.name)")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: pickDefaults)
        .onChange(of: aID) { _, _ in reload() }
        .onChange(of: bID) { _, _ in reload() }
        .onDisappear { model.pause() }
    }

    // MARK: Pickers

    private var pickers: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                sidePicker("A", selection: $aID, tint: CompareModel.colorA)
                sidePicker("B", selection: $bID, tint: CompareModel.colorB)
            }
            if filmed.count >= 2 {
                Button {
                    aID = PersistentIdentifierBox(filmed[0].attempt.persistentModelID)
                    bID = PersistentIdentifierBox(filmed[filmed.count - 1].attempt.persistentModelID)
                } label: {
                    Label("Benchmark: first vs latest", systemImage: "calendar")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.ink)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Benchmark numbers (from the saved hip paths)

    @ViewBuilder
    private func benchmark(_ a: CompareModel.Side, _ b: CompareModel.Side) -> some View {
        let sa = a.track.map { $0.shifted(by: a.offsetMs) }.flatMap(PathStats.init(track:))
        let sb = b.track.map { $0.shifted(by: b.offsetMs) }.flatMap(PathStats.init(track:))
        if let sa, let sb {
            VStack(alignment: .leading, spacing: 8) {
                Eyebrow("Benchmark")
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    GridRow {
                        Text("")
                        Text("#\(a.number)").font(.caption.weight(.heavy)).foregroundStyle(Color.ink)
                        Text("#\(b.number)").font(.caption.weight(.heavy)).foregroundStyle(Color.ink)
                    }
                    benchRow("Time", Fmt.seconds(sa.durationMs), Fmt.seconds(sb.durationMs), better: sb.durationMs < sa.durationMs)
                    benchRow("Direct line", "\(Int(sa.directness * 100))%", "\(Int(sb.directness * 100))%", better: sb.directness > sa.directness)
                    benchRow("Pauses", "\(sa.pauses)", "\(sb.pauses)", better: sb.pauses < sa.pauses)
                    benchRow("Wobble", "\(Int(sa.wobble))°", "\(Int(sb.wobble))°", better: sb.wobble < sa.wobble)
                }
                Text("From each Start marker. A more direct line, fewer pauses and less wobble mean a smoother, more confident climb. Green = #\(b.number) improved.")
                    .font(.caption2)
                    .foregroundStyle(Color.muted)
            }
            .card()
        }
    }

    private func benchRow(_ title: String, _ a: String, _ b: String, better: Bool) -> some View {
        GridRow {
            Text(title).font(.subheadline).foregroundStyle(Color.muted)
            Text(a).font(.subheadline.monospacedDigit()).foregroundStyle(Color.ink)
            Text(b).font(.subheadline.weight(better ? .bold : .regular).monospacedDigit())
                .foregroundStyle(better ? Color.sbGreen : Color.ink)
        }
    }

    private func sidePicker(_ side: String, selection: Binding<PersistentIdentifierBox?>, tint: Color) -> some View {
        Menu {
            ForEach(filmed, id: \.attempt.persistentModelID) { item in
                Button(label(item.number, item.attempt)) {
                    selection.wrappedValue = PersistentIdentifierBox(item.attempt.persistentModelID)
                }
            }
        } label: {
            HStack {
                Circle().fill(tint).frame(width: 10, height: 10)
                Text(selectedLabel(selection.wrappedValue) ?? "Attempt \(side)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.muted)
            }
            .padding(12)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.line))
        }
    }

    private func label(_ number: Int, _ attempt: Attempt) -> String {
        "#\(number) · \(attempt.sent ? "Sent" : "Fell") · \(Fmt.shortDate(attempt.createdAt))"
    }

    private func selectedLabel(_ id: PersistentIdentifierBox?) -> String? {
        guard let id, let item = filmed.first(where: { $0.attempt.persistentModelID == id.id }) else { return nil }
        return label(item.number, item.attempt)
    }

    /// Default: your best go so far (first send, or the highest fall) against the latest one.
    private func pickDefaults() {
        guard aID == nil, bID == nil, filmed.count >= 2 else { return }
        let latest = filmed[filmed.count - 1].attempt
        let others = filmed.dropLast().map(\.attempt)
        let best = others.first(where: \.sent)
            ?? others.max { ($0.highPoint ?? 0) < ($1.highPoint ?? 0) }
            ?? others[others.count - 1]
        aID = PersistentIdentifierBox(best.persistentModelID)
        bID = PersistentIdentifierBox(latest.persistentModelID)
    }

    private func reload() {
        let find = { (box: PersistentIdentifierBox?) in filmed.first { $0.attempt.persistentModelID == box?.id } }
        guard let a = find(aID), let b = find(bID) else { return }
        model.load(a: (a.number, a.attempt), b: (b.number, b.attempt))
    }

    // MARK: Videos

    private func videos(_ a: CompareModel.Side, _ b: CompareModel.Side) -> some View {
        HStack(spacing: 8) {
            videoPane(a, tint: CompareModel.colorA)
            videoPane(b, tint: CompareModel.colorB)
        }
        .frame(height: 380)
    }

    private func videoPane(_ side: CompareModel.Side, tint: Color) -> some View {
        ZStack(alignment: .topLeading) {
            PlayerLayerView(player: side.player)
            Text("#\(side.number) \(side.attempt.sent ? "Sent" : "Fell")")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(tint, in: Capsule())
                .padding(8)
            if model.timeMs > side.lengthMs {
                Text("Ended")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.4))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: Paths

    private func paths(_ a: CompareModel.Side, _ b: CompareModel.Side) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color.ink))
                for (side, color) in [(a, CompareModel.colorA), (b, CompareModel.colorB)] {
                    guard let track = side.track, track.samples.count >= 2 else { continue }
                    let map = { (p: NormPoint) in CGPoint(x: p.x * size.width, y: p.y * size.height) }
                    var path = Path()
                    path.addLines(track.points.map(map))
                    ctx.stroke(path, with: .color(color.opacity(0.85)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    // Start dot, fall cross, and where the hips are right now
                    let start = map(track.samples[0].point)
                    ctx.fill(Path(ellipseIn: CGRect(x: start.x - 5, y: start.y - 5, width: 10, height: 10)), with: .color(color))
                    if let fall = side.attempt.fallTimeMs, let p = track.position(at: fall + side.offsetMs) {
                        let c = map(p)
                        var x = Path()
                        x.move(to: CGPoint(x: c.x - 7, y: c.y - 7)); x.addLine(to: CGPoint(x: c.x + 7, y: c.y + 7))
                        x.move(to: CGPoint(x: c.x + 7, y: c.y - 7)); x.addLine(to: CGPoint(x: c.x - 7, y: c.y + 7))
                        ctx.stroke(x, with: .color(.white), lineWidth: 3)
                    }
                    if let now = track.shifted(by: side.offsetMs).position(at: model.timeMs) {
                        let c = map(now)
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)), with: .color(color))
                        ctx.stroke(Path(ellipseIn: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)), with: .color(.white), lineWidth: 2)
                    }
                }
            }
            .aspectRatio(3 / 4, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            ForEach(Array([a, b].enumerated()), id: \.offset) { _, side in
                if side.track == nil {
                    Text("Attempt #\(side.number) has no saved path yet: open it in the analyzer once.")
                        .font(.caption)
                        .foregroundStyle(Color.coral)
                }
            }
            Text("Dots show where your hips are at the same moment after Start. ✕ = where you came off. Film from the same spot for a fair overlay.")
                .font(.caption)
                .foregroundStyle(Color.muted)
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 8) {
            Slider(value: Binding(get: { Double(model.timeMs) }, set: { model.seek(to: Int($0)) }),
                   in: 0...Double(max(model.lengthMs, 1)),
                   onEditingChanged: { editing in if editing { model.pause() } })
                .tint(.ink)
            HStack {
                Text(Fmt.clock(model.timeMs)).font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
                Spacer()
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 52, height: 52)
                        .background(Color.lime, in: Circle())
                        .foregroundStyle(Color.ink)
                }
                Button { model.toggleSlow() } label: {
                    Text(model.slow ? "0.5×" : "1×")
                        .font(.subheadline.weight(.bold))
                        .frame(width: 52, height: 52)
                        .background(Color.white, in: Circle())
                        .overlay(Circle().stroke(Color.line))
                        .foregroundStyle(Color.ink)
                }
                Spacer()
                Text(Fmt.clock(model.lengthMs)).font(.caption.monospacedDigit()).foregroundStyle(Color.muted)
            }
        }
        .card()
    }

    private func syncNote(_ a: CompareModel.Side, _ b: CompareModel.Side) -> String {
        let missing = [a, b].filter { !$0.hasStart }.map { "#\($0.number)" }
        if missing.isEmpty { return "Both videos start from their Start marker, so they line up move for move." }
        return "No Start marker on \(missing.joined(separator: " and ")): that video plays from its beginning. Add a Start marker in the analyzer to line them up."
    }
}

/// PersistentIdentifier wrapped so it can be @State and Equatable-compared in onChange.
struct PersistentIdentifierBox: Equatable {
    let id: PersistentIdentifier
    init(_ id: PersistentIdentifier) { self.id = id }
}

/// Plays two attempts in step. Time is measured from each attempt's Start marker.
@MainActor
@Observable
final class CompareModel {
    static let colorA = Color.lime
    static let colorB = Color.coral

    struct Side {
        let number: Int
        let attempt: Attempt
        let player: AVPlayer
        let offsetMs: Int
        let hasStart: Bool
        let lengthMs: Int
        let track: HipTrack?
    }

    private(set) var a: Side?
    private(set) var b: Side?
    private(set) var timeMs = 0
    private(set) var isPlaying = false
    private(set) var slow = false
    @ObservationIgnored private var tickTask: Task<Void, Never>?

    var lengthMs: Int { max(a?.lengthMs ?? 0, b?.lengthMs ?? 0) }

    func load(a: (Int, Attempt), b: (Int, Attempt)) {
        pause()
        timeMs = 0
        self.a = makeSide(a.0, a.1)
        self.b = makeSide(b.0, b.1)
        seek(to: 0)
    }

    private func makeSide(_ number: Int, _ attempt: Attempt) -> Side? {
        guard let url = MediaFiles.videoURL(attempt.videoFileName) else { return nil }
        let player = AVPlayer(url: url)
        player.actionAtItemEnd = .pause
        let start = BetaMarker.fromJSON(attempt.annotations).first { $0.type == .start }
        let offset = start?.timeMs ?? 0
        return Side(number: number, attempt: attempt, player: player, offsetMs: offset, hasStart: start != nil,
                    lengthMs: max(attempt.durationMs - offset, 0), track: HipTrack.fromJSON(attempt.hipPath))
    }

    func togglePlay() { isPlaying ? pause() : play() }

    func toggleSlow() {
        slow.toggle()
        if isPlaying { play() }
    }

    func play() {
        if timeMs >= lengthMs - 50 { seek(to: 0) }
        isPlaying = true
        for side in [a, b].compactMap({ $0 }) where timeMs < side.lengthMs {
            side.player.rate = slow ? 0.5 : 1
        }
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(33))
                self?.tick()
            }
        }
    }

    func pause() {
        isPlaying = false
        tickTask?.cancel()
        a?.player.pause()
        b?.player.pause()
    }

    func seek(to ms: Int) {
        timeMs = min(max(ms, 0), lengthMs)
        for side in [a, b].compactMap({ $0 }) {
            let target = min(timeMs, side.lengthMs) + side.offsetMs
            side.player.seek(to: CMTime(value: CMTimeValue(target), timescale: 1000),
                             toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    /// The longer video leads; the other is nudged back in step if it drifts.
    private func tick() {
        let sides = [a, b].compactMap { $0 }
        guard isPlaying, let leadIndex = sides.indices.max(by: { sides[$0].lengthMs < sides[$1].lengthMs }) else { return }
        let lead = sides[leadIndex]
        let leadTime = Int(lead.player.currentTime().seconds * 1000) - lead.offsetMs
        timeMs = min(max(leadTime, 0), lengthMs)
        for (index, side) in sides.enumerated() where index != leadIndex {
            if timeMs >= side.lengthMs {
                side.player.pause()
                continue
            }
            let t = Int(side.player.currentTime().seconds * 1000) - side.offsetMs
            if abs(t - timeMs) > 120 {
                side.player.seek(to: CMTime(value: CMTimeValue(timeMs + side.offsetMs), timescale: 1000),
                                 toleranceBefore: .zero, toleranceAfter: .zero)
            }
            if side.player.rate == 0 { side.player.rate = slow ? 0.5 : 1 }
        }
        if timeMs >= lengthMs - 30 || (lead.player.rate == 0 && timeMs >= lead.lengthMs - 100) {
            pause()
        }
    }
}
