import EverlightCore
import PencilKit
import SwiftUI

/// One block in the editor, with a stable identity for SwiftUI.
struct EditorBlock: Identifiable, Equatable {
    let id: UUID
    var content: EntryBlock

    init(_ content: EntryBlock, id: UUID = UUID()) {
        self.id = id
        self.content = content
    }
}

/// The mixed-media editor (Design III): typed and handwritten blocks that can
/// alternate, autosaved as a device-only draft (DECISIONS D26) until Finish
/// saves a new revision. Earlier revisions are never overwritten.
struct EntryEditorView: View {
    enum Mode: Hashable {
        case day(Int)
        case rewrite(Int)
        case restoration
    }

    enum SaveStatus: Equatable {
        case unchanged, saving, saved, failed
    }

    @Environment(GameModel.self) private var game
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    let mode: Mode

    @State private var blocks: [EditorBlock] = []
    @State private var loaded = false
    @State private var focusMode = false
    @State private var showsCard = true
    @State private var status: SaveStatus = .unchanged
    @State private var undoStack: [[EditorBlock]] = []
    @State private var redoStack: [[EditorBlock]] = []
    @State private var committed: [EditorBlock] = []
    @State private var applyingHistory = false
    @State private var saveTask: Task<Void, Never>?
    @State private var historyTask: Task<Void, Never>?
    @State private var removing: EditorBlock.ID?
    @State private var showingEmptyNotice = false
    @FocusState private var focusedText: EditorBlock.ID?

    /// The card beside the page on wide screens; above it (collapsible) on
    /// narrow screens and at accessibility text sizes.
    private var wide: Bool { sizeClass == .regular && !typeSize.isAccessibilitySize }

    private var day: Int? {
        switch mode {
        case .day(let day), .rewrite(let day): return day
        case .restoration: return nil
        }
    }

    private var entry: EntryID? {
        if let day { return game.entryID(forDay: day) }
        return game.restorationEntryID
    }

    private var isEditingFinished: Bool {
        if case .day(let day) = mode { return game.state.completedDays.contains(day) }
        return false
    }

    private var cardItems: [ContentItem] {
        switch mode {
        case .day(let day), .rewrite(let day): return game.offer(forGameDay: day).items
        case .restoration: return game.pack.map { [$0.restorationPrompt] } ?? []
        }
    }

    private var title: String {
        switch mode {
        case .day(let day): return "Day \(day)"
        case .rewrite(let day): return "Rewrite Day \(day)"
        case .restoration: return "The restoration"
        }
    }

    var body: some View {
        Group {
            if wide && !focusMode {
                HStack(alignment: .top, spacing: Theme.Space.xl) {
                    if showsCard {
                        ScrollView { reference.padding(.vertical, Theme.Space.l) }
                            .frame(maxWidth: 360)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    workspace
                }
                .padding(.horizontal, Theme.Space.xl)
            } else {
                workspace.padding(.horizontal, Theme.Space.l)
            }
        }
        .frame(maxWidth: focusMode ? 820 : Theme.readableWidth)
        .frame(maxWidth: .infinity)
        .nightBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .onAppear(perform: loadOnce)
        .onChange(of: blocks) { _, _ in blocksChanged() }
        .onDisappear {
            saveTask?.cancel()
            saveDraftNow()
        }
        .alert("Nothing written yet", isPresented: $showingEmptyNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Add text or handwriting to finish this day.")
        }
        .confirmationDialog("Remove this drawing?", isPresented: Binding(get: { removing != nil },
                                                                         set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Remove drawing", role: .destructive) {
                if let id = removing { remove(id) }
                removing = nil
            }
        }
    }

    // MARK: Reference (the card)

    private var reference: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ForEach(cardItems, id: \.id) { item in
                PromptCard(item: item, role: day.map { game.roleLabel($0) } ?? "Restoration")
            }
            if let entry {
                let shown = game.shownRevision(for: entry)
                if shown.conflictHeads.count > 1 {
                    ConflictBanner(entry: entry, heads: shown.conflictHeads)
                }
            }
            Text("Drafts stay on this device until you finish. Finish saves a new version to your journal; earlier versions are kept.")
                .font(.footnote)
                .foregroundStyle(Theme.mist)
                .accessibilityIdentifier("draft_notice")
        }
    }

    // MARK: Workspace

    private var workspace: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    if !wide && !focusMode {
                        DisclosureGroup(isExpanded: $showsCard) {
                            reference.padding(.top, Theme.Space.s)
                        } label: {
                            Text("Tonight's card").font(.headline).foregroundStyle(Theme.gold)
                        }
                        .tint(Theme.gold)
                    }
                    sheet
                    actions
                }
                .padding(.vertical, Theme.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: blocks.count) { old, new in
                if new > old, let last = blocks.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .center) }
                }
            }
        }
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            sheetHeader
            ForEach($blocks) { $block in
                blockView($block).id(block.id)
            }
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Space.s) { addButtons }
            } else {
                HStack(spacing: Theme.Space.s) { addButtons }
            }
            statusLabel
        }
        .padding(Theme.Space.l)
        .background(Theme.parchment, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .foregroundStyle(Theme.ink)
        .environment(\.colorScheme, .light)
    }

    /// Focus and the card toggle sit on the writing sheet, as in Design III, so
    /// they never fold into a toolbar overflow menu.
    private var sheetHeader: some View {
        HStack(spacing: Theme.Space.s) {
            Button { withAnimation { focusMode.toggle() } } label: {
                Label(focusMode ? "Show card" : "Focus",
                      systemImage: focusMode ? "rectangle.split.2x1" : "arrow.up.left.and.arrow.down.right")
                    .frame(minHeight: Theme.minimumTarget)
            }
            .accessibilityIdentifier("focus_mode")
            if wide && !focusMode {
                Button { withAnimation { showsCard.toggle() } } label: {
                    Label(showsCard ? "Hide card" : "Show card", systemImage: "sidebar.left")
                        .frame(minHeight: Theme.minimumTarget)
                }
                .accessibilityIdentifier("toggle_card")
            }
            Spacer(minLength: 0)
            Button { undo() } label: {
                Label("Undo", systemImage: "arrow.uturn.backward").labelStyle(.iconOnly)
                    .frame(minWidth: Theme.minimumTarget, minHeight: Theme.minimumTarget)
            }
            .disabled(undoStack.isEmpty && committed == blocks)
            .accessibilityIdentifier("undo")
            Button { redo() } label: {
                Label("Redo", systemImage: "arrow.uturn.forward").labelStyle(.iconOnly)
                    .frame(minWidth: Theme.minimumTarget, minHeight: Theme.minimumTarget)
            }
            .disabled(redoStack.isEmpty)
            .accessibilityIdentifier("redo")
        }
        .font(.subheadline.weight(.medium))
        .tint(Theme.teal)
    }

    /// Save & close and Finish, side by side under the page (stacked at large text sizes).
    private var actions: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Space.m))
                                                  : AnyLayout(HStackLayout(spacing: Theme.Space.m))
        return layout {
            Button("Save & close") { saveAndClose() }
                .buttonStyle(OutlineButtonStyle())
                .accessibilityIdentifier("save_and_close")
            Button(isEditingFinished ? "Save changes" : "Finish entry") { finish() }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("finish_entry")
        }
    }

    @ViewBuilder
    private var addButtons: some View {
        Button { add(.text("")) } label: { Label("Text", systemImage: "textformat") }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(Theme.teal)
            .accessibilityIdentifier("add_text_block")
        Button { add(.drawing(Data())) } label: { Label("Draw", systemImage: "pencil.tip") }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .tint(Theme.teal)
            .accessibilityIdentifier("add_drawing_block")
    }

    private var statusLabel: some View {
        Text(statusText)
            .font(.footnote)
            .foregroundStyle(Theme.inkSoft)
            .accessibilityIdentifier("save_status")
    }

    @ViewBuilder
    private func blockView(_ block: Binding<EditorBlock>) -> some View {
        let id = block.wrappedValue.id
        switch block.wrappedValue.content {
        case .text(let text):
            TextField("Start writing…", text: Binding(get: { text }, set: { block.wrappedValue.content = .text($0) }),
                      axis: .vertical)
                .font(Theme.journal(.title3))
                .lineLimit(5...)
                .focused($focusedText, equals: id)
                .padding(.vertical, Theme.Space.s)
                .background(alignment: .bottom) { Rectangle().fill(Theme.paperLine).frame(height: 1) }
                .contextMenu { blockMenu(id) }
                .accessibilityIdentifier("entry_text")
        case .drawing(let data):
            VStack(alignment: .trailing, spacing: Theme.Space.xs) {
                HandwritingCanvas(drawingData: Binding(get: { data }, set: { block.wrappedValue.content = .drawing($0) }))
                    .frame(height: 320)
                    .background(Theme.paperBright, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.paperLine))
                    .accessibilityLabel("Handwriting area")
                    .accessibilityIdentifier("entry_canvas")
                Menu { blockMenu(id) } label: {
                    Label("Drawing options", systemImage: "ellipsis.circle")
                        .labelStyle(.iconOnly)
                        .frame(minWidth: Theme.minimumTarget, minHeight: Theme.minimumTarget)
                }
            }
        }
    }

    @ViewBuilder
    private func blockMenu(_ id: EditorBlock.ID) -> some View {
        let index = blocks.firstIndex { $0.id == id } ?? 0
        Button("Move up", systemImage: "arrow.up") { move(id, by: -1) }
            .disabled(index == 0)
        Button("Move down", systemImage: "arrow.down") { move(id, by: 1) }
            .disabled(index >= blocks.count - 1)
        Button("Remove", systemImage: "trash", role: .destructive) { askToRemove(id) }
            .disabled(blocks.count <= 1)
    }

    // MARK: Toolbar

    /// Only the keyboard's Done lives in the system toolbar. Every editor action
    /// sits on the page, because iPad folds toolbar items into an overflow menu.
    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { focusedText = nil }
        }
    }

    // MARK: Editing

    private var statusText: String {
        switch status {
        case .unchanged: return isEditingFinished ? "Saved in your journal" : "Not started"
        case .saving: return "Saving…"
        case .saved: return "Draft saved on this device"
        case .failed: return "Couldn't save the draft"
        }
    }

    private func loadOnce() {
        guard !loaded else { return }
        var initial: [EntryBlock] = []
        if let entry, let draft = game.draft(for: entry) {
            initial = draft.blocks
            status = .saved
        } else if let entry, case .day = mode, let revision = game.shownRevision(for: entry).revision {
            initial = revision.blocks
        }
        if initial.isEmpty { initial = [.text("")] }
        applyingHistory = true
        blocks = initial.map { EditorBlock($0) }
        committed = blocks
        loaded = true
        DispatchQueue.main.async { applyingHistory = false }
    }

    private func blocksChanged() {
        guard loaded else { return }
        if !applyingHistory { scheduleHistorySnapshot() }
        status = .saving
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            saveDraftNow()
        }
    }

    /// Groups quick edits into one undo step: a snapshot after a short pause.
    private func scheduleHistorySnapshot() {
        let before = committed
        historyTask?.cancel()
        historyTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, before != blocks else { return }
            undoStack.append(before)
            if undoStack.count > 100 { undoStack.removeFirst() }
            redoStack.removeAll()
            committed = blocks
        }
    }

    private func commitHistoryNow() {
        historyTask?.cancel()
        if committed != blocks {
            undoStack.append(committed)
            redoStack.removeAll()
            committed = blocks
        }
    }

    private func undo() {
        commitHistoryNow()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(blocks)
        apply(previous)
    }

    private func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(blocks)
        apply(next)
    }

    private func apply(_ snapshot: [EditorBlock]) {
        applyingHistory = true
        blocks = snapshot
        committed = snapshot
        DispatchQueue.main.async { applyingHistory = false }
    }

    private func add(_ content: EntryBlock) {
        commitHistoryNow()
        let block = EditorBlock(content)
        blocks.append(block)
        commitHistoryNow()
        if case .text = content { focusedText = block.id }
    }

    private func move(_ id: EditorBlock.ID, by offset: Int) {
        guard let index = blocks.firstIndex(where: { $0.id == id }), blocks.indices.contains(index + offset) else { return }
        commitHistoryNow()
        blocks.swapAt(index, index + offset)
        commitHistoryNow()
    }

    private func askToRemove(_ id: EditorBlock.ID) {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
        if case .drawing(let data) = blocks[index].content, !data.isEmpty {
            removing = id
        } else {
            remove(id)
        }
    }

    private func remove(_ id: EditorBlock.ID) {
        guard blocks.count > 1 else { return }
        commitHistoryNow()
        blocks.removeAll { $0.id == id }
        commitHistoryNow()
    }

    // MARK: Saving

    private var content: [EntryBlock] { blocks.map(\.content) }

    private func saveDraftNow() {
        guard loaded, let entry else { return }
        let base = game.shownRevision(for: entry).revision
        if content.trimmed.isEmpty || base?.blocks == content.trimmed {
            game.saveDraft(Draft(blocks: [], baseRevisionID: nil, updatedAtUTC: game.now), for: entry)
            status = .unchanged
            return
        }
        game.saveDraft(Draft(blocks: content, baseRevisionID: base?.id, updatedAtUTC: game.now), for: entry)
        status = game.lastError == nil ? .saved : .failed
    }

    private func saveAndClose() {
        saveTask?.cancel()
        saveDraftNow()
        dismiss()
    }

    private func finish() {
        guard !content.trimmed.isEmpty else {
            showingEmptyNotice = true
            return
        }
        saveTask?.cancel()
        switch mode {
        case .day(let day):
            if isEditingFinished, let entry {
                game.saveEdit(entry: entry, day: day, blocks: content, card: game.shownRevision(for: entry).revision?.card)
            } else {
                game.finish(day: day, blocks: content)
            }
        case .rewrite(let day):
            game.resolveReplay(day: day, keep: false, blocks: content)
        case .restoration:
            game.completeRestoration(blocks: content)
        }
        loaded = false   // the draft is gone; don't save it again on disappear
        dismiss()
    }
}

/// Two devices changed the same entry offline: the player chooses which version
/// appears first. Both stay in the entry's history.
struct ConflictBanner: View {
    @Environment(GameModel.self) private var game
    let entry: EntryID
    let heads: [StoredRevision]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("Two versions of this entry").font(.headline).foregroundStyle(Theme.gold)
            Text("It was changed on two devices before they synced. Both copies are safe. Choose which appears first.")
                .font(.subheadline)
                .foregroundStyle(Theme.mist)
            ForEach(heads) { head in
                ParchmentCard {
                    Text(head.createdAtUTC.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(Theme.inkSoft)
                    EntryBlocksView(blocks: head.blocks, lineLimit: 6)
                    Button("Show this version first") { game.resolveConflict(entry: entry, heads: heads, keep: head.id) }
                        .buttonStyle(TealButtonStyle())
                }
            }
        }
        .accessibilityIdentifier("conflict_banner")
    }
}

/// Read-only rendering of an entry's blocks.
struct EntryBlocksView: View {
    let blocks: [EntryBlock]
    var lineLimit: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let text):
                    Text(text)
                        .font(Theme.journal())
                        .lineLimit(lineLimit)
                        .fixedSize(horizontal: false, vertical: true)
                case .drawing(let data):
                    DrawingImage(data: data).frame(maxHeight: lineLimit == nil ? 420 : 160)
                }
            }
        }
    }
}

/// PencilKit canvas bound to drawing data. The tool picker appears while the
/// canvas is in use; Apple Pencil and fingers both draw.
struct HandwritingCanvas: UIViewRepresentable {
    @Binding var drawingData: Data

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        // Ink stays dark on parchment; in dark mode PencilKit would invert it.
        canvas.overrideUserInterfaceStyle = .light
        canvas.tool = PKInkingTool(.pen, color: UIColor(red: 0.15, green: 0.2, blue: 0.32, alpha: 1), width: 3)
        if !drawingData.isEmpty, let drawing = try? PKDrawing(data: drawingData) { canvas.drawing = drawing }
        canvas.delegate = context.coordinator
        context.coordinator.toolPicker.addObserver(canvas)
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.parent = self
        let current = canvas.drawing.strokes.isEmpty ? Data() : canvas.drawing.dataRepresentation()
        if drawingData != current {
            canvas.drawing = (try? PKDrawing(data: drawingData)) ?? PKDrawing()
        }
    }

    static func dismantleUIView(_ canvas: PKCanvasView, coordinator: Coordinator) {
        coordinator.toolPicker.setVisible(false, forFirstResponder: canvas)
        coordinator.toolPicker.removeObserver(canvas)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: HandwritingCanvas
        let toolPicker = PKToolPicker()

        init(_ parent: HandwritingCanvas) { self.parent = parent }

        func canvasViewDidBeginUsingTool(_ canvas: PKCanvasView) {
            toolPicker.setVisible(true, forFirstResponder: canvas)
            canvas.becomeFirstResponder()
        }

        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            let data = canvas.drawing.strokes.isEmpty ? Data() : canvas.drawing.dataRepresentation()
            if data != parent.drawingData { parent.drawingData = data }
        }
    }
}

/// A rendered image of saved handwriting.
struct DrawingImage: View {
    let data: Data

    var body: some View {
        if !data.isEmpty, let drawing = try? PKDrawing(data: data), !drawing.bounds.isEmpty {
            Image(uiImage: render(drawing, drawing.bounds.insetBy(dx: -8, dy: -8)))
                .resizable()
                .scaledToFit()
                .accessibilityLabel("Handwritten section")
        }
    }

    private func render(_ drawing: PKDrawing, _ bounds: CGRect) -> UIImage {
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            image = drawing.image(from: bounds, scale: 2)
        }
        return image
    }
}
