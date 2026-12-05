import SwiftData
import SwiftUI

struct RecentsView: View {
    let onCopy: (Dictation) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Dictation.createdAt, order: .reverse) private var history: [Dictation]
    @State private var copiedID: Dictation.ID?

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
                ForEach(history) { item in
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
                    }
                    .accessibilityAction(named: "Copy") { copy(item) }
                }
                .onDelete { offsets in
                    for index in offsets {
                        DictationController.shared.forget(history[index])
                        modelContext.delete(history[index])
                    }
                }
            }
            .overlay {
                if history.isEmpty {
                    ContentUnavailableView("No Recents", systemImage: "clock", description: Text("Your dictations show up here."))
                }
            }
            .navigationTitle("Recents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .sensoryFeedback(.success, trigger: copiedID) { _, id in id != nil }
    }
}

private struct RecentDetail: View {
    let item: Dictation
    let copied: Bool
    let copy: () -> Void

    var body: some View {
        ScrollView {
            Text(item.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(Text(item.createdAt, format: .relative(presentation: .named)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc", action: copy)
                    .labelStyle(.titleAndIcon)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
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
