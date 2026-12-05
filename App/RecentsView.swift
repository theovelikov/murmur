import SwiftData
import SwiftUI

struct RecentsView: View {
    let onCopy: (Dictation) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Dictation.createdAt, order: .reverse) private var history: [Dictation]

    private func copy(_ item: Dictation) {
        onCopy(item)
        dismiss()
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(history) { item in
                    HStack(spacing: 12) {
                        NavigationLink {
                            RecentDetail(item: item) { copy(item) }
                        } label: {
                            RecentRow(item: item)
                        }
                        Button {
                            copy(item)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .frame(width: 44, height: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Copy")
                    }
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

private struct RecentDetail: View {
    let item: Dictation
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
                Button("Copy", systemImage: "doc.on.doc", action: copy)
                    .labelStyle(.titleAndIcon)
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
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the whole dictation")
    }
}
