import SwiftUI

public struct TodoTabView: View {
    @ObservedObject public var todo: TodoService
    public let tokens: HydraThemeTokens

    @State private var newTitle: String = ""
    @State private var dueText: String = ""

    public init(todo: TodoService, tokens: HydraThemeTokens) {
        self.todo = todo
        self.tokens = tokens
    }

    public var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                TextField("Tugas baru...", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submitTask)

                TextField("Jam (opsional, mis. 14:30)", text: $dueText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 155)
                    .onSubmit(submitTask)

                Button {
                    submitTask()
                } label: {
                    Text("Tambah")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(tokens.accentFill)
                        .foregroundColor(tokens.accentForeground)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if todo.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "checklist")
                        .font(.system(size: 24))
                        .foregroundColor(tokens.textSecondary)
                    Text("Daftar tugas masih kosong")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                    Text("Isi tugas di atas dan pasang jam pengingat jika mau dicolek lewat notch.")
                        .font(.system(size: 11))
                        .foregroundColor(tokens.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(todo.items) { item in
                            HStack(spacing: 8) {
                                Button {
                                    todo.toggle(item.id)
                                } label: {
                                    Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 15))
                                        .foregroundColor(item.isDone ? tokens.accentText : tokens.textSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(item.isDone ? "Tandai belum selesai" : "Tandai selesai")

                                Text(item.title)
                                    .font(.system(size: 12))
                                    .strikethrough(item.isDone)
                                    .foregroundColor(item.isDone ? tokens.textSecondary : tokens.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                if let due = item.dueHourMinute {
                                    Text(due)
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(tokens.subtle)
                                        .foregroundColor(tokens.accentText)
                                        .cornerRadius(5)
                                }

                                Button {
                                    todo.delete(item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundColor(tokens.textSecondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Hapus tugas")
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(tokens.surface)
                            .cornerRadius(8)
                        }
                    }
                }

                if todo.items.contains(where: { $0.isDone }) {
                    HStack {
                        Spacer()
                        Button("Bersihkan yang Selesai") {
                            todo.clearCompleted()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private func submitTask() {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        todo.add(title: trimmed, dueHourMinute: dueText)
        newTitle = ""
        dueText = ""
    }
}
