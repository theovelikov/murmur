import SwiftUI

struct SnippetsView: View {
    @State private var snippets = Snippets.saved
    @State private var editing: Snippet?

    var body: some View {
        List {
            ForEach(snippets) { snippet in
                Button {
                    editing = snippet
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("“\(snippet.trigger)”")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(snippet.text)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            .onDelete { offsets in
                snippets.remove(atOffsets: offsets)
                Snippets.saved = snippets
            }
        }
        .overlay {
            if snippets.isEmpty {
                ContentUnavailableView(
                    "No Snippets",
                    systemImage: "text.badge.plus",
                    description: Text("Say a short phrase like “my address” and Murmur types the text you saved for it.")
                )
            }
        }
        .navigationTitle("Snippets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add Snippet", systemImage: "plus") {
                    editing = Snippet(trigger: "", text: "")
                }
            }
        }
        .sheet(item: $editing) { snippet in
            SnippetEditor(snippet: snippet) { saved in
                if let index = snippets.firstIndex(where: { $0.id == saved.id }) {
                    snippets[index] = saved
                } else {
                    snippets.append(saved)
                }
                Snippets.saved = snippets
            }
        }
    }
}

private struct SnippetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var snippet: Snippet
    private let isNew: Bool
    let onSave: (Snippet) -> Void

    init(snippet: Snippet, onSave: @escaping (Snippet) -> Void) {
        _snippet = State(initialValue: snippet)
        isNew = snippet.trigger.isEmpty
        self.onSave = onSave
    }

    private var canSave: Bool {
        !snippet.trigger.trimmingCharacters(in: .whitespaces).isEmpty && !snippet.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("my address", text: $snippet.trigger)
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("When I say")
                } footer: {
                    Text("Pick a phrase you wouldn't say for any other reason.")
                }
                Section("Type this") {
                    TextField("Text", text: $snippet.text, axis: .vertical)
                        .lineLimit(3...10)
                }
            }
            .navigationTitle(isNew ? "New Snippet" : "Edit Snippet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        snippet.trigger = snippet.trigger.trimmingCharacters(in: .whitespaces)
                        snippet.text = snippet.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        onSave(snippet)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
