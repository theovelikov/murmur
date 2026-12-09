import SwiftData
import SwiftUI

struct RecentsView: View {
    let onCopy: (Dictation) -> Void
    let onImport: (URL) -> Void
    @State private var importing = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Dictation.createdAt, order: .reverse) private var history: [Dictation]
    @State private var copiedID: Dictation.ID?
    @State private var query = ""

    private var shown: [Dictation] {
        let words = query.split(separator: " ")
        guard !words.isEmpty else { return history }
        return history.filter { item in words.allSatisfy { item.text.localizedStandardContains($0) } }
    }

    private func copy(_ item: Dictation) {
        onCopy(item)
        copiedID = item.id
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            if copiedID == item.id { copiedID = nil }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(shown) { item in
                    NavigationLink {
                        RecentDetail(item: item, copied: copiedID == item.id) { copy(item) }
                    } label: {
                        RecentRow(item: item, copied: copiedID == item.id)
                    }
                    .swipeActions(edge: .leading) {
                        Button("Copy", systemImage: "doc.on.doc") { copy(item) }
                            .tint(Color(red: 0.855, green: 0.345, blue: 0.576))
                    }
                    .contextMenu {
                        Button("Copy", systemImage: "doc.on.doc") { copy(item) }
                        ShareLink(item: item.text)
                    }
                    .accessibilityAction(named: "Copy") { copy(item) }
                }
                .onDelete { offsets in
                    for item in offsets.map({ shown[$0] }) {
                        DictationController.shared.forget(item)
                        modelContext.delete(item)
                    }
                    try? modelContext.save()
                }
            }
            .overlay {
                if history.isEmpty {
                    ContentUnavailableView {
                        Label("No Recents", systemImage: "clock")
                    } description: {
                        Text("Your dictations show up here. You can also turn a voice memo or other recording into text.")
                    } actions: {
                        Button("Import Audio") { importing = true }
                    }
                } else if shown.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
            .searchable(text: $query)
            .navigationTitle("Recents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Import Audio") { importing = true }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
                if case .success(let url) = result { onImport(url) }
            }
        }
        .sensoryFeedback(.success, trigger: copiedID) { _, id in id != nil }
    }
}

private struct RecentDetail: View {
    let item: Dictation
    let copied: Bool
    let copy: () -> Void
    @Environment(\.modelContext) private var modelContext
    @State private var draft = ""
    @FocusState private var editing: Bool

    var body: some View {
        TextEditor(text: $draft)
            .font(.title3)
            .focused($editing)
            .scrollContentBackground(.hidden)
            .padding(.horizontal)
            .onAppear { draft = item.text }
            .onChange(of: editing) { _, editing in
                if !editing { save() }
            }
            .onDisappear(perform: save)
            .navigationTitle(Text(item.createdAt, format: .dateTime.month(.abbreviated).day().hour().minute()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if editing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { editing = false }
                    }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        save()
                        copy()
                    }
                    .labelStyle(.titleAndIcon)
                    .contentTransition(.symbolEffect(.replace))
                }
                ToolbarItem(placement: .bottomBar) {
                    ShareLink(item: draft)
                }
            }
    }

    private func save() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != item.text else { return }
        LearnedWords.learn(typed: item.text, now: text)
        item.edited = text
        try? modelContext.save()
    }
}

private struct RecentRow: View {
    let item: Dictation
    let copied: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.text)
                .lineLimit(3)
            HStack(spacing: 6) {
                if copied {
                    Label("Copied", systemImage: "checkmark")
                        .foregroundStyle(.tint)
                } else {
                    Text(item.createdAt, format: .relative(presentation: .named))
                    if item.polished != nil {
                        Image(systemName: "sparkles")
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the whole dictation")
    }
}
