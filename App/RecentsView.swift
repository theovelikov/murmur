import SwiftData
import SwiftUI

struct RecentsView: View {
    let onCopy: (Dictation) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Dictation.createdAt, order: .reverse) private var history: [Dictation]

    var body: some View {
        NavigationStack {
            List {
                ForEach(history) { item in
                    Button {
                        onCopy(item)
                        dismiss()
                    } label: {
                        RecentRow(item: item)
                    }
                    .foregroundStyle(.primary)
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
    }
}

private struct RecentRow: View {
    let item: Dictation

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.text)
                    .lineLimit(3)
                HStack(spacing: 6) {
                    Text(item.createdAt, format: .relative(presentation: .named))
                    if item.polished != nil {
                        Image(systemName: "sparkles")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "doc.on.doc")
                .foregroundStyle(.tint)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Copies this dictation")
    }
}
