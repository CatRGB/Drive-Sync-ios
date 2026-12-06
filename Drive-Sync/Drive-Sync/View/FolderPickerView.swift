import SwiftUI

struct FolderPickerView: View {
    let title: String
    let onSelect: (String) -> Void
    
    @EnvironmentObject var app: AppModel
    
    @State private var stack: [String] = [""]
    @State private var entries: [APIClient.FileEntry] = []
    @State private var loading = false
    @State private var loadError: String?
    
    // NEU: markierter Ordner (kann auch ein Unterordner aus der Liste sein)
    @State private var selectedPath: String? = nil
    
    private var currentPath: String { stack.last ?? "" }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                
                // Breadcrumb
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(stack.enumerated()), id: \.offset) { idx, comp in
                            let label = comp.isEmpty ? "Root" : comp
                            Button {
                                stack = Array(stack.prefix(idx + 1))
                                selectedPath = currentPath // sinnvoll: beim Springen aktuellen Ordner markieren
                                Task { await load() }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "folder")
                                    Text(label)
                                }
                                .padding(.vertical, 6)
                                .padding(.horizontal, 10)
                                .background(Color.gray.opacity(0.15))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                
                content
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        // Wenn nix markiert, nimm aktuellen Ordner
                        let pick = selectedPath ?? currentPath
                        onSelect(pick)
                    } label: {
                        Text("Auswählen")
                    }
                }
                
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .task {
                selectedPath = currentPath
                await load()
            }
        }
    }
    
    // MARK: - Content
    @ViewBuilder
    private var content: some View {
        if loading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = loadError {
            VStack(spacing: 12) {
                Text(err).foregroundColor(.red)
                Button("Erneut laden") { Task { await load() } }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                // Optional: “aktuellen Ordner” als Eintrag
                Button {
                    selectedPath = currentPath
                } label: {
                    HStack {
                        Image(systemName: "folder.fill")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(currentPath.isEmpty ? "Root" : currentPath).bold()
                            Text("Aktuellen Ordner auswählen")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if selectedPath == currentPath {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        }
                    }
                }
                
                Section("Unterordner") {
                    ForEach(entries, id: \.path) { dir in
                        HStack {
                            // Tap auf Textbereich = AUSWÄHLEN
                            Button {
                                selectedPath = dir.path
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
                                    if selectedPath == dir.path {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.green)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            
                            // Separater Button = REINGEHEN
                            Button {
                                stack.append(dir.path)
                                selectedPath = dir.path
                                Task { await load() }
                            } label: {
                                Image(systemName: "chevron.right")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
    }
    
    // MARK: - Load
    @MainActor
    private func load() async {
        loading = true
        loadError = nil
        defer { loading = false }
        
        do {
            entries = try await app.client.listDirectories(path: currentPath)
        } catch {
            loadError = error.localizedDescription
            entries = []
        }
    }
}
