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

    /// Why a save didn't happen. The editor stays open with the writing intact.
    enum SaveFailure: Identifiable {
        case finish(draftSaved: Bool)
        case close
        var id: String {
            switch self {
            case .finish(let saved): return "finish-\(saved)"
            case .close: return "close"
            }
        }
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
    /// The revision the player began editing, fixed when the editor opens and
    /// kept in the draft. Sync never changes it (audit NN-04).
    @State private var baseRevisionID: RevisionID?
    @State private var saveFailure: SaveFailure?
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

    /// Whether Finish saves a new version of finished writing rather than finishing it.
    private var isEditingFinished: Bool {
        switch mode {
        case .day(let day): return game.state.completedDays.contains(day)
        case .rewrite: return false
        case .restoration: return game.state.restorationCompleted
        }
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
        // Writing takes the whole screen: the tabs step aside, as in the
        // Design III prototype's editor.
        .toolbar(.hidden, for: .tabBar)
        .toolbar { toolbar }
        .onAppear(perform: loadOnce)
        .onChange(of: blocks) { _, _ in blocksChanged() }
        .onDisappear {
            saveTask?.cancel()
            saveDraftNow()
        }
        .alert(item: $saveFailure) { failure in
            switch failure {
            case .finish(let draftSaved):
                return Alert(title: Text("Couldn't save this entry"),
                             message: Text(draftSaved
                                           ? "Your writing is still here, and a draft is saved on this device. Try again, or copy your text somewhere safe."
                                           : "Your writing is still here, but it couldn't be saved on this device. Don't close the app. Try again, or copy your text somewhere safe."),
                             primaryButton: .default(Text("Try again")) { finish() },
                             secondaryButton: .default(Text("Copy text")) { copyText() })
            case .close:
                return Alert(title: Text("Couldn't save the draft"),
                             message: Text("Your writing is still here. It couldn't be saved on this device, so the editor stays open. Try again, or copy your text somewhere safe."),
                             primaryButton: .default(Text("Try again")) { saveAndClose() },
                             secondaryButton: .default(Text("Copy text")) { copyText() })
            }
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
                        // A plain show/hide header rather than a system disclosure group,
                        // whose styling dimmed the card's small text below 4.5:1.
                        Button { withAnimation { showsCard.toggle() } } label: {
                            HStack {
                                Text("Tonight's card").font(.headline)
                                Spacer()
                                Image(systemName: showsCard ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                            }
                            .foregroundStyle(Theme.gold)
                            .frame(minHeight: Theme.minimumTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(showsCard ? "Shown" : "Hidden")
                        .accessibilityIdentifier("toggle_card_compact")
                        if showsCard {
                            reference
                        }
                    }
                    sheet
                    actions
                }
                .padding(.vertical, Theme.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(NoTopEdgeFade())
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
            baseRevisionID = draft.baseRevisionID
            status = .saved
        } else if let entry, let revision = game.shownRevision(for: entry).revision {
            // Editing finished writing (or rewriting a replay): that version is the base.
            baseRevisionID = revision.id
            if isEditingFinished { initial = revision.blocks }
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

    /// Saves the draft; returns whether the writing is safe on this device.
    @discardableResult
    private func saveDraftNow() -> Bool {
        guard loaded, let entry else { return true }
        let base = game.revision(baseRevisionID)
        if content.trimmed.isEmpty || (isEditingFinished && base?.blocks == content.trimmed) {
            // Nothing new to keep: a draft only stays if one exists.
            if game.draft(for: entry) == nil { status = .unchanged; return true }
            let ok = game.saveDraft(Draft(blocks: [], baseRevisionID: nil, updatedAtUTC: game.now), for: entry)
            status = ok ? .unchanged : .failed
            return ok
        }
        let ok = game.saveDraft(Draft(blocks: content, baseRevisionID: baseRevisionID, updatedAtUTC: game.now), for: entry)
        status = ok ? .saved : .failed
        return ok
    }

    private func saveAndClose() {
        saveTask?.cancel()
        if saveDraftNow() {
            dismiss()
        } else {
            saveFailure = .close
        }
    }

    /// The emergency copy: puts the typed text on the clipboard. Handwriting
    /// stays in the editor.
    private func copyText() {
        UIPasteboard.general.string = content.plainText
        Log.info(.journal, "editor_text_copied_after_failure")
    }

    private func finish() {
        guard !content.trimmed.isEmpty else {
            showingEmptyNotice = true
            return
        }
        saveTask?.cancel()
        let saved: Bool
        switch mode {
        case .day(let day):
            if isEditingFinished, let entry {
                saved = game.saveEdit(entry: entry, day: day, blocks: content,
                                      card: game.revision(baseRevisionID)?.card ?? game.shownRevision(for: entry).revision?.card,
                                      base: baseRevisionID)
            } else {
                saved = game.finish(day: day, blocks: content, base: baseRevisionID)
            }
        case .rewrite(let day):
            saved = game.resolveReplay(day: day, keep: false, blocks: content, base: baseRevisionID)
        case .restoration:
            saved = game.saveRestoration(blocks: content, base: baseRevisionID)
        }
        guard saved else {
            // Keep the editor open with the writing in memory, and make sure a
            // draft exists before saying so (NN-01, NN-02).
            saveFailure = .finish(draftSaved: saveDraftNow())
            return
        }
        loaded = false   // the entry is saved and its draft removed; don't save it again on disappear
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


/// iOS 26 fades scrolled content under the navigation bar. In the editor that fade
/// dimmed the card's small label well below the bar (the audit flagged it at y125
/// on iPhone SE). The editor's bar has its own material, so the fade is not needed.
private struct NoTopEdgeFade: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}
