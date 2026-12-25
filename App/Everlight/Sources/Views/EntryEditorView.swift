import EverlightCore
import PencilKit
import SwiftUI

/// Writing an entry by typing, by hand with Apple Pencil (or a finger), or both.
/// Unfinished writing is kept as a device-only draft (DECISIONS D26).
struct EntryEditorView: View {
    enum Mode: Hashable {
        case day(Int)
        case rewrite(Int)
        case restoration
    }

    enum Input: String, CaseIterable, Identifiable {
        case type = "Type"
        case handwrite = "Handwrite"
        var id: String { rawValue }
    }

    @Environment(GameModel.self) private var game
    @Environment(\.dismiss) private var dismiss
    let mode: Mode

    @State private var text = ""
    @State private var drawing: Data?
    @State private var input: Input = .type
    @State private var loaded = false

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

    private var isCompleted: Bool {
        if case .day(let day) = mode { return game.state.completedDays.contains(day) }
        return false
    }

    private var cardItems: [ContentItem] {
        switch mode {
        case .day(let day), .rewrite(let day): return game.offer(forGameDay: day).items
        case .restoration: return game.pack.map { [$0.restorationPrompt] } ?? []
        }
    }

    var body: some View {
        let shown = entry.map { game.shownRevision(for: $0) }
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(cardItems, id: \.id) { item in
                        ParchmentCard { Text(item.text).font(Theme.journal(.title3)) }
                    }
                    if let shown, shown.conflictHeads.count > 1, let entry {
                        ConflictBanner(entry: entry, heads: shown.conflictHeads)
                    }
                }
                .padding()
            }
            .frame(maxHeight: 260)

            Picker("Input", selection: $input) {
                ForEach(Input.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .accessibilityIdentifier("input_picker")

            ZStack {
                Theme.parchment
                if input == .type {
                    TextEditor(text: $text)
                        .font(Theme.journal())
                        .scrollContentBackground(.hidden)
                        .foregroundStyle(Theme.ink)
                        .padding(8)
                        .accessibilityIdentifier("entry_text")
                } else {
                    HandwritingCanvas(drawingData: $drawing)
                        .accessibilityIdentifier("entry_canvas")
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding()
        }
        .nightBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(actionTitle) { finish() }
                    .disabled(isEmpty)
                    .accessibilityIdentifier("finish_entry")
            }
        }
        .onAppear { loadOnce(shown?.revision) }
        .onChange(of: text) { _, _ in saveDraft() }
        .onChange(of: drawing) { _, _ in saveDraft() }
    }

    private var title: String {
        switch mode {
        case .day(let day): return game.state.completedDays.contains(day) ? "Day \(day)" : "Day \(day) entry"
        case .rewrite(let day): return "Rewrite Day \(day)"
        case .restoration: return "The restoration"
        }
    }

    private var actionTitle: String { isCompleted ? "Save" : "Finish" }

    private var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (drawing?.isEmpty ?? true)
    }

    private func loadOnce(_ revision: StoredRevision?) {
        guard !loaded else { return }
        loaded = true
        if let entry, let draft = game.draft(for: entry) {
            text = draft.text
            drawing = draft.drawing
        } else if let revision, mode != .restoration {
            text = revision.text
            drawing = revision.drawing
        }
        if text.isEmpty, drawing != nil { input = .handwrite }
    }

    private func saveDraft() {
        guard loaded, let entry else { return }
        let base = game.shownRevision(for: entry).revision
        if let base, base.text == text, base.drawing == drawing {
            game.saveDraft(Draft(text: "", drawing: nil, baseRevisionID: nil, updatedAtUTC: game.now), for: entry)
            return
        }
        game.saveDraft(Draft(text: text, drawing: drawing, baseRevisionID: base?.id, updatedAtUTC: game.now), for: entry)
    }

    private func finish() {
        let drawingToSave = (drawing?.isEmpty ?? true) ? nil : drawing
        switch mode {
        case .day(let day):
            if isCompleted, let entry {
                let card = game.shownRevision(for: entry).revision?.card
                game.saveEdit(entry: entry, day: day, text: text, drawing: drawingToSave, card: card)
            } else {
                game.finish(day: day, text: text, drawing: drawingToSave)
            }
        case .rewrite(let day):
            game.resolveReplay(day: day, keep: false, text: text, drawing: drawingToSave)
        case .restoration:
            game.completeRestoration(text: text, drawing: drawingToSave)
        }
        dismiss()
    }
}

/// Two devices changed the same entry offline: the player picks which to keep.
struct ConflictBanner: View {
    @Environment(GameModel.self) private var game
    let entry: EntryID
    let heads: [StoredRevision]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("This entry has two versions").font(.headline).foregroundStyle(Theme.gold)
            Text("It was changed on two devices before they synced. Choose the one to keep; the other stays in its history.")
                .font(.subheadline)
                .foregroundStyle(Theme.mist)
            ForEach(heads) { head in
                ParchmentCard {
                    Text(head.createdAtUTC.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.6))
                    EntryPreview(revision: head)
                    Button("Keep this version") { game.resolveConflict(entry: entry, heads: heads, keep: head.id) }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .accessibilityIdentifier("conflict_banner")
    }
}

/// PencilKit canvas bound to drawing data.
struct HandwritingCanvas: UIViewRepresentable {
    @Binding var drawingData: Data?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        // Ink stays dark on parchment; in dark mode PencilKit would invert it.
        canvas.overrideUserInterfaceStyle = .light
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: UIColor(red: 0.16, green: 0.13, blue: 0.09, alpha: 1), width: 3)
        if let data = drawingData, let drawing = try? PKDrawing(data: data) { canvas.drawing = drawing }
        canvas.delegate = context.coordinator
        context.coordinator.toolPicker.addObserver(canvas)
        DispatchQueue.main.async {
            context.coordinator.toolPicker.setVisible(true, forFirstResponder: canvas)
            canvas.becomeFirstResponder()
        }
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        context.coordinator.parent = self
        let current = canvas.drawing.dataRepresentation()
        if let data = drawingData, data != current, let drawing = try? PKDrawing(data: data) {
            canvas.drawing = drawing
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

        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            let data = canvas.drawing.strokes.isEmpty ? nil : canvas.drawing.dataRepresentation()
            if data != parent.drawingData { parent.drawingData = data }
        }
    }
}

/// A rendered image of saved handwriting.
struct DrawingImage: View {
    let data: Data

    var body: some View {
        if let drawing = try? PKDrawing(data: data), !drawing.bounds.isEmpty {
            let bounds = drawing.bounds.insetBy(dx: -8, dy: -8)
            Image(uiImage: render(drawing, bounds))
                .resizable()
                .scaledToFit()
                .accessibilityLabel("Handwritten entry")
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
