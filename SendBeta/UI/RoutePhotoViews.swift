import SwiftUI
import SwiftData

/// A route photo with the beta drawn on it: numbered hand/foot moves joined in order, Start /
/// Crux / Top tags and text notes. Marks are stored as fractions of the photo, so they stay on
/// their holds at any size (the small preview on the route screen and the full-screen editor).
///
/// When [editable]: tapping the photo places a [tool] mark, dragging a mark moves it, and
/// tapping a mark reports it (to edit or delete it).
struct RoutePhotoCanvas: View {
    let image: UIImage?
    let marks: [RouteMark]
    var compact = false
    var editable = false
    var tool: RouteMarkKind? = nil
    var onPlace: (RouteMarkKind, NormPoint) -> Void = { _, _ in }
    var onTapMark: (RouteMark) -> Void = { _ in }
    var onMoveMark: (RouteMark, NormPoint) -> Void = { _, _ in }

    // Drag state
    @State private var began = false
    @State private var touchedID: Int?
    @State private var dragging = false
    @State private var dragPoint: NormPoint?

    var body: some View {
        GeometryReader { geo in
            let rect = imageRect(in: geo.size)
            Canvas { ctx, size in
                draw(&ctx, size: size, rect: rect)
            }
            .contentShape(Rectangle())
            .gesture(dragGesture(rect: rect), including: editable ? .all : .none)
        }
        .background(Color.ink)
    }

    /// Marks as shown right now (the one being dragged follows the finger).
    private var shownMarks: [RouteMark] {
        guard dragging, let id = touchedID, let p = dragPoint else { return marks }
        return marks.map { $0.id == id ? RouteMark(id: $0.id, kind: $0.kind, point: p, text: $0.text) : $0 }
    }

    /// Fit-centre area of the photo inside the view.
    private func imageRect(in size: CGSize) -> CGRect {
        guard let image, image.size.width > 0, image.size.height > 0 else { return CGRect(origin: .zero, size: size) }
        let scale = min(size.width / image.size.width, size.height / image.size.height)
        let w = image.size.width * scale, h = image.size.height * scale
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private func toScreen(_ p: NormPoint, _ r: CGRect) -> CGPoint {
        CGPoint(x: r.minX + p.x * r.width, y: r.minY + p.y * r.height)
    }

    private func toPoint(_ location: CGPoint, _ r: CGRect) -> NormPoint {
        NormPoint(x: min(max((location.x - r.minX) / r.width, 0), 1),
                  y: min(max((location.y - r.minY) / r.height, 0), 1))
    }

    private func markID(at location: CGPoint, _ r: CGRect) -> Int? {
        marks.last { mark in
            let p = toScreen(mark.point, r)
            return hypot(p.x - location.x, p.y - location.y) <= 24
        }?.id
    }

    private func dragGesture(rect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if !began {
                    began = true
                    touchedID = markID(at: value.startLocation, rect)
                }
                guard touchedID != nil else { return }
                if !dragging && hypot(value.translation.width, value.translation.height) > 8 { dragging = true }
                if dragging { dragPoint = toPoint(value.location, rect) }
            }
            .onEnded { value in
                if let id = touchedID, let mark = marks.first(where: { $0.id == id }) {
                    if dragging, let p = dragPoint { onMoveMark(mark, p) } else { onTapMark(mark) }
                } else if rect.contains(value.location), let tool {
                    onPlace(tool, toPoint(value.location, rect))
                }
                began = false
                touchedID = nil
                dragging = false
                dragPoint = nil
            }
    }

    // MARK: Drawing

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, rect: CGRect) {
        guard let image else {
            ctx.fill(Path(rect), with: .color(.ink))
            return
        }
        ctx.draw(Image(uiImage: image), in: rect)

        let r: CGFloat = compact ? 9 : 14  // small marks in the preview, full size in the editor
        let marks = shownMarks
        let numbers = RouteMarks.moveNumbers(marks)

        // 1. Moves in order, joined by a dashed line
        let moves = marks.filter { $0.kind.isMove }
        if moves.count >= 2 {
            var path = Path()
            path.move(to: toScreen(moves[0].point, rect))
            for m in moves.dropFirst() { path.addLine(to: toScreen(m.point, rect)) }
            var lineCtx = ctx
            lineCtx.addFilter(.shadow(color: .black.opacity(0.6), radius: 3))
            lineCtx.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 2.5, dash: [7, 6]))
        }

        // 2. Markers (the one being dragged is drawn last, on top)
        let isLifted: (RouteMark) -> Bool = { dragging && $0.id == touchedID }
        let ordered = marks.filter { !isLifted($0) } + marks.filter(isLifted)
        for m in ordered {
            let p = toScreen(m.point, rect)
            let lifted = dragging && m.id == touchedID
            let radius = lifted ? r * 1.3 : r
            if m.kind.isMove {
                let circle = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
                ctx.fill(circle, with: .color(m.kind.color))
                ctx.stroke(circle, with: .color(.ink), lineWidth: 2)
                let label = (m.kind == .foot ? "F" : "") + (numbers[m.id].map(String.init) ?? "")
                let text = ctx.resolve(Text(label).font(.system(size: radius * 0.95, weight: .heavy)).foregroundColor(.ink))
                ctx.draw(text, at: p)
            } else {
                drawTag(ctx, at: p, mark: m, r: radius, bounds: size)
            }
        }
    }

    /// Start / Crux / Top / note: a dot on the hold with a labelled tag above it.
    private func drawTag(_ ctx: GraphicsContext, at p: CGPoint, mark m: RouteMark, r: CGFloat, bounds: CGSize) {
        let dotR = r * 0.55
        let dot = Path(ellipseIn: CGRect(x: p.x - dotR, y: p.y - dotR, width: dotR * 2, height: dotR * 2))
        ctx.fill(dot, with: .color(m.kind.color))
        ctx.stroke(dot, with: .color(.white), lineWidth: 2)

        let label = m.kind == .note ? String((m.text ?? "Note").prefix(28)) : m.kind.label.uppercased()
        let textColor: Color = (m.kind == .crux || m.kind == .top) ? .ink : .white
        let text = ctx.resolve(Text(label).font(.system(size: r * 0.95, weight: .heavy)).foregroundColor(textColor))
        let textSize = text.measure(in: CGSize(width: 400, height: 100))
        let w = textSize.width + r * 1.4
        let h = r * 1.9
        var tag = CGRect(x: p.x - w / 2, y: p.y - r * 0.8 - h, width: w, height: h)
        // Keep the tag on screen near the edges
        if tag.minX < 0 { tag.origin.x = 0 }
        if tag.maxX > bounds.width { tag.origin.x = bounds.width - w }
        if tag.minY < 0 { tag.origin.y += r * 1.6 + h }
        ctx.fill(Path(roundedRect: tag, cornerRadius: h / 2), with: .color(m.kind.color))
        ctx.draw(text, at: CGPoint(x: tag.midX, y: tag.midY))
    }
}

/// Full-screen editor for a route's reference photo: place numbered hand / foot moves,
/// Start / Crux / Top tags and text notes on the wall, then save them with the route.
struct RoutePhotoEditorView: View {
    let route: Route

    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss

    @State private var image: UIImage?
    @State private var marks: [RouteMark] = []
    @State private var history: [[RouteMark]] = [] // for Undo
    @State private var changed = false
    @State private var tool: RouteMarkKind? = .hand
    @State private var selectedMark: RouteMark?
    @State private var notePrompt: NotePrompt?
    @State private var noteDraft = ""
    @State private var confirmClear = false
    @State private var confirmLeave = false
    @State private var loaded = false
    @State private var watching: AppRoute?

    private enum NotePrompt {
        case add(NormPoint)
        case edit(Int)
    }

    private var moveCount: Int { marks.filter { $0.kind.isMove }.count }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            RoutePhotoCanvas(
                image: image,
                marks: marks,
                editable: true,
                tool: tool,
                onPlace: { kind, point in place(kind, point) },
                onTapMark: { selectedMark = $0 },
                onMoveMark: { mark, point in
                    update(marks.map { $0.id == mark.id ? RouteMark(id: $0.id, kind: $0.kind, point: point, text: $0.text) : $0 })
                }
            )
            .frame(maxHeight: .infinity)
            bottomBar
        }
        .background(Color.ink.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task {
            guard !loaded else { return }
            loaded = true
            marks = RouteMarks.fromJSON(route.photoMarks)
            image = await MediaFiles.loadPhoto(route.photoFileName, maxPixel: MediaFiles.photoMaxSide)
        }
        .confirmationDialog(title(for: selectedMark),
                            isPresented: Binding(get: { selectedMark != nil }, set: { if !$0 { selectedMark = nil } }),
                            titleVisibility: .visible,
                            presenting: selectedMark) { mark in
            if mark.kind == .note {
                Button("Edit text") {
                    noteDraft = mark.text ?? ""
                    notePrompt = .edit(mark.id)
                }
            }
            if mark.kind.isMove, let link = latestLink(for: mark) {
                Button("Watch in video (attempt #\(link.number), \(Fmt.clock(link.ms)))") {
                    watching = .analyzerAt(link.attempt, ms: link.ms)
                }
            }
            if mark.kind.isMove {
                let other: RouteMarkKind = mark.kind == .hand ? .foot : .hand
                Button("Change to \(other.label.lowercased())") {
                    update(marks.map { $0.id == mark.id ? RouteMark(id: $0.id, kind: other, point: $0.point, text: $0.text) : $0 })
                }
            }
            Button("Delete", role: .destructive) { update(marks.filter { $0.id != mark.id }) }
            Button("Cancel", role: .cancel) {}
        }
        .alert(notePromptTitle,
               isPresented: Binding(get: { notePrompt != nil }, set: { if !$0 { notePrompt = nil } })) {
            TextField("e.g. heel hook here, drop knee", text: $noteDraft)
            Button("OK") { finishNote() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Clear all markers?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive) { update([]) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can still undo this before saving.")
        }
        .navigationDestination(item: $watching) { $0.view }
        .confirmationDialog("Save your markers?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Save") { save() }
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
    }

    /// The newest attempt that linked this move to a moment of its video.
    private func latestLink(for mark: RouteMark) -> (attempt: Attempt, number: Int, ms: Int)? {
        let ordered = route.attempts.sorted { $0.createdAt < $1.createdAt }
        for (index, attempt) in ordered.enumerated().reversed() where attempt.videoFileName != nil {
            if let ms = MoveLinks.fromJSON(attempt.moveLinks)[mark.id] {
                return (attempt, index + 1, ms)
            }
        }
        return nil
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { leave() } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .accessibilityLabel("Back")
            VStack(alignment: .leading, spacing: 2) {
                Eyebrow("Mark your beta", color: .lime)
                Text("\(route.name) · \(route.grade)").font(.headline).foregroundStyle(.white).lineLimit(1)
            }
            Spacer()
            Button("Save") { save() }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(Color.lime, in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RouteMarkKind.allCases, id: \.self) { kind in
                        Button {
                            tool = (tool == kind ? nil : kind)
                        } label: {
                            ChipLabel(text: kind.label, selected: tool == kind, dot: kind.color, dark: true)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
            HStack {
                Text(moveCount == 1 ? "1 move" : "\(moveCount) moves")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Button {
                    if let previous = history.popLast() {
                        marks = previous
                        changed = true
                    }
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .disabled(history.isEmpty)
                Button {
                    if !marks.isEmpty { confirmClear = true }
                } label: {
                    Label("Clear", systemImage: "trash")
                }
                .disabled(marks.isEmpty)
            }
            .font(.subheadline.weight(.semibold))
            .tint(.lime)
            .padding(.horizontal, 16)
            Text(tool == nil ? "Pick a marker, then tap a hold. Drag a marker to move it; tap it for options."
                             : "Tap a hold to place: \(tool!.label.lowercased()). Drag a marker to move it.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 16)
        }
        .padding(.vertical, 12)
        .background(Color.ink)
    }

    private func title(for mark: RouteMark?) -> String {
        guard let mark else { return "" }
        if let number = RouteMarks.moveNumbers(marks)[mark.id] { return "\(mark.kind.label) · move \(number)" }
        if mark.kind == .note { return "Note: \(mark.text ?? "")" }
        return mark.kind.label
    }

    private var notePromptTitle: String {
        if case .edit = notePrompt { return "Edit note" }
        return "Add a note"
    }

    private func place(_ kind: RouteMarkKind, _ point: NormPoint) {
        if kind == .note {
            noteDraft = ""
            notePrompt = .add(point)
        } else {
            add(kind, point, nil)
        }
    }

    private func finishNote() {
        let text = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let prompt = notePrompt else { return }
        switch prompt {
        case .add(let point):
            add(.note, point, text)
        case .edit(let id):
            update(marks.map { $0.id == id ? RouteMark(id: $0.id, kind: $0.kind, point: $0.point, text: text) : $0 })
        }
    }

    private func add(_ kind: RouteMarkKind, _ point: NormPoint, _ text: String?) {
        let id = (marks.map(\.id).max() ?? 0) + 1
        // Start / Crux / Top exist once: placing one again moves it
        let kept = kind.single ? marks.filter { $0.kind != kind } : marks
        update(kept + [RouteMark(id: id, kind: kind, point: point, text: text)])
    }

    /// Every change goes through here so Undo works.
    private func update(_ newMarks: [RouteMark]) {
        history.append(marks)
        if history.count > 50 { history.removeFirst() }
        marks = newMarks
        changed = true
    }

    private func save() {
        route.photoMarks = RouteMarks.toJSON(marks)
        try? ctx.save()
        Toast.show("Beta saved")
        changed = false
        dismiss()
    }

    private func leave() {
        if changed { confirmLeave = true } else { dismiss() }
    }
}
