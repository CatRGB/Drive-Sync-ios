import SwiftUI

struct MoveTargetPicker: View {
    @EnvironmentObject var app: AppModel
    @Environment(\.dismiss) private var dismiss
    
    let source: APIClient.FileEntry           // Datei/Ordner, der verschoben werden soll
    let onMoved: () -> Void                   // Callback nach erfolgreichem Move
    
    @State private var stack: [String] = [""] // "" = Root
    @State private var entries: [APIClient.FileEntry] = []
    @State private var loading = false
    @State private var errorMessage: String?
    
    private var currentPath: String { stack.last ?? "" }
    
    var body: some View {
        NavigationStack {
            Form {
                // Quelle
                Section("Quelle") {
                    Text(source.path)
                        .font(.footnote)
                        .textSelection(.enabled)
                }
                
                // Zielordner-Auswahl
                Section("Zielordner") {
                    // Folderlist
                    VStack(alignment: .leading, spacing: 12) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                Button {
                                    stack = [""]
                                    Task { await load() }
                                } label: {
                                    Label("Root", systemImage: "folder")
                                        .padding(.vertical, 4)
                                        .padding(.horizontal, 8)
                                        .background(Color.gray.opacity(0.15))
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                }
                                
                                ForEach(Array(stack.enumerated()), id: \.offset) { idx, comp in
                                    if !comp.isEmpty {
                                        Button {
                                            stack = Array(stack.prefix(idx + 1))
                                            Task { await load() }
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "chevron.right")
                                                    .font(.caption)
                                                    .foregroundColor(.secondary)
                                                Text(lastComponent(of: comp))
                                            }
                                            .padding(.vertical, 4)
                                            .padding(.horizontal, 8)
                                            .background(Color.gray.opacity(0.12))
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    
                    // Inhalt (nur Ordner)
                    if loading {
                        ProgressView()
                            .frame(maxWidth: .infinity, alignment: .center)
                    } else if let errorMessage {
                        Text(errorMessage)
                            .foregroundColor(.red)
                    } else if entries.isEmpty {
                        Text("Keine Unterordner")
                            .foregroundColor(.secondary)
                    } else {
                        List(entries, id: \.path) { dir in
                            Button {
                                // in Unterordner wechseln
                                stack.append(dir.path)
                                Task { await load() }
                            } label: {
                                HStack {
                                    Image(systemName: "folder.fill")
                                        .foregroundColor(.accentColor)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(dir.name).bold()
                                        Text(dir.path)
                                            .font(.footnote)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                }
                            }
                        }
                        .frame(minHeight: 20) // damit es nicht zu klein ist
                    }
                }
            }
            .navigationTitle("Verschieben")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        Task { await moveNow() }
                    }
                }
            }
            .task { await load() }
        }
    }
    
    // MARK: - Laden nur Ordner
    @MainActor
    private func load() async {
        loading = true
        errorMessage = nil
        defer { loading = false }
        
        do {
            // nur Ordner auflisten
            entries = try await app.client.listDirectories(path: currentPath)
        } catch {
            errorMessage = error.localizedDescription
            entries = []
        }
    }
    
    // MARK: - Verschieben
    @MainActor
    private func moveNow() async {
        let folder = currentPath
        let targetPath: String
        
        if folder.isEmpty {
            targetPath = source.name
        } else {
            targetPath = folder + "/" + source.name
        }
        
        do {
            try await app.client.moveFile(from: source.path, to: targetPath)
            onMoved()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Helper
private func lastComponent(of path: String) -> String {
    path.split(separator: "/").last.map(String.init) ?? path
}
